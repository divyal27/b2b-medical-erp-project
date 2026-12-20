<#
.SYNOPSIS
  Build and deploy EduBlitz Medical B2B ERP to a local Kubernetes cluster (No AWS).
.PARAMETER Target
  Local cluster type: minikube, kind, or docker-desktop (default: docker-desktop)
.PARAMETER KindCluster
  Cluster name when Target is kind (default: med-erp)
.PARAMETER SkipBuild
  Skip Docker image build step
#>
param(
  [ValidateSet("minikube", "kind", "docker-desktop")]
  [string]$Target = "docker-desktop",
  [string]$KindCluster = "med-erp",
  [switch]$SkipBuild
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $RepoRoot

try {
  $services = @("user-service", "product-service", "order-service", "frontend")

  if (-not $SkipBuild) {
    Write-Host "==> Building Docker images locally..." -ForegroundColor Cyan
    foreach ($svc in $services) {
      Write-Host "Building med-erp/${svc}:local ..."
      docker build -t "med-erp/${svc}:local" "$svc/"
      if ($LASTEXITCODE -ne 0) { throw "Docker build failed for $svc" }
    }
  }

  if ($Target -eq "minikube") {
    Write-Host "==> Loading images into Minikube..." -ForegroundColor Cyan
    foreach ($svc in $services) {
      minikube image load "med-erp/${svc}:local"
      if ($LASTEXITCODE -ne 0) { throw "minikube image load failed for $svc" }
    }
  }
  elseif ($Target -eq "kind") {
    Write-Host "==> Loading images into kind cluster '$KindCluster'..." -ForegroundColor Cyan
    $imgs = $services | ForEach-Object { "med-erp/${_}:local" }
    kind load docker-image @imgs --name $KindCluster
    if ($LASTEXITCODE -ne 0) { throw "kind load docker-image failed" }
  }

  Write-Host "==> Applying Kubernetes manifests..." -ForegroundColor Cyan
  kubectl apply -f k8s/namespace/
  kubectl apply -f k8s/configmaps/
  kubectl apply -f k8s/secrets/
  kubectl apply -f k8s/deployments/
  kubectl apply -f k8s/services/
  kubectl apply -f k8s/ingress/

  Write-Host "==> Waiting for deployments to become ready..." -ForegroundColor Cyan
  foreach ($dep in @("mongodb", "user-service", "product-service", "order-service", "frontend")) {
    kubectl rollout status "deployment/$dep" -n med-erp --timeout=300s
  }

  Write-Host "`nDeployment complete!" -ForegroundColor Green
  Write-Host "Access options:"
  Write-Host "  1. Port-forward: kubectl port-forward -n med-erp svc/frontend 3000:80  -> http://localhost:3000"
  Write-Host "  2. NodePort (kind/Docker Desktop): http://localhost:30080"
  Write-Host "  3. Minikube service: minikube service frontend -n med-erp"
}
finally {
  Pop-Location
}
