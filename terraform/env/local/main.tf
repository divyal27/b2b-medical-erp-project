################################################################################
# LOCAL Environment — Medical B2B ERP (Minikube / kind / Docker Desktop K8s)
# Zero AWS dependencies: uses local Terraform state + kubernetes + helm
################################################################################

terraform {
  required_version = ">= 1.5.0"

  required_providers {
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.30"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 2.13"
    }
  }

  backend "local" {
    path = "terraform.tfstate"
  }
}

provider "kubernetes" {
  config_path    = var.kubeconfig_path
  config_context = var.kube_context != "" ? var.kube_context : null
}

provider "helm" {
  kubernetes {
    config_path    = var.kubeconfig_path
    config_context = var.kube_context != "" ? var.kube_context : null
  }
}

# ── Namespace ──────────────────────────────────────────────────────────────────
resource "kubernetes_namespace_v1" "med_erp" {
  metadata {
    name = var.namespace
    labels = {
      "app.kubernetes.io/part-of" = "med-erp"
      environment                 = "local"
    }
  }
}

# ── NGINX Ingress Controller (replaces AWS ALB Ingress Controller) ─────────────
resource "helm_release" "ingress_nginx" {
  count            = var.install_ingress_nginx ? 1 : 0
  name             = "ingress-nginx"
  repository       = "https://kubernetes.github.io/ingress-nginx"
  chart            = "ingress-nginx"
  namespace        = "ingress-nginx"
  create_namespace = true
  wait             = true
  timeout          = 300

  set {
    name  = "controller.service.type"
    value = var.ingress_service_type
  }
}

# ── ConfigMaps & Secrets ───────────────────────────────────────────────────────
resource "kubernetes_config_map_v1" "app_config" {
  metadata {
    name      = "app-config"
    namespace = kubernetes_namespace_v1.med_erp.metadata[0].name
  }

  data = {
    JWT_EXPIRATION         = "86400000"
    JWT_REFRESH_EXPIRATION = "604800000"
    CORS_ALLOWED_ORIGINS   = var.cors_allowed_origins
    LOW_STOCK_THRESHOLD    = "10"
    PRODUCT_SERVICE_URL    = "http://product-service:8082/api/v1"
    USER_SERVICE_URL       = "http://user-service:8081/api/v1"
  }
}

resource "kubernetes_config_map_v1" "mongo_init" {
  metadata {
    name      = "mongo-init-script"
    namespace = kubernetes_namespace_v1.med_erp.metadata[0].name
  }

  data = {
    "init-mongo.js" = file("${path.module}/../../../docker/init-mongo.js")
  }
}

resource "kubernetes_secret_v1" "app_secrets" {
  metadata {
    name      = "app-secrets"
    namespace = kubernetes_namespace_v1.med_erp.metadata[0].name
  }

  data = {
    MONGO_ROOT_PASSWORD = var.mongo_root_password
    MONGODB_URI_USER    = "mongodb://admin:${var.mongo_root_password}@mongodb:27017/users_db?authSource=admin"
    MONGODB_URI_PRODUCT = "mongodb://admin:${var.mongo_root_password}@mongodb:27017/products_db?authSource=admin"
    MONGODB_URI_ORDER   = "mongodb://admin:${var.mongo_root_password}@mongodb:27017/orders_db?authSource=admin"
    JWT_SECRET          = var.jwt_secret
  }

  type = "Opaque"
}

# ── MongoDB (replaces MongoDB Atlas for offline/local runs) ────────────────────
resource "kubernetes_persistent_volume_claim_v1" "mongo_pvc" {
  metadata {
    name      = "mongo-pvc"
    namespace = kubernetes_namespace_v1.med_erp.metadata[0].name
  }

  spec {
    access_modes = ["ReadWriteOnce"]
    resources {
      requests = {
        storage = "2Gi"
      }
    }
  }
}

resource "kubernetes_deployment_v1" "mongodb" {
  metadata {
    name      = "mongodb"
    namespace = kubernetes_namespace_v1.med_erp.metadata[0].name
    labels    = { app = "mongodb" }
  }

  spec {
    replicas = 1
    strategy { type = "Recreate" }

    selector {
      match_labels = { app = "mongodb" }
    }

    template {
      metadata {
        labels = { app = "mongodb" }
      }

      spec {
        container {
          name              = "mongodb"
          image             = "mongo:7.0"
          image_pull_policy = "IfNotPresent"

          port { container_port = 27017 }

          env {
            name  = "MONGO_INITDB_ROOT_USERNAME"
            value = "admin"
          }

          env {
            name = "MONGO_INITDB_ROOT_PASSWORD"
            value_from {
              secret_key_ref {
                name = kubernetes_secret_v1.app_secrets.metadata[0].name
                key  = "MONGO_ROOT_PASSWORD"
              }
            }
          }

          volume_mount {
            name       = "mongo-data"
            mount_path = "/data/db"
          }

          volume_mount {
            name       = "mongo-init"
            mount_path = "/docker-entrypoint-initdb.d"
            read_only  = true
          }
        }

        volume {
          name = "mongo-data"
          persistent_volume_claim {
            claim_name = kubernetes_persistent_volume_claim_v1.mongo_pvc.metadata[0].name
          }
        }

        volume {
          name = "mongo-init"
          config_map {
            name = kubernetes_config_map_v1.mongo_init.metadata[0].name
          }
        }
      }
    }
  }
}

resource "kubernetes_service_v1" "mongodb" {
  metadata {
    name      = "mongodb"
    namespace = kubernetes_namespace_v1.med_erp.metadata[0].name
  }

  spec {
    selector = { app = "mongodb" }
    port {
      port        = 27017
      target_port = 27017
    }
  }
}

# ── Microservices (replaces EKS + ECR workloads) ───────────────────────────────
locals {
  backend_services = {
    user-service = {
      port       = 8081
      mongo_key  = "MONGODB_URI_USER"
      extra_envs = ["JWT_EXPIRATION", "JWT_REFRESH_EXPIRATION", "CORS_ALLOWED_ORIGINS"]
    }
    product-service = {
      port       = 8082
      mongo_key  = "MONGODB_URI_PRODUCT"
      extra_envs = ["CORS_ALLOWED_ORIGINS", "LOW_STOCK_THRESHOLD"]
    }
    order-service = {
      port       = 8083
      mongo_key  = "MONGODB_URI_ORDER"
      extra_envs = ["CORS_ALLOWED_ORIGINS", "PRODUCT_SERVICE_URL", "USER_SERVICE_URL"]
    }
  }
}

resource "kubernetes_deployment_v1" "backend" {
  for_each = local.backend_services

  metadata {
    name      = each.key
    namespace = kubernetes_namespace_v1.med_erp.metadata[0].name
    labels    = { app = each.key }
  }

  spec {
    replicas = var.backend_replicas

    selector {
      match_labels = { app = each.key }
    }

    template {
      metadata {
        labels = { app = each.key }
      }

      spec {
        container {
          name              = each.key
          image             = "${var.image_prefix}/${each.key}:${var.image_tag}"
          image_pull_policy = "IfNotPresent"

          port { container_port = each.value.port }

          env {
            name = "MONGODB_URI"
            value_from {
              secret_key_ref {
                name = kubernetes_secret_v1.app_secrets.metadata[0].name
                key  = each.value.mongo_key
              }
            }
          }

          env {
            name = "JWT_SECRET"
            value_from {
              secret_key_ref {
                name = kubernetes_secret_v1.app_secrets.metadata[0].name
                key  = "JWT_SECRET"
              }
            }
          }

          dynamic "env" {
            for_each = each.value.extra_envs
            content {
              name = env.value
              value_from {
                config_map_key_ref {
                  name = kubernetes_config_map_v1.app_config.metadata[0].name
                  key  = env.value
                }
              }
            }
          }

          resources {
            requests = {
              cpu    = "150m"
              memory = "384Mi"
            }
            limits = {
              cpu    = "500m"
              memory = "768Mi"
            }
          }

          readiness_probe {
            http_get {
              path = "/api/v1/actuator/health/readiness"
              port = each.value.port
            }
            initial_delay_seconds = 30
            period_seconds        = 10
          }

          liveness_probe {
            http_get {
              path = "/api/v1/actuator/health/liveness"
              port = each.value.port
            }
            initial_delay_seconds = 60
            period_seconds        = 30
          }
        }
      }
    }
  }

  depends_on = [kubernetes_service_v1.mongodb]
}

resource "kubernetes_service_v1" "backend" {
  for_each = local.backend_services

  metadata {
    name      = each.key
    namespace = kubernetes_namespace_v1.med_erp.metadata[0].name
  }

  spec {
    selector = { app = each.key }
    port {
      port        = each.value.port
      target_port = each.value.port
    }
  }
}

# ── Frontend (replaces S3 + CloudFront) ────────────────────────────────────────
resource "kubernetes_deployment_v1" "frontend" {
  metadata {
    name      = "frontend"
    namespace = kubernetes_namespace_v1.med_erp.metadata[0].name
    labels    = { app = "frontend" }
  }

  spec {
    replicas = 1

    selector {
      match_labels = { app = "frontend" }
    }

    template {
      metadata {
        labels = { app = "frontend" }
      }

      spec {
        container {
          name              = "frontend"
          image             = "${var.image_prefix}/frontend:${var.image_tag}"
          image_pull_policy = "IfNotPresent"

          port { container_port = 80 }

          readiness_probe {
            http_get {
              path = "/health"
              port = 80
            }
            initial_delay_seconds = 5
            period_seconds        = 10
          }
        }
      }
    }
  }
}

resource "kubernetes_service_v1" "frontend" {
  metadata {
    name      = "frontend"
    namespace = kubernetes_namespace_v1.med_erp.metadata[0].name
  }

  spec {
    type     = "NodePort"
    selector = { app = "frontend" }
    port {
      port        = 80
      target_port = 80
      node_port   = 30080
    }
  }
}

# ── NGINX Ingress (replaces AWS ALB Ingress) ───────────────────────────────────
resource "kubernetes_ingress_v1" "med_erp" {
  metadata {
    name      = "med-erp-ingress"
    namespace = kubernetes_namespace_v1.med_erp.metadata[0].name
    annotations = {
      "nginx.ingress.kubernetes.io/proxy-body-size" = "10m"
    }
  }

  spec {
    ingress_class_name = "nginx"

    rule {
      http {
        path {
          path      = "/api/v1/auth"
          path_type = "Prefix"
          backend {
            service {
              name = "user-service"
              port { number = 8081 }
            }
          }
        }
        path {
          path      = "/api/v1/users"
          path_type = "Prefix"
          backend {
            service {
              name = "user-service"
              port { number = 8081 }
            }
          }
        }
        path {
          path      = "/api/v1/organizations"
          path_type = "Prefix"
          backend {
            service {
              name = "user-service"
              port { number = 8081 }
            }
          }
        }
        path {
          path      = "/api/v1/products"
          path_type = "Prefix"
          backend {
            service {
              name = "product-service"
              port { number = 8082 }
            }
          }
        }
        path {
          path      = "/api/v1/orders"
          path_type = "Prefix"
          backend {
            service {
              name = "order-service"
              port { number = 8083 }
            }
          }
        }
        path {
          path      = "/"
          path_type = "Prefix"
          backend {
            service {
              name = "frontend"
              port { number = 80 }
            }
          }
        }
      }
    }
  }

  depends_on = [helm_release.ingress_nginx]
}
