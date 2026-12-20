variable "kubeconfig_path" {
  type        = string
  default     = "~/.kube/config"
  description = "Path to kubeconfig for Minikube, kind, or Docker Desktop Kubernetes"
}

variable "kube_context" {
  type        = string
  default     = ""
  description = "Optional kubectl context (e.g. minikube, kind-med-erp, docker-desktop). Leave empty for current-context."
}

variable "namespace" {
  type    = string
  default = "med-erp"
}

variable "image_prefix" {
  type        = string
  default     = "med-erp"
  description = "Docker image prefix (local tag prefix or Docker Hub/GHCR namespace)"
}

variable "image_tag" {
  type    = string
  default = "local"
}

variable "backend_replicas" {
  type    = number
  default = 1
}

variable "install_ingress_nginx" {
  type        = bool
  default     = true
  description = "Set false if ingress-nginx is already enabled (e.g. via `minikube addons enable ingress`)"
}

variable "ingress_service_type" {
  type        = string
  default     = "LoadBalancer"
  description = "Use NodePort on kind without MetalLB, or LoadBalancer on Minikube/Docker Desktop"
}

variable "cors_allowed_origins" {
  type    = string
  default = "http://localhost:3000,http://localhost:5173,http://localhost:8080,http://med-erp.local"
}

variable "mongo_root_password" {
  type      = string
  sensitive = true
  default   = "changeme"
}

variable "jwt_secret" {
  type      = string
  sensitive = true
  default   = "404E635266556A586E3272357538782F413F4428472B4B6250645367566B5970"
}
