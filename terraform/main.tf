resource "random_string" "suffix" {
  length  = 5
  upper   = false
  lower   = true
  numeric = true
  special = false
}

resource "azurerm_resource_group" "this" {
  name     = "rg-${var.prefix}-poc-${var.location}-${local.unique_suffix}"
  location = var.location
  tags     = local.tags
}

data "azurerm_client_config" "current" {}
