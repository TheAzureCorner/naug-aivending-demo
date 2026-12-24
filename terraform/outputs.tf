output "adev_key_vault_secret_names" {
  type        = list(string)
  description = "Key Vault secret names holding the optional ADev service principal details."
  value       = sort(keys(azurerm_key_vault_secret.adev))
}

output "adev_service_principal_client_id" {
  type        = string
  description = "Client ID of the optional ADev service principal, or null when it wasn't created."
  value       = try(azuread_application.adev[0].client_id, null)
}

output "architecture_type" {
  type        = string
  description = "The landing zone profile that was deployed: baseline or ai."
  value       = lower(var.architecture_type)
}

output "key_vault_name" {
  type        = string
  description = "Name of the landing zone Key Vault."
  value       = azurerm_key_vault.app.name
}

output "openai_endpoint" {
  type        = string
  description = "Azure OpenAI endpoint for the ai profile, or null for baseline. Reachable only over the private endpoint."
  value       = try(azurerm_cognitive_account.openai[0].endpoint, null)
}

output "resource_group_name" {
  type        = string
  description = "Name of the vended landing zone resource group."
  value       = azurerm_resource_group.this.name
}

output "resource_group_portal_url" {
  type        = string
  description = "Link to the landing zone resource group in the Azure portal."
  value       = "https://portal.azure.com/#resource${azurerm_resource_group.this.id}"
}

output "storage_account_name" {
  type        = string
  description = "Name of the private application storage account."
  value       = azurerm_storage_account.app_private.name
}

output "vnet_name" {
  type        = string
  description = "Name of the landing zone virtual network."
  value       = azurerm_virtual_network.app_lz.name
}
