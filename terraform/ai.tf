resource "azurerm_cognitive_account" "openai" {
  count                         = local.is_ai_architecture ? 1 : 0
  name                          = substr("aoai${var.prefix}${local.unique_suffix}", 0, 24)
  location                      = var.openai_location
  resource_group_name           = azurerm_resource_group.this.name
  kind                          = "OpenAI"
  sku_name                      = "S0"
  custom_subdomain_name         = substr("oa${var.prefix}${local.unique_suffix}", 0, 24)
  local_auth_enabled            = false # Entra ID tokens only - no API keys
  public_network_access_enabled = false
  tags                          = local.tags

  network_acls {
    default_action = "Deny"
    bypass         = "AzureServices"
  }
}

resource "azurerm_private_dns_zone" "openai" {
  count               = local.is_ai_architecture ? 1 : 0
  name                = "privatelink.openai.azure.com"
  resource_group_name = azurerm_resource_group.this.name
  tags                = local.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "openai" {
  count               = local.is_ai_architecture ? 1 : 0
  name                = "pdnslink-${var.prefix}-aoai-001"
  private_dns_zone_id = azurerm_private_dns_zone.openai[0].id
  virtual_network_id  = azurerm_virtual_network.app_lz.id
  tags                = local.tags
}

resource "azurerm_private_endpoint" "openai" {
  count               = local.is_ai_architecture ? 1 : 0
  name                = "pep-${var.prefix}-aoai-001"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  subnet_id           = azurerm_subnet.private_endpoints.id
  tags                = local.tags

  private_service_connection {
    name                           = "psc-${var.prefix}-aoai-001"
    private_connection_resource_id = azurerm_cognitive_account.openai[0].id
    is_manual_connection           = false
    subresource_names              = ["account"]
  }

  private_dns_zone_group {
    name                 = "default"
    private_dns_zone_ids = [azurerm_private_dns_zone.openai[0].id]
  }
}
