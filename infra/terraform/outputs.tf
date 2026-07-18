output "resource_group_name" {
  value = azurerm_resource_group.this.name
}

output "architecture_type" {
  value = lower(var.architecture_type)
}

output "function_app_name" {
  value = try(azurerm_linux_function_app.this[0].name, null)
}

output "approval_storage_account_name" {
  value = try(azurerm_storage_account.approvals[0].name, null)
}

output "approval_table_name" {
  value = try(azurerm_storage_table.approvals[0].name, null)
}

output "vnet_name" {
  value = azurerm_virtual_network.app_lz.name
}

output "workload_subnet_name" {
  value = azurerm_subnet.workload.name
}

output "private_endpoint_subnet_name" {
  value = azurerm_subnet.private_endpoints.name
}

output "application_storage_account_name" {
  value = azurerm_storage_account.app_private.name
}

output "key_vault_name" {
  value = azurerm_key_vault.app.name
}

output "openai_name" {
  value = try(azurerm_cognitive_account.openai[0].name, null)
}

output "adev_service_principal_client_id" {
  value = try(azuread_application.adev[0].client_id, null)
}

output "adev_service_principal_object_id" {
  value = try(azuread_service_principal.adev[0].object_id, null)
}

output "adev_key_vault_secret_names" {
  value = var.create_adev_identity ? {
    client_id       = azurerm_key_vault_secret.adev_sp_client_id[0].name
    client_secret   = azurerm_key_vault_secret.adev_sp_client_secret[0].name
    tenant_id       = azurerm_key_vault_secret.adev_sp_tenant_id[0].name
    subscription_id = azurerm_key_vault_secret.adev_sp_subscription_id[0].name
  } : null
}
