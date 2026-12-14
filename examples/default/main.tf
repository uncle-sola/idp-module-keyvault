# The smallest useful vault: no public access, no private endpoint. Purge protection is off only so
# that the example can be cleaned up; leave it on (the default) for anything you want to keep.

terraform {
  required_version = ">= 1.9.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 4.81.0, < 6.0.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}

provider "azurerm" {
  features {}
}

data "azurerm_client_config" "current" {}

# Vault names are unique across Azure
resource "random_string" "suffix" {
  length  = 6
  special = false
  upper   = false
}

resource "azurerm_resource_group" "example" {
  name     = "rg-keyvault-default-${random_string.suffix.result}"
  location = "uksouth"
}

module "keyvault" {
  source = "../../"

  name                = "kv-default-${random_string.suffix.result}"
  resource_group_name = azurerm_resource_group.example.name
  location            = azurerm_resource_group.example.location
  tenant_id           = data.azurerm_client_config.current.tenant_id

  purge_protection_enabled   = false
  soft_delete_retention_days = 7
}

output "vault_uri" {
  description = "Address of the example vault."
  value       = module.keyvault.vault_uri
}
