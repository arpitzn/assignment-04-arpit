variable "cluster_provider" {
  description = "Cluster provider: 'kind' for local dev, 'existing' for pre-provisioned cluster"
  type        = string
  default     = "kind"

  validation {
    condition     = contains(["kind", "existing"], var.cluster_provider)
    error_message = "cluster_provider must be 'kind' or 'existing'."
  }
}

variable "cluster_name" {
  description = "Name of the kind cluster (only used when cluster_provider = kind)"
  type        = string
  default     = "api-platform"
}

variable "namespace" {
  description = "Kubernetes namespace for the API platform"
  type        = string
  default     = "api-platform"
}

variable "kubeconfig_path" {
  description = "Path to kubeconfig file"
  type        = string
  default     = "~/.kube/config"
}

variable "kubeconfig_context" {
  description = "Kubeconfig context to use (leave empty for current context)"
  type        = string
  default     = ""
}

variable "jwt_secret" {
  description = "JWT signing secret shared between user-service and Kong"
  type        = string
  sensitive   = true
  default     = "super-secret-key-change-me-in-production"
}

variable "kong_jwt_key" {
  description = "Kong JWT consumer key identifier"
  type        = string
  default     = "user-service-key"
}
