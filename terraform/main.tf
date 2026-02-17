############################################################
# Terraform — Kubernetes cluster provisioning + namespaces
#
# This configuration supports two modes:
#   1. Local development  — uses kind (Kubernetes in Docker)
#   2. Cloud / existing   — connects to an existing kubeconfig
#
# Switch via the `cluster_provider` variable.
############################################################

terraform {
  required_version = ">= 1.5.0"

  required_providers {
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.35"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 2.17"
    }
    null = {
      source  = "hashicorp/null"
      version = "~> 3.2"
    }
  }
}

# ---------- Provider configuration ----------

provider "kubernetes" {
  config_path    = var.kubeconfig_path
  config_context = var.kubeconfig_context
}

provider "helm" {
  kubernetes {
    config_path    = var.kubeconfig_path
    config_context = var.kubeconfig_context
  }
}

# ---------- kind cluster (local dev) ----------

resource "null_resource" "kind_cluster" {
  count = var.cluster_provider == "kind" ? 1 : 0

  provisioner "local-exec" {
    command = <<-EOT
      kind create cluster \
        --name ${var.cluster_name} \
        --config ${path.module}/kind-config.yaml \
        --wait 60s || true
    EOT
  }

  provisioner "local-exec" {
    when    = destroy
    command = "kind delete cluster --name ${var.cluster_name} || true"
  }
}

# ---------- Namespace ----------

resource "kubernetes_namespace" "api_platform" {
  depends_on = [null_resource.kind_cluster]

  metadata {
    name = var.namespace

    labels = {
      "app.kubernetes.io/part-of"    = "api-platform"
      "app.kubernetes.io/managed-by" = "terraform"
    }
  }
}

# ---------- Network Policy — deny all ingress by default ----------

resource "kubernetes_network_policy" "default_deny" {
  depends_on = [kubernetes_namespace.api_platform]

  metadata {
    name      = "default-deny-ingress"
    namespace = var.namespace
  }

  spec {
    pod_selector {}

    policy_types = ["Ingress"]
  }
}

# ---------- Network Policy — allow Kong to reach user-service ----------

resource "kubernetes_network_policy" "allow_kong_to_user_service" {
  depends_on = [kubernetes_namespace.api_platform]

  metadata {
    name      = "allow-kong-to-user-service"
    namespace = var.namespace
  }

  spec {
    pod_selector {
      match_labels = {
        app = "user-service"
      }
    }

    ingress {
      from {
        pod_selector {
          match_labels = {
            app = "kong-gateway"
          }
        }
      }

      ports {
        port     = "5000"
        protocol = "TCP"
      }
    }

    policy_types = ["Ingress"]
  }
}

# ---------- Network Policy — allow external to Kong proxy ----------

resource "kubernetes_network_policy" "allow_external_to_kong" {
  depends_on = [kubernetes_namespace.api_platform]

  metadata {
    name      = "allow-external-to-kong"
    namespace = var.namespace
  }

  spec {
    pod_selector {
      match_labels = {
        app = "kong-gateway"
      }
    }

    ingress {
      ports {
        port     = "8000"
        protocol = "TCP"
      }
    }

    policy_types = ["Ingress"]
  }
}

# ---------- Helm release: user-service ----------

resource "helm_release" "user_service" {
  depends_on = [kubernetes_namespace.api_platform]

  name      = "user-service"
  chart     = "${path.module}/../helm/user-service"
  namespace = var.namespace

  set {
    name  = "namespace"
    value = var.namespace
  }

  set_sensitive {
    name  = "secrets.jwtSecret"
    value = var.jwt_secret
  }

  set_sensitive {
    name  = "secrets.kongJwtKey"
    value = var.kong_jwt_key
  }
}

# ---------- Helm release: Kong ----------

resource "helm_release" "kong" {
  depends_on = [kubernetes_namespace.api_platform, helm_release.user_service]

  name      = "kong"
  chart     = "${path.module}/../helm/kong"
  namespace = var.namespace

  set {
    name  = "namespace"
    value = var.namespace
  }

  set_sensitive {
    name  = "jwt.secret"
    value = var.jwt_secret
  }

  set {
    name  = "jwt.key"
    value = var.kong_jwt_key
  }
}

# ---------- Helm release: CrowdSec ----------

resource "helm_release" "crowdsec" {
  depends_on = [kubernetes_namespace.api_platform, helm_release.kong]

  name      = "crowdsec"
  chart     = "${path.module}/../helm/crowdsec"
  namespace = var.namespace

  set {
    name  = "namespace"
    value = var.namespace
  }
}
