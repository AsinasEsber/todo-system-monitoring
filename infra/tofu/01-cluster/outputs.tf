# Read by layer 2 (02-platform) through its variables; no credentials in outputs.
output "kube_context" {
  description = "kubectl context of the new cluster."
  value       = kind_cluster.this.context_name
}

output "kubeconfig_path" {
  description = "File that holds the cluster credentials."
  value       = kind_cluster.this.kubeconfig_path
}

output "endpoint" {
  description = "Kubernetes API server endpoint."
  value       = kind_cluster.this.endpoint
}
