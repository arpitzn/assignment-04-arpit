# Secure API Platform using Kong on Kubernetes

A self-managed internal API platform that exposes a secure microservice through Kong API Gateway, running on Kubernetes. The platform implements JWT authentication, IP-based rate limiting, IP whitelisting, custom Lua plugins, and DDoS protection via CrowdSec.

---

## High-Level Architecture

```
┌──────────────┐        ┌─────────────────────────────────────────────────┐
│              │  HTTP   │                  Kubernetes Cluster             │
│   Client     │───────►│  ┌────────────┐      ┌──────────────────┐      │
│  (curl/app)  │        │  │   Kong GW   │──────│  User Service    │      │
│              │◄───────│  │  (Gateway)  │      │  (Flask + SQLite)│      │
└──────────────┘        │  └──────┬─────┘      └──────────────────┘      │
                        │         │                                       │
                        │  ┌──────┴─────┐                                │
                        │  │  CrowdSec  │                                │
                        │  │  (DDoS)    │                                │
                        │  └────────────┘                                │
                        └─────────────────────────────────────────────────┘
```

### Request Flow

```
Client ──► Kong Gateway ──► Plugins Pipeline ──► User Service ──► Response
               │
               ├── IP Restriction (whitelist check)
               ├── Rate Limiting (10 req/min per IP)
               ├── JWT Authentication (on protected routes)
               ├── Request Enricher (custom Lua plugin)
               └── CrowdSec Bouncer (DDoS protection)
```

---

## API Endpoints

| Endpoint   | Method | Auth Required | Description                |
|------------|--------|---------------|----------------------------|
| `/login`   | POST   | No            | Authenticate, receive JWT  |
| `/verify`  | GET    | No            | Verify a JWT token         |
| `/users`   | GET    | Yes (JWT)     | List all users             |
| `/health`  | GET    | No            | Service health check       |

---

## JWT Authentication Flow

1. **Login**: Client sends `POST /login` with `{"username": "admin", "password": "admin123"}`.
2. **Token Issued**: Service validates credentials against SQLite, returns a signed JWT.
3. **Authenticated Request**: Client sends `GET /users` with `Authorization: Bearer <token>`.
4. **Kong JWT Plugin**: Validates the token signature, expiry, and issuer (`iss` claim) against the registered consumer secret.
5. **Proxy**: If valid, Kong forwards the request to the user-service; otherwise returns `401`.

### JWT Token Structure

```json
{
  "sub": "1",
  "username": "admin",
  "iss": "user-service-key",
  "iat": 1708000000,
  "exp": 1708086400
}
```

The `iss` claim must match the Kong consumer's JWT key (`user-service-key`). The signing secret is shared between the microservice and Kong via Kubernetes Secrets.

---

## Authentication Bypass Strategy

Routes that do **not** require JWT authentication (`/health`, `/verify`, `/login`) are configured as separate Kong routes without the JWT plugin attached. The JWT plugin is applied **only** to the `users-route`, not globally. This means:

- `/health` — always accessible (for liveness/readiness probes)
- `/verify` — always accessible (token introspection)
- `/login` — always accessible (authentication endpoint)
- `/users` — requires valid JWT in `Authorization` header

---

## Repository Structure

```
.
├── microservice/
│   ├── app/
│   │   ├── __init__.py
│   │   ├── main.py          # Flask app entry point
│   │   ├── routes.py        # API route handlers
│   │   ├── auth.py          # JWT utilities
│   │   └── database.py      # SQLite initialization
│   ├── Dockerfile
│   ├── .dockerignore
│   └── requirements.txt
├── helm/
│   ├── user-service/        # Helm chart for the microservice
│   │   ├── Chart.yaml
│   │   ├── values.yaml
│   │   └── templates/
│   ├── kong/                 # Helm chart for Kong Gateway
│   │   ├── Chart.yaml
│   │   ├── values.yaml
│   │   └── templates/
│   └── crowdsec/             # Helm chart for CrowdSec DDoS protection
│       ├── Chart.yaml
│       ├── values.yaml
│       └── templates/
├── kong/
│   ├── kong.yaml             # Kong declarative config (reference)
│   └── plugins/
│       └── request-enricher/
│           ├── handler.lua   # Custom Lua plugin logic
│           └── schema.lua    # Plugin schema definition
├── k8s/
│   ├── namespace.yaml
│   └── deployment.yaml       # Standalone K8s manifests
├── terraform/
│   ├── main.tf               # Cluster + Helm provisioning
│   ├── variables.tf
│   ├── outputs.tf
│   ├── kind-config.yaml
│   └── terraform.tfvars.example
├── README.md
└── ai-usage.md
```

---

## Prerequisites

- Docker
- Kubernetes cluster (or [kind](https://kind.sigs.k8s.io/) for local development)
- kubectl
- Helm 3
- Terraform >= 1.5 (optional, for IaC provisioning)

---

## Quick Start — Local Deployment

### 1. Create a kind cluster

```bash
kind create cluster --name api-platform --config terraform/kind-config.yaml
```

### 2. Build and load the microservice image

```bash
cd microservice
docker build -t user-service:latest .
kind load docker-image user-service:latest --name api-platform
```

### 3. Deploy with Helm

```bash
# Create namespace
kubectl apply -f k8s/namespace.yaml

# Deploy user-service
helm install user-service helm/user-service -n api-platform

# Deploy Kong
helm install kong helm/kong -n api-platform

# Deploy CrowdSec
helm install crowdsec helm/crowdsec -n api-platform
```

### 4. Verify deployment

```bash
kubectl get pods -n api-platform
kubectl get svc -n api-platform
```

### 5. Port-forward Kong proxy

```bash
kubectl port-forward svc/kong-kong-gateway-proxy 8000:8000 -n api-platform
```

---

## Quick Start — Terraform Deployment

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars with your secrets

terraform init
terraform plan
terraform apply
```

---

## Testing

### Test Health Endpoint (No Auth)

```bash
curl -i http://localhost:8000/health
# Expected: 200 OK {"status": "healthy", "service": "user-service"}
```

### Test Login

```bash
curl -i -X POST http://localhost:8000/login \
  -H "Content-Type: application/json" \
  -d '{"username": "admin", "password": "admin123"}'
# Expected: 200 OK {"token": "<jwt>", "username": "admin"}
```

### Test Protected Endpoint (JWT Required)

```bash
# Without token — should return 401
curl -i http://localhost:8000/users

# With token — should return 200
TOKEN=$(curl -s -X POST http://localhost:8000/login \
  -H "Content-Type: application/json" \
  -d '{"username": "admin", "password": "admin123"}' | jq -r '.token')

curl -i http://localhost:8000/users \
  -H "Authorization: Bearer $TOKEN"
# Expected: 200 OK {"users": [...]}
```

### Test Token Verification (No Auth at Gateway)

```bash
curl -i http://localhost:8000/verify \
  -H "Authorization: Bearer $TOKEN"
# Expected: 200 OK {"valid": true, "payload": {...}}
```

### Test Rate Limiting

```bash
# Send 12 rapid requests — last 2 should be rate-limited
for i in $(seq 1 12); do
  echo "Request $i:"
  curl -s -o /dev/null -w "HTTP %{http_code}\n" http://localhost:8000/health
done
# Expected: first 10 return 200, then 429 Too Many Requests

# Check rate limit headers
curl -i http://localhost:8000/health
# Headers: X-RateLimit-Limit-Minute, X-RateLimit-Remaining-Minute
```

### Test IP Whitelisting

To test IP restriction, update `values.yaml` to restrict allowed CIDRs:

```yaml
# In helm/kong/values.yaml, change ipRestriction.allow to:
ipRestriction:
  allow:
    - "192.168.1.0/24"   # Only allow this subnet
```

Then upgrade:

```bash
helm upgrade kong helm/kong -n api-platform
```

Requests from IPs outside `192.168.1.0/24` will receive:

```
HTTP/1.1 403 Forbidden
{"message": "Your IP address is not allowed"}
```

### Test DDoS Protection (CrowdSec)

CrowdSec monitors Kong logs for attack patterns (HTTP flood, CVE probes, aggressive crawling).

```bash
# Simulate rapid flood (triggers crowdsecurity/http-dos scenario)
for i in $(seq 1 200); do
  curl -s -o /dev/null http://localhost:8000/health &
done
wait

# Check CrowdSec decisions
kubectl exec -n api-platform deploy/crowdsec -- cscli decisions list
# Expected: your IP banned for 4h

# Check alerts
kubectl exec -n api-platform deploy/crowdsec -- cscli alerts list
```

---

## Custom Lua Plugin — request-enricher

The `request-enricher` plugin runs on every request and provides:

1. **Request header injection**: Adds `X-Platform-Request-Id`, `X-Platform-Gateway`, `X-Platform-Timestamp`, `X-Platform-Client-IP` to upstream requests.
2. **User extraction**: If a JWT token is present, extracts the `username` claim and injects `X-Platform-Authenticated-User`.
3. **Response headers**: Adds `X-Platform-Powered-By` and `X-Platform-Upstream-Latency-Ms` to client responses.
4. **Structured logging**: Logs method, path, IP, status, and latency in structured format.

Verify with:

```bash
curl -i http://localhost:8000/health
# Response headers should include:
# X-Platform-Powered-By: Kong API Gateway
# X-Platform-Upstream-Latency-Ms: <number>
```

---

## DDoS Protection — CrowdSec

### Why CrowdSec?

CrowdSec was chosen over alternatives for these reasons:

| Criteria                | CrowdSec | ModSecurity | Envoy Rate Limit |
|-------------------------|----------|-------------|-------------------|
| Open source             | Yes      | Yes         | Yes               |
| Behavioral detection    | Yes      | No (rules)  | No                |
| Community threat intel  | Yes      | No          | No                |
| Kong integration        | Native   | Requires NGINX | Separate service |
| Kubernetes native       | Yes      | Moderate    | Yes               |
| Self-managed            | Yes      | Yes         | Yes               |

**Key advantages:**
- **Behavioral analysis**: Detects DDoS via log analysis rather than static rules.
- **Community blocklists**: Crowdsourced threat intelligence (opt-in).
- **Lightweight**: Reads logs asynchronously; no inline latency penalty.
- **Kong-native bouncer**: The CrowdSec Lua bouncer runs inside Kong, making ban enforcement instant.

### Integration with Kong and Kubernetes

1. **CrowdSec Agent** runs as a Deployment in the `api-platform` namespace, reading Kong access logs.
2. **Scenarios** (`http-dos`, `base-http-scenarios`, `http-cve`) analyze log patterns to detect malicious behavior.
3. **Decisions** (bans) are stored in the CrowdSec Local API (LAPI).
4. **Kong Bouncer** (Lua plugin or sidecar) queries LAPI on each request and blocks banned IPs with `403`.

---

## Configuration Reference

### Key Environment Variables (User Service)

| Variable         | Default                               | Description                  |
|------------------|---------------------------------------|------------------------------|
| `JWT_SECRET`     | `super-secret-key-change-me`          | JWT signing secret           |
| `KONG_JWT_KEY`   | `user-service-key`                    | Kong consumer credential key |
| `SQLITE_DB_PATH` | `/data/sqlite.db`                     | SQLite database file path    |
| `PORT`           | `5000`                                | HTTP listen port             |

### Default Users (Seeded on First Start)

| Username | Password   | Email              |
|----------|------------|--------------------|
| admin    | admin123   | admin@example.com  |
| alice    | alice123   | alice@example.com  |
| bob      | bob123     | bob@example.com    |

---

## Production Considerations

- Replace JWT secret with a cryptographically strong random value.
- Use a persistent volume for SQLite or migrate to PostgreSQL.
- Restrict `ipRestriction.allow` to your organization's CIDR ranges.
- Enable TLS termination on Kong or via an ingress controller.
- Configure CrowdSec community blocklists for broader threat coverage.
- Set up monitoring with Prometheus + Grafana for Kong and CrowdSec metrics.


kubectl port-forward svc/kong-gateway-proxy 8000:8000 -n api-platform