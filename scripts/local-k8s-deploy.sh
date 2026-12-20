#!/usr/bin/env bash
set -euo pipefail

# Build and deploy EduBlitz Medical B2B ERP to a local Kubernetes cluster (No AWS).
# Usage: ./scripts/local-k8s-deploy.sh [minikube|kind|docker-desktop] [kind-cluster-name]

TARGET="${1:-minikube}"
KIND_CLUSTER="${2:-med-erp}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

SERVICES=(user-service product-service order-service frontend)

echo "==> Building Docker images locally..."
for svc in "${SERVICES[@]}"; do
  docker build -t "med-erp/${svc}:local" "${svc}/"
done

if [ "$TARGET" = "minikube" ]; then
  echo "==> Loading images into Minikube..."
  for svc in "${SERVICES[@]}"; do
    minikube image load "med-erp/${svc}:local"
  done
elif [ "$TARGET" = "kind" ]; then
  echo "==> Loading images into kind cluster '${KIND_CLUSTER}'..."
  kind load docker-image \
    med-erp/user-service:local \
    med-erp/product-service:local \
    med-erp/order-service:local \
    med-erp/frontend:local \
    --name "$KIND_CLUSTER"
fi

echo "==> Applying Kubernetes manifests..."
kubectl apply -f k8s/namespace/
kubectl apply -f k8s/configmaps/
kubectl apply -f k8s/secrets/
kubectl apply -f k8s/deployments/
kubectl apply -f k8s/services/
kubectl apply -f k8s/ingress/

echo "==> Waiting for deployments..."
for dep in mongodb user-service product-service order-service frontend; do
  kubectl rollout status "deployment/${dep}" -n med-erp --timeout=300s
done

echo "Done! Run: kubectl port-forward -n med-erp svc/frontend 3000:80"
