# Kubernetes Deployment Guide (Local: Minikube / kind / Docker Desktop)

## 1. Build Local Images

```bash
docker build -t med-erp/user-service:local user-service/
docker build -t med-erp/product-service:local product-service/
docker build -t med-erp/order-service:local order-service/
docker build -t med-erp/frontend:local frontend/
```

If using **Minikube**:
```bash
minikube image load med-erp/user-service:local
minikube image load med-erp/product-service:local
minikube image load med-erp/order-service:local
minikube image load med-erp/frontend:local
```

If using **kind**:
```bash
kind load docker-image med-erp/user-service:local med-erp/product-service:local med-erp/order-service:local med-erp/frontend:local --name med-erp
```

## 2. Apply Manifests (respect dependencies)

```bash
# 1. Namespace
kubectl apply -f namespace/

# 2. Config & Secrets (local MongoDB + JWT)
kubectl apply -f configmaps/
kubectl apply -f secrets/

# 3. Workloads (MongoDB + microservices + frontend) & Services
kubectl apply -f deployments/
kubectl apply -f services/

# 4. Autoscaling (optional — requires metrics-server)
kubectl apply -f hpa/

# 5. Ingress (after NGINX Ingress Controller is enabled/installed)
kubectl apply -f ingress/
```

## 3. Check Status & Access

```bash
kubectl get pods -n med-erp
kubectl get svc -n med-erp
kubectl get ingress -n med-erp

# Quickest way to access frontend on any local cluster:
kubectl port-forward -n med-erp svc/frontend 3000:80
# Open http://localhost:3000
```
