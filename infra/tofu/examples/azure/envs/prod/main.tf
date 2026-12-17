# Root module for the prod environment: its own state, its own inputs, the shared module.
terraform {
  required_version = "~> 1.13"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.16"
    }
  }

  # Shared, locked state in Azure Blob Storage; CI authenticates with OIDC (no stored secret).
  # The storage account and the key below belong to a small bootstrap layer, created once.
  backend "azurerm" {
    storage_account_name = "sttodotofustate"
    container_name       = "tofu-state"
    key                  = "todo/prod.tfstate"
    use_azuread_auth     = true
    use_oidc             = true
  }

  # The state holds the database password: encrypted with a Key Vault key, one key per state.
  encryption {
    key_provider "azure_vault" "state" {
      vault_uri      = "https://kv-todo-tofu-state.vault.azure.net"
      vault_key_name = "tofu-state-prod"
      key_length     = 32
    }
    method "aes_gcm" "state" {
      keys = key_provider.azure_vault.state
    }
    state {
      method   = method.aes_gcm.state
      enforced = true
    }
    plan {
      method   = method.aes_gcm.state
      enforced = true
    }
  }
}

provider "azurerm" {
  features {}
}

module "todo" {
  source = "../../modules/todo-environment"

  environment              = "prod"
  address_space            = "10.30.0.0/16"
  aks_node_vm_size         = "Standard_D4s_v5"
  aks_node_count           = { min = 3, max = 6 }
  db_sku_name              = "GP_Standard_D2ds_v5"
  db_high_availability     = true
  db_backup_retention_days = 35
}

output "db_host" {
  value = module.todo.db_host
}

output "key_vault_uri" {
  value = module.todo.key_vault_uri
}
