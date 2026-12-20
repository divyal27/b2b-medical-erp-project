# Local Kubernetes Deployment Guide (No AWS Required)

Run the entire DevOps stack locally on **Minikube**, **kind**, or **Docker Desktop Kubernetes** without an AWS account or MongoDB Atlas account.

## What Was Adapted from AWS

| AWS Component | Local Replacement |
| :--- | :--- |
| Amazon EKS | Minikube / kind / Docker Desktop Kubernetes |
| Amazon ECR (`YOUR_ECR_REGISTRY`) | Local images (`med-erp/*:local`) with `imagePullPolicy: IfNotPresent` |
| AWS ALB Ingress Controller | NGINX Ingress Controller (`ingressClassName: nginx`) |
| S3 + CloudFront (Frontend) | In-cluster `frontend` Nginx Deployment + reverse proxy (`/api/*`) |
| MongoDB Atlas | In-cluster `mongodb` Deployment + PVC (`mongo-pvc`) + `init-mongo.js` |
| AWS Terraform (`vpc`, `eks`, `ecr`) | Local Terraform (`terraform/env/local` using `kubernetes` + `helm`) |
| Jenkins AWS Pipelines | `jenkins/Jenkinsfile.local` and `.github/workflows/ci-local.yml` |

---

## Option A: Minikube

```powershell
# 1. Start Minikube (give at least 4 GB RAM for Java microservices + MongoDB)
minikube start --cpus=4 --memory=6144
minikube addons enable ingress
minikube addons enable metrics-server

# 2. Build images, load into Minikube, and deploy
.\scripts\local-k8s-deploy.ps1 -Target minikube

# 3. Access the app
minikube service frontend -n med-erp
# Or via port-forward:
kubectl port-forward -n med-erp svc/frontend 3000:80
```

---

## Option B: kind (Kubernetes in Docker)

```powershell
# 1. Create kind cluster with port mappings (80, 443, 30080)
kind create cluster --name med-erp --config scripts/kind-config.yaml

# 2. Install NGINX Ingress Controller for kind
kubectl apply -f https://raw.githubusercontent.com/kubernetes/ingress-nginx/main/deploy/static/provider/kind/deploy.yaml
kubectl wait --namespace ingress-nginx --for=condition=ready pod --selector=app.kubernetes.io/component=controller --timeout=120s

# 3. Build images, load into kind, and deploy
.\scripts\local-k8s-deploy.ps1 -Target kind -KindCluster med-erp

# 4. Access the app
# Open http://localhost (via Ingress) or http://localhost:30080 (NodePort)
```

---

## Option C: Docker Desktop Kubernetes

1. Open **Docker Desktop → Settings → Kubernetes → Enable Kubernetes**.
2. Deploy with:
   ```powershell
   .\scripts\local-k8s-deploy.ps1 -Target docker-desktop
   ```
3. Access at `http://localhost:30080` or via `kubectl port-forward -n med-erp svc/frontend 3000:80`.

---

## Option D: Deploy via Local Terraform (No AWS)

Instead of `kubectl apply`, you can provision the namespace, NGINX Ingress Helm chart, ConfigMaps, Secrets, MongoDB, microservices, frontend, and Ingress declaratively with Terraform:

```powershell
# Build (and load if using Minikube/kind) the Docker images first, then:
cd terraform/env/local
Copy-Item terraform.tfvars.example terraform.tfvars
terraform init
terraform plan
terraform apply
```

> **Note:** Use **either** `kubectl apply` **or** `terraform apply` for the `med-erp` namespace so Terraform manages state cleanly without resource conflicts.

---

## Option E: Local Docker Compose (Fastest Smoke Test)

```powershell
docker compose -f docker/docker-compose.yml up -d --build
# Frontend: http://localhost:3000
# Swagger UIs: http://localhost:8081/api/v1/swagger-ui.html (8082, 8083)
```
