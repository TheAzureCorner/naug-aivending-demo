resource "azuread_application" "adev" {
  count            = var.create_adev_identity ? 1 : 0
  display_name     = "${var.adev_sp_display_name_prefix}-${local.name_suffix}-${local.unique_suffix}"
  sign_in_audience = "AzureADMyOrg"
}

resource "azuread_service_principal" "adev" {
  count     = var.create_adev_identity ? 1 : 0
  client_id = azuread_application.adev[0].client_id
}

resource "time_offset" "adev_secret_expiry" {
  count       = var.create_adev_identity ? 1 : 0
  offset_days = 90
}

resource "azuread_application_password" "adev" {
  count          = var.create_adev_identity ? 1 : 0
  application_id = azuread_application.adev[0].id
  end_date       = time_offset.adev_secret_expiry[0].rfc3339
}

resource "azurerm_role_assignment" "adev_rg_role" {
  count                = var.create_adev_identity ? 1 : 0
  scope                = azurerm_resource_group.this.id
  role_definition_name = var.adev_sp_role_definition_name
  principal_id         = azuread_service_principal.adev[0].object_id
}

# The pipeline identity needs data-plane rights to write the secrets below.
resource "azurerm_role_assignment" "deployer_secrets_officer" {
  count                = var.create_adev_identity ? 1 : 0
  scope                = azurerm_key_vault.app.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = data.azurerm_client_config.current.object_id
}

# New role assignments take a short while to reach Key Vault's data plane.
resource "time_sleep" "deployer_secrets_officer" {
  count           = var.create_adev_identity ? 1 : 0
  create_duration = "90s"
  depends_on      = [azurerm_role_assignment.deployer_secrets_officer]
}

resource "azurerm_key_vault_secret" "adev" {
  for_each = toset(var.create_adev_identity ? [
    "adev-sp-client-id",
    "adev-sp-client-secret",
    "adev-sp-subscription-id",
    "adev-sp-tenant-id",
  ] : [])

  name = each.key
  value = {
    adev-sp-client-id       = azuread_application.adev[0].client_id
    adev-sp-client-secret   = azuread_application_password.adev[0].value
    adev-sp-subscription-id = data.azurerm_client_config.current.subscription_id
    adev-sp-tenant-id       = data.azurerm_client_config.current.tenant_id
  }[each.key]
  key_vault_id    = azurerm_key_vault.app.id
  expiration_date = time_offset.adev_secret_expiry[0].rfc3339
  depends_on      = [time_sleep.deployer_secrets_officer]
}

# Earlier versions created one resource per secret; these keep migrated state in place.
moved {
  from = azurerm_key_vault_secret.adev_sp_client_id[0]
  to   = azurerm_key_vault_secret.adev["adev-sp-client-id"]
}

moved {
  from = azurerm_key_vault_secret.adev_sp_client_secret[0]
  to   = azurerm_key_vault_secret.adev["adev-sp-client-secret"]
}

moved {
  from = azurerm_key_vault_secret.adev_sp_subscription_id[0]
  to   = azurerm_key_vault_secret.adev["adev-sp-subscription-id"]
}

moved {
  from = azurerm_key_vault_secret.adev_sp_tenant_id[0]
  to   = azurerm_key_vault_secret.adev["adev-sp-tenant-id"]
}
