resource "azurerm_kubernetes_cluster" "this" {
  name                = "aks-${local.name}"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  dns_prefix          = "aks-${local.name}"
  sku_tier            = var.environment == "prod" ? "Standard" : "Free" # SLA only where it matters
  tags                = local.tags

  default_node_pool {
    name                 = "system"
    vm_size              = var.aks_node_vm_size
    vnet_subnet_id       = azurerm_subnet.aks.id
    auto_scaling_enabled = true
    min_count            = var.aks_node_count.min
    max_count            = var.aks_node_count.max
  }

  identity {
    type = "SystemAssigned"
  }

  # Required since azurerm v5: Manual = classic node pools as above, Auto = node auto-provisioning.
  node_provisioning_profile {
    mode = "Manual"
  }

  oidc_issuer_enabled       = true
  workload_identity_enabled = true # pods get Azure identities without secrets

  role_based_access_control_enabled = true
  local_account_disabled            = true # only Entra ID identities, no shared admin cert

  azure_active_directory_role_based_access_control {
    azure_rbac_enabled     = true
    admin_group_object_ids = var.admin_group_object_ids
  }

  api_server_access_profile {
    authorized_ip_ranges = var.admin_cidrs
  }

  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    network_data_plane  = "cilium"
    network_policy      = "cilium" # NetworkPolicies from lecture 06 are enforced
  }

  lifecycle {
    ignore_changes = [default_node_pool[0].node_count] # owned by the cluster autoscaler
  }
}
