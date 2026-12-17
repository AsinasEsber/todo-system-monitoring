output "resource_group" {
  value = azurerm_resource_group.this.name
}

output "aks_name" {
  description = "az aks get-credentials -g <resource_group> -n <aks_name> gives layer 2 its kubeconfig."
  value       = azurerm_kubernetes_cluster.this.name
}

output "db_host" {
  description = "Goes into the chart as postgres.external.host (via todo-gitops)."
  value       = azurerm_postgresql_flexible_server.this.fqdn
}

output "key_vault_uri" {
  value = azurerm_key_vault.this.vault_uri
}

output "external_secrets_client_id" {
  description = "Annotate the External Secrets service account with this client ID."
  value       = azurerm_user_assigned_identity.external_secrets.client_id
}
