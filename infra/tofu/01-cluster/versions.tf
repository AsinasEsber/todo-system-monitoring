terraform {
  required_version = "~> 1.13"

  required_providers {
    kind = {
      source  = "tehcyx/kind"
      version = "~> 0.13"
    }
  }

  # Local state for the lecture. In a team the state lives in a shared, locked backend, e.g.:
  #   backend "azurerm" { storage_account_name = "...", container_name = "tofu-state",
  #                       key = "todo/cluster.tfstate", use_azuread_auth = true }
  # backend "local" is the default; the file is terraform.tfstate next to this file.

  # The state of this layer contains the cluster's admin client key, so it is encrypted.
  # OpenTofu feature (since 1.7). Lose the passphrase and the state can no longer be read.
  encryption {
    key_provider "pbkdf2" "state" {
      passphrase = var.state_passphrase
    }
    method "aes_gcm" "state" {
      keys = key_provider.pbkdf2.state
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
