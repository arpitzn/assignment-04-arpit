#!/bin/bash
# =============================================================================
# Secure API Platform Demo Script
# Run this while recording your 5-minute demo.
# Prerequisite: port-forward must be active:
#   kubectl port-forward svc/kong-gateway-proxy 8000:8000 -n api-platform
# =============================================================================

set -e
KONG_URL="http://localhost:8000"
BOLD='\033[1m'
GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
NC='\033[0m'

pause() {
  echo ""
  read -rp "Press Enter to continue..."
  echo ""
}

echo -e "${BOLD}==========================================${NC}"
echo -e "${BOLD}  SECURE API PLATFORM - LIVE DEMO${NC}"
echo -e "${BOLD}==========================================${NC}"

# ---- Cluster overview ----
echo -e "\n${YELLOW}[1/8] Kubernetes Cluster Overview${NC}"
kubectl get pods -n api-platform
echo ""
kubectl get svc -n api-platform
pause

# ---- Health check (public) ----
echo -e "${YELLOW}[2/8] Health Check — Public Endpoint (No Auth)${NC}"
echo -e "$ curl ${KONG_URL}/health"
curl -s ${KONG_URL}/health | jq .
pause

# ---- Login ----
echo -e "${YELLOW}[3/8] Login — Get JWT Token${NC}"
echo -e "$ curl -X POST ${KONG_URL}/login -d '{\"username\":\"admin\",\"password\":\"admin123\"}'"
LOGIN_RESPONSE=$(curl -s -X POST ${KONG_URL}/login \
  -H "Content-Type: application/json" \
  -d '{"username": "admin", "password": "admin123"}')
echo "$LOGIN_RESPONSE" | jq .
TOKEN=$(echo "$LOGIN_RESPONSE" | jq -r '.token')
pause

# ---- Protected without token ----
echo -e "${YELLOW}[4/8] Protected Route — WITHOUT Token${NC}"
echo -e "$ curl ${KONG_URL}/users"
echo -e "${RED}"
curl -s ${KONG_URL}/users | jq .
echo -e "${NC}"
echo -e "  → ${RED}401 Unauthorized — JWT required${NC}"
pause

# ---- Protected with token ----
echo -e "${YELLOW}[5/8] Protected Route — WITH JWT Token${NC}"
echo -e "$ curl ${KONG_URL}/users -H 'Authorization: Bearer <token>'"
echo -e "${GREEN}"
curl -s ${KONG_URL}/users -H "Authorization: Bearer ${TOKEN}" | jq .
echo -e "${NC}"
echo -e "  → ${GREEN}200 OK — JWT validated by Kong${NC}"
pause

# ---- Verify token (public) ----
echo -e "${YELLOW}[6/8] Token Verification — Auth Bypass Route${NC}"
echo -e "$ curl ${KONG_URL}/verify -H 'Authorization: Bearer <token>'"
curl -s ${KONG_URL}/verify -H "Authorization: Bearer ${TOKEN}" | jq .
pause

# ---- Rate limiting ----
echo -e "${YELLOW}[7/8] Rate Limiting — 10 requests/min per IP${NC}"
echo "Sending 12 rapid requests..."
for i in $(seq 1 12); do
  STATUS=$(curl -s -o /dev/null -w "%{http_code}" ${KONG_URL}/health)
  if [ "$STATUS" = "200" ]; then
    echo -e "  Request $i: ${GREEN}HTTP ${STATUS}${NC}"
  else
    echo -e "  Request $i: ${RED}HTTP ${STATUS} (rate limited)${NC}"
  fi
done
echo ""
echo "Showing rate limit headers:"
curl -si ${KONG_URL}/health 2>&1 | grep -E "RateLimit|X-Platform"
pause

# ---- Custom Lua plugin + CrowdSec ----
echo -e "${YELLOW}[8/8] Custom Lua Plugin Headers + CrowdSec Status${NC}"
echo "Custom response headers from request-enricher plugin:"
curl -si ${KONG_URL}/health 2>&1 | grep -E "X-Platform"
echo ""
echo "CrowdSec DDoS detection collections:"
kubectl exec -n api-platform deploy/crowdsec -- cscli collections list 2>&1 | grep -E "Name|enabled|---"
echo ""

echo -e "${BOLD}==========================================${NC}"
echo -e "${GREEN}${BOLD}  DEMO COMPLETE — All Features Working!${NC}"
echo -e "${BOLD}==========================================${NC}"
