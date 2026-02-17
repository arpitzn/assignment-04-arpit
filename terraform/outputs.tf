output "namespace" {
  description = "Kubernetes namespace where the platform is deployed"
  value       = kubernetes_namespace.api_platform.metadata[0].name
}

output "user_service_release" {
  description = "Helm release name for user-service"
  value       = helm_release.user_service.name
}

output "kong_release" {
  description = "Helm release name for Kong"
  value       = helm_release.kong.name
}

output "crowdsec_release" {
  description = "Helm release name for CrowdSec"
  value       = helm_release.crowdsec.name
}
