output "resource_group_name" {
  value = azurerm_resource_group.this.name
}

output "architecture_type" {
  value = lower(var.architecture_type)
}

output "function_app_name" {
  value = azurerm_linux_function_app.this.name
}

output "approval_storage_account_name" {
  value = azurerm_storage_account.approvals.name
}

output "approval_table_name" {
  value = azurerm_storage_table.approvals.name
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
  value = azuread_application.adev.client_id
}

output "adev_service_principal_object_id" {
  value = azuread_service_principal.adev.object_id
}

output "adev_key_vault_secret_names" {
  value = {
    client_id       = azurerm_key_vault_secret.adev_sp_client_id.name
    client_secret   = azurerm_key_vault_secret.adev_sp_client_secret.name
    tenant_id       = azurerm_key_vault_secret.adev_sp_tenant_id.name
    subscription_id = azurerm_key_vault_secret.adev_sp_subscription_id.name
  }
}
