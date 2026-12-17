# Managed PostgreSQL replaces the in-cluster StatefulSet (chart: postgres.enabled=false,
# postgres.external.host = the server's FQDN).
resource "random_password" "db_admin" {
  length  = 32
  special = false
}

resource "azurerm_postgresql_flexible_server" "this" {
  name                          = "psql-${local.name}"
  location                      = azurerm_resource_group.this.location
  resource_group_name           = azurerm_resource_group.this.name
  version                       = "17"
  sku_name                      = var.db_sku_name
  storage_mb                    = var.db_storage_mb
  backup_retention_days         = var.db_backup_retention_days
  delegated_subnet_id           = azurerm_subnet.db.id
  private_dns_zone_id           = azurerm_private_dns_zone.db.id
  public_network_access_enabled = false
  administrator_login           = "todoadmin"
  administrator_password        = random_password.db_admin.result
  tags                          = local.tags

  dynamic "high_availability" {
    for_each = var.db_high_availability ? [1] : []
    content {
      mode = "ZoneRedundant"
    }
  }

  # The server needs the DNS zone linked to the VNet before it can be created.
  depends_on = [azurerm_private_dns_zone_virtual_network_link.db]

  lifecycle {
    ignore_changes = [zone, high_availability[0].standby_availability_zone] # Azure may swap zones on failover
  }
}

resource "azurerm_postgresql_flexible_server_database" "app" {
  for_each = toset(["todo", "activity"]) # one database per service, as in the chart

  name      = each.key
  server_id = azurerm_postgresql_flexible_server.this.id
  charset   = "UTF8"
  collation = "en_US.utf8"
}
