terraform {
  required_version = "~> 1.17"

  required_providers {
    azuread = {
      source  = "hashicorp/azuread"
      version = "~> 3.10"
    }
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.16"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.9"
    }
    time = {
      source  = "hashicorp/time"
      version = "~> 0.14"
    }
  }
}

# Credentials and subscription come from ARM_* environment variables (OIDC in CI, Azure CLI locally).
provider "azurerm" {
  # A freshly vended subscription has nothing registered, and azurerm v5 no longer registers anything by default.
  resource_provider_registrations = "none"
  resource_providers_to_register = [
    "Microsoft.CognitiveServices",
    "Microsoft.KeyVault",
    "Microsoft.Network",
    "Microsoft.Storage",
  ]
  storage_use_azuread = true

  features {
    key_vault {
      # Purge protection is on, so the vault can't be purged - it's soft-deleted and expires instead.
      purge_soft_delete_on_destroy = false
    }
  }
}

provider "azuread" {}
