# Remote state in Azure Storage, authenticated with Microsoft Entra ID (no storage keys).
# scripts/bootstrap.ps1 replaces storage_account_name; the pipeline sets key to <subscription-id>/<prefix>.tfstate.
terraform {
  backend "azurerm" {
    use_azuread_auth     = true
    storage_account_name = "REPLACE_ME"
    container_name       = "tfstate"
  }
}
