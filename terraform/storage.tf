resource "azurerm_storage_account" "app_private" {
  name                            = substr("stapp${var.prefix}${local.unique_suffix}", 0, 24)
  resource_group_name             = azurerm_resource_group.this.name
  location                        = azurerm_resource_group.this.location
  account_tier                    = "Standard"
  account_replication_type        = "LRS"
  account_kind                    = "StorageV2"
  min_tls_version                 = "TLS1_2"
  allow_nested_items_to_be_public = false
  public_network_access           = "Disabled"
  shared_access_key_enabled       = false # Entra ID only - no account keys to leak
  tags                            = local.tags
}

resource "azurerm_private_dns_zone" "storage_blob" {
  name                = "privatelink.blob.core.windows.net"
  resource_group_name = azurerm_resource_group.this.name
  tags                = local.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "storage_blob" {
  name                = "pdnslink-${var.prefix}-blob-001"
  private_dns_zone_id = azurerm_private_dns_zone.storage_blob.id
  virtual_network_id  = azurerm_virtual_network.app_lz.id
  tags                = local.tags
}

resource "azurerm_private_endpoint" "storage" {
  name                = "pep-${var.prefix}-stapp-001"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  subnet_id           = azurerm_subnet.private_endpoints.id
  tags                = local.tags

  private_service_connection {
    name                           = "psc-${var.prefix}-stapp-001"
    private_connection_resource_id = azurerm_storage_account.app_private.id
    is_manual_connection           = false
    subresource_names              = ["blob"]
  }

  private_dns_zone_group {
    name                 = "default"
    private_dns_zone_ids = [azurerm_private_dns_zone.storage_blob.id]
  }
}
