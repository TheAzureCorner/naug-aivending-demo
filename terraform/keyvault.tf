resource "azurerm_key_vault" "app" {
  name                          = substr("kv${var.prefix}${local.unique_suffix}", 0, 24)
  location                      = azurerm_resource_group.this.location
  resource_group_name           = azurerm_resource_group.this.name
  tenant_id                     = data.azurerm_client_config.current.tenant_id
  sku_name                      = "standard"
  rbac_authorization_enabled    = true
  purge_protection_enabled      = true # once on, it can never be turned off
  soft_delete_retention_days    = 7
  public_network_access_enabled = true
  tags                          = local.tags

  # The pipeline's runner IP is the only public address allowed, so it can write secrets.
  network_acls {
    default_action = "Deny"
    bypass         = "AzureServices"
    ip_rules       = var.key_vault_allowed_ip_ranges
  }
}

resource "azurerm_private_dns_zone" "keyvault" {
  name                = "privatelink.vaultcore.azure.net"
  resource_group_name = azurerm_resource_group.this.name
  tags                = local.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "keyvault" {
  name                = "pdnslink-${var.prefix}-kv-001"
  private_dns_zone_id = azurerm_private_dns_zone.keyvault.id
  virtual_network_id  = azurerm_virtual_network.app_lz.id
  tags                = local.tags
}

resource "azurerm_private_endpoint" "keyvault" {
  name                = "pep-${var.prefix}-kv-001"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  subnet_id           = azurerm_subnet.private_endpoints.id
  tags                = local.tags

  private_service_connection {
    name                           = "psc-${var.prefix}-kv-001"
    private_connection_resource_id = azurerm_key_vault.app.id
    is_manual_connection           = false
    subresource_names              = ["vault"]
  }

  private_dns_zone_group {
    name                 = "default"
    private_dns_zone_ids = [azurerm_private_dns_zone.keyvault.id]
  }
}
