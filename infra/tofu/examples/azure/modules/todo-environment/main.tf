# One environment of the TODO system on Azure: network, AKS, PostgreSQL, Key Vault, and the
# identity External Secrets uses to read the vault. Called once per environment (envs/*).

locals {
  name = "todo-${var.environment}"
  tags = {
    app         = "todo-system"
    environment = var.environment
    managed-by  = "opentofu"
  }
}

data "azurerm_client_config" "current" {}

resource "azurerm_resource_group" "this" {
  name     = "rg-${local.name}"
  location = var.location
  tags     = local.tags
}
