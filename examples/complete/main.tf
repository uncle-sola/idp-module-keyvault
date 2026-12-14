# Every feature: private endpoint with DNS, one allowed public range, a role for the person running
# it, and audit logs. Purge protection is off only so that the example can be cleaned up.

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

variable "principal_type" {
  description = "What kind of identity is running the example: User or ServicePrincipal."
  type        = string
  default     = "User"
}

data "azurerm_client_config" "current" {}

# Vault names are unique across Azure
resource "random_string" "suffix" {
  length  = 6
  special = false
  upper   = false
}

resource "azurerm_resource_group" "example" {
  name     = "rg-keyvault-complete-${random_string.suffix.result}"
  location = "uksouth"
}

resource "azurerm_virtual_network" "example" {
  name                = "vnet-keyvault-complete"
  location            = azurerm_resource_group.example.location
  resource_group_name = azurerm_resource_group.example.name
  address_space       = ["192.168.200.0/24"]
}

resource "azurerm_subnet" "private_endpoints" {
  name                 = "snet-private-endpoints"
  resource_group_name  = azurerm_resource_group.example.name
  virtual_network_name = azurerm_virtual_network.example.name
  address_prefixes     = ["192.168.200.0/27"]
}

resource "azurerm_private_dns_zone" "keyvault" {
  name                = "privatelink.vaultcore.azure.net"
  resource_group_name = azurerm_resource_group.example.name
}

resource "azurerm_log_analytics_workspace" "example" {
  name                = "law-keyvault-complete"
  location            = azurerm_resource_group.example.location
  resource_group_name = azurerm_resource_group.example.name
  sku                 = "PerGB2018"
  retention_in_days   = 30
}

module "keyvault" {
  source = "../../"

  name                = "kv-complete-${random_string.suffix.result}"
  resource_group_name = azurerm_resource_group.example.name
  location            = azurerm_resource_group.example.location
  tenant_id           = data.azurerm_client_config.current.tenant_id

  sku_name                   = "standard"
  purge_protection_enabled   = false
  soft_delete_retention_days = 7

  allowed_ip_ranges = ["203.0.113.0/24"] # A documentation range; use your own

  private_endpoint = {
    name                 = "pep-keyvault-complete"
    subnet_id            = azurerm_subnet.private_endpoints.id
    private_dns_zone_ids = [azurerm_private_dns_zone.keyvault.id]
    private_ip_address   = "192.168.200.4" # The first address Azure leaves free. Leave out to let Azure choose
  }

  role_assignments = {
    me = {
      role           = "Key Vault Secrets Officer"
      principal_id   = data.azurerm_client_config.current.object_id
      principal_type = var.principal_type
    }
  }

  diagnostic_settings = {
    name                       = "to-log-analytics"
    log_analytics_workspace_id = azurerm_log_analytics_workspace.example.id
  }

  tags = {
    example = "complete"
  }
}

output "vault_uri" {
  description = "Address of the example vault."
  value       = module.keyvault.vault_uri
}

output "private_ip_address" {
  description = "Private endpoint's IP address."
  value       = module.keyvault.private_ip_address
}
