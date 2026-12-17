# Root module for the staging environment: its own state, its own inputs, the shared module.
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
    key                  = "todo/staging.tfstate"
    use_azuread_auth     = true
    use_oidc             = true
  }

  # The state holds the database password: encrypted with a Key Vault key, one key per state.
  encryption {
    key_provider "azure_vault" "state" {
      vault_uri      = "https://kv-todo-tofu-state.vault.azure.net"
      vault_key_name = "tofu-state-staging"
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

  environment              = "staging"
  address_space            = "10.20.0.0/16"
  aks_node_vm_size         = "Standard_D2s_v5"
  aks_node_count           = { min = 2, max = 3 }
  db_sku_name              = "GP_Standard_D2ds_v5"
  db_high_availability     = false
  db_backup_retention_days = 7
}

output "db_host" {
  value = module.todo.db_host
}

output "key_vault_uri" {
  value = module.todo.key_vault_uri
}
