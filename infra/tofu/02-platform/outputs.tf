output "argocd_ui" {
  description = "How to open the Argo CD UI."
  value       = "kubectl --context ${var.kube_context} -n argocd port-forward svc/argocd-server 8080:443"
}

output "argocd_admin_password" {
  description = "Command that prints the initial admin password (the password itself stays out of the state outputs)."
  value       = "kubectl --context ${var.kube_context} -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d"
}

output "namespaces" {
  description = "Namespaces prepared for the TODO system."
  value       = sort([for ns in kubernetes_namespace_v1.env : ns.metadata[0].name])
}

output "gitops_bootstrap" {
  description = "Whether Argo CD was pointed at a GitOps repository."
  value       = var.gitops_repo_url == "" ? "skipped: set gitops_repo_url to hand over to todo-gitops" : "bootstrap Application -> ${var.gitops_repo_url}"
}
