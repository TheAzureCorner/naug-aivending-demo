resource "random_string" "suffix" {
  length  = 5
  upper   = false
  lower   = true
  numeric = true
  special = false
}

locals {
  architecture_type_normalized = lower(var.architecture_type)
  is_ai_architecture           = local.architecture_type_normalized == "ai"

  rg_name               = "rg-${var.prefix}-poc-${var.location}-${random_string.suffix.result}"
  plan_name             = "asp-${var.prefix}-${var.location}-001"
  ai_name               = "appi-${var.prefix}-${var.location}-001"
  func_name             = "func-${var.prefix}-${random_string.suffix.result}"
  storage_name          = substr(replace("st${var.prefix}${random_string.suffix.result}", "-", ""), 0, 24)
  table_name            = "ApprovalTickets"
  vnet_name             = "vnet-${var.prefix}-${var.location}-001"
  workload_subnet_name  = "snet-${var.prefix}-workload-001"
  endpoint_subnet_name  = "snet-${var.prefix}-privatelink-001"
  nsg_name              = "nsg-${var.prefix}-${var.location}-001"
  route_table_name      = "rt-${var.prefix}-${var.location}-001"
  kv_name               = substr(replace("kv-${var.prefix}-${random_string.suffix.result}", "-", ""), 0, 24)
  app_storage_name      = substr(replace("stapp${var.prefix}${random_string.suffix.result}", "-", ""), 0, 24)
  pe_storage_name       = "pep-${var.prefix}-stapp-001"
  pe_keyvault_name      = "pep-${var.prefix}-kv-001"
  storage_blob_dns_name = "privatelink.blob.core.windows.net"
  keyvault_dns_name     = "privatelink.vaultcore.azure.net"

  openai_name           = substr(replace("aoai${var.prefix}${random_string.suffix.result}", "-", ""), 0, 24)
  openai_pe_name        = "pep-${var.prefix}-aoai-001"
  openai_dns_zone_name  = "privatelink.openai.azure.com"
  openai_subdomain_name = substr(replace("oa${var.prefix}${random_string.suffix.result}", "-", ""), 0, 24)

  adev_sp_display_name             = "${var.adev_sp_display_name_prefix}-${var.prefix}-${var.location}-${random_string.suffix.result}"
  adev_sp_client_id_secret_name    = "adev-sp-client-id"
  adev_sp_client_secret_name       = "adev-sp-client-secret"
  adev_sp_tenant_id_secret_name    = "adev-sp-tenant-id"
  adev_sp_subscription_secret_name = "adev-sp-subscription-id"
  budget_amount_normalized         = trimspace(var.budget_amount)
  budget_tag_value                 = local.budget_amount_normalized != "" ? "£${local.budget_amount_normalized}" : ""

  ticket_tags = {
    partitionKey  = trimspace(var.partition_key)
    ticketId      = trimspace(var.ticket_id)
    status        = trimspace(var.ticket_status)
    scenario      = trimspace(var.ticket_scenario)
    approvedBy    = trimspace(var.approved_by)
    approvedAtUtc = trimspace(var.approved_at_utc)
    budget        = local.budget_tag_value
  }

  resource_tags = {
    for key, value in local.ticket_tags : key => value
    if value != ""
  }
}

resource "azurerm_resource_group" "this" {
  name     = local.rg_name
  location = var.location
  tags     = local.resource_tags
}

resource "azurerm_storage_account" "approvals" {
  count                           = var.deploy_decision_engine_resources ? 1 : 0
  name                            = local.storage_name
  resource_group_name             = azurerm_resource_group.this.name
  location                        = azurerm_resource_group.this.location
  account_tier                    = "Standard"
  account_replication_type        = "LRS"
  account_kind                    = "StorageV2"
  min_tls_version                 = "TLS1_2"
  allow_nested_items_to_be_public = false
  shared_access_key_enabled       = true

  blob_properties {
    delete_retention_policy {
      days = 7
    }
  }
}

resource "azurerm_virtual_network" "app_lz" {
  name                = local.vnet_name
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  address_space       = [var.vnet_cidr]
}

resource "azurerm_subnet" "workload" {
  name                 = local.workload_subnet_name
  resource_group_name  = azurerm_resource_group.this.name
  virtual_network_name = azurerm_virtual_network.app_lz.name
  address_prefixes     = [var.workload_subnet_cidr]
}

resource "azurerm_subnet" "private_endpoints" {
  name                              = local.endpoint_subnet_name
  resource_group_name               = azurerm_resource_group.this.name
  virtual_network_name              = azurerm_virtual_network.app_lz.name
  address_prefixes                  = [var.private_endpoint_subnet_cidr]
  private_endpoint_network_policies = "Disabled"
}

resource "azurerm_network_security_group" "workload" {
  name                = local.nsg_name
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name

  security_rule {
    name                       = "AllowHttpsOut"
    priority                   = 100
    direction                  = "Outbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "443"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
  }
}

resource "azurerm_subnet_network_security_group_association" "workload" {
  subnet_id                 = azurerm_subnet.workload.id
  network_security_group_id = azurerm_network_security_group.workload.id
}

resource "azurerm_route_table" "workload" {
  name                = local.route_table_name
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name

  route {
    name                   = "default-to-firewall"
    address_prefix         = "0.0.0.0/0"
    next_hop_type          = "VirtualAppliance"
    next_hop_in_ip_address = var.firewall_private_ip
  }
}

resource "azurerm_subnet_route_table_association" "workload" {
  subnet_id      = azurerm_subnet.workload.id
  route_table_id = azurerm_route_table.workload.id
}

resource "azurerm_storage_account" "app_private" {
  name                            = local.app_storage_name
  resource_group_name             = azurerm_resource_group.this.name
  location                        = azurerm_resource_group.this.location
  account_tier                    = "Standard"
  account_replication_type        = "LRS"
  account_kind                    = "StorageV2"
  min_tls_version                 = "TLS1_2"
  allow_nested_items_to_be_public = false
  shared_access_key_enabled       = true

  network_rules {
    default_action = "Deny"
    bypass         = ["AzureServices"]
  }
}

resource "azurerm_key_vault" "app" {
  name                       = local.kv_name
  location                   = azurerm_resource_group.this.location
  resource_group_name        = azurerm_resource_group.this.name
  tenant_id                  = data.azurerm_client_config.current.tenant_id
  sku_name                   = "standard"
  soft_delete_retention_days = 7
  purge_protection_enabled   = false

  network_acls {
    default_action = "Deny"
    bypass         = "AzureServices"
    ip_rules       = var.key_vault_allowed_ip_ranges
  }

  access_policy {
    tenant_id = data.azurerm_client_config.current.tenant_id
    object_id = data.azurerm_client_config.current.object_id

    secret_permissions = [
      "Get",
      "Set",
      "List",
      "Delete",
    ]
  }
}

resource "azuread_application" "adev" {
  count            = var.create_adev_identity ? 1 : 0
  display_name     = local.adev_sp_display_name
  sign_in_audience = "AzureADMyOrg"
}

resource "azuread_service_principal" "adev" {
  count     = var.create_adev_identity ? 1 : 0
  client_id = azuread_application.adev[0].client_id
}

resource "azuread_application_password" "adev" {
  count             = var.create_adev_identity ? 1 : 0
  application_id    = azuread_application.adev[0].id
  end_date_relative = "8760h"
}

resource "azurerm_role_assignment" "adev_rg_role" {
  count                = var.create_adev_identity ? 1 : 0
  scope                = azurerm_resource_group.this.id
  role_definition_name = var.adev_sp_role_definition_name
  principal_id         = azuread_service_principal.adev[0].object_id
}

resource "azurerm_key_vault_secret" "adev_sp_client_id" {
  count        = var.create_adev_identity ? 1 : 0
  name         = local.adev_sp_client_id_secret_name
  value        = azuread_application.adev[0].client_id
  key_vault_id = azurerm_key_vault.app.id
}

resource "azurerm_key_vault_secret" "adev_sp_client_secret" {
  count        = var.create_adev_identity ? 1 : 0
  name         = local.adev_sp_client_secret_name
  value        = azuread_application_password.adev[0].value
  key_vault_id = azurerm_key_vault.app.id
}

resource "azurerm_key_vault_secret" "adev_sp_tenant_id" {
  count        = var.create_adev_identity ? 1 : 0
  name         = local.adev_sp_tenant_id_secret_name
  value        = data.azurerm_client_config.current.tenant_id
  key_vault_id = azurerm_key_vault.app.id
}

resource "azurerm_key_vault_secret" "adev_sp_subscription_id" {
  count        = var.create_adev_identity ? 1 : 0
  name         = local.adev_sp_subscription_secret_name
  value        = data.azurerm_client_config.current.subscription_id
  key_vault_id = azurerm_key_vault.app.id
}

resource "azurerm_private_dns_zone" "storage_blob" {
  name                = local.storage_blob_dns_name
  resource_group_name = azurerm_resource_group.this.name
}

resource "azurerm_private_dns_zone_virtual_network_link" "storage_blob" {
  name                  = "pdnslink-${var.prefix}-blob-001"
  resource_group_name   = azurerm_resource_group.this.name
  private_dns_zone_name = azurerm_private_dns_zone.storage_blob.name
  virtual_network_id    = azurerm_virtual_network.app_lz.id
}

resource "azurerm_private_endpoint" "storage" {
  name                = local.pe_storage_name
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  subnet_id           = azurerm_subnet.private_endpoints.id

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

resource "azurerm_private_dns_zone" "keyvault" {
  name                = local.keyvault_dns_name
  resource_group_name = azurerm_resource_group.this.name
}

resource "azurerm_private_dns_zone_virtual_network_link" "keyvault" {
  name                  = "pdnslink-${var.prefix}-kv-001"
  resource_group_name   = azurerm_resource_group.this.name
  private_dns_zone_name = azurerm_private_dns_zone.keyvault.name
  virtual_network_id    = azurerm_virtual_network.app_lz.id
}

resource "azurerm_private_endpoint" "keyvault" {
  name                = local.pe_keyvault_name
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  subnet_id           = azurerm_subnet.private_endpoints.id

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

resource "azurerm_cognitive_account" "openai" {
  count               = local.is_ai_architecture ? 1 : 0
  name                = local.openai_name
  location            = var.openai_location
  resource_group_name = azurerm_resource_group.this.name
  kind                = "OpenAI"
  sku_name            = "S0"

  custom_subdomain_name = local.openai_subdomain_name

  network_acls {
    default_action = "Deny"
  }
}

resource "azurerm_private_dns_zone" "openai" {
  count               = local.is_ai_architecture ? 1 : 0
  name                = local.openai_dns_zone_name
  resource_group_name = azurerm_resource_group.this.name
}

resource "azurerm_private_dns_zone_virtual_network_link" "openai" {
  count                 = local.is_ai_architecture ? 1 : 0
  name                  = "pdnslink-${var.prefix}-aoai-001"
  resource_group_name   = azurerm_resource_group.this.name
  private_dns_zone_name = azurerm_private_dns_zone.openai[0].name
  virtual_network_id    = azurerm_virtual_network.app_lz.id
}

resource "azurerm_private_endpoint" "openai" {
  count               = local.is_ai_architecture ? 1 : 0
  name                = local.openai_pe_name
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  subnet_id           = azurerm_subnet.private_endpoints.id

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

resource "azurerm_storage_table" "approvals" {
  count                = var.deploy_decision_engine_resources ? 1 : 0
  name                 = local.table_name
  storage_account_name = azurerm_storage_account.approvals[0].name
}

resource "azurerm_service_plan" "this" {
  count               = var.deploy_decision_engine_resources ? 1 : 0
  name                = local.plan_name
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  os_type             = "Linux"
  sku_name            = "Y1"
}

resource "azurerm_application_insights" "this" {
  count               = var.deploy_decision_engine_resources ? 1 : 0
  name                = local.ai_name
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  application_type    = "web"
}

resource "azurerm_linux_function_app" "this" {
  count                      = var.deploy_decision_engine_resources ? 1 : 0
  name                       = local.func_name
  resource_group_name        = azurerm_resource_group.this.name
  location                   = azurerm_resource_group.this.location
  service_plan_id            = azurerm_service_plan.this[0].id
  storage_account_name       = azurerm_storage_account.approvals[0].name
  storage_account_access_key = azurerm_storage_account.approvals[0].primary_access_key

  identity {
    type = "SystemAssigned"
  }

  site_config {
    application_stack {
      python_version = "3.11"
    }
  }

  app_settings = {
    FUNCTIONS_WORKER_RUNTIME       = "python"
    SCM_DO_BUILD_DURING_DEPLOYMENT = "true"
    ENABLE_ORYX_BUILD              = "true"

    APPROVAL_STORAGE_ACCOUNT_NAME = azurerm_storage_account.approvals[0].name
    APPROVAL_TABLE_NAME           = azurerm_storage_table.approvals[0].name

    APPINSIGHTS_INSTRUMENTATIONKEY        = azurerm_application_insights.this[0].instrumentation_key
    APPLICATIONINSIGHTS_CONNECTION_STRING = azurerm_application_insights.this[0].connection_string
  }
}

resource "azurerm_role_assignment" "function_storage_table_contributor" {
  count                = var.deploy_decision_engine_resources ? 1 : 0
  scope                = azurerm_storage_account.approvals[0].id
  role_definition_name = "Storage Table Data Contributor"
  principal_id         = azurerm_linux_function_app.this[0].identity[0].principal_id
}

data "azurerm_client_config" "current" {}

// Ticket entities are seeded by scripts/seed-approval-tickets.ps1 to keep
// Terraform focused on infrastructure creation only.
