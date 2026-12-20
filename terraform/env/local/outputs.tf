output "namespace" {
  value = kubernetes_namespace_v1.med_erp.metadata[0].name
}

output "frontend_node_port" {
  value = kubernetes_service_v1.frontend.spec[0].port[0].node_port
}

output "access_instructions" {
  value = "Run: kubectl port-forward -n ${kubernetes_namespace_v1.med_erp.metadata[0].name} svc/frontend 3000:80  (then open http://localhost:3000)"
}
