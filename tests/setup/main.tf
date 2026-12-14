# What the apply tests need around the vault: a network, a DNS zone and a log workspace, all in the
# existing module test resource group. Everything has the run's tag, so CI can find anything left over.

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

variable "test_resource_group_name" {
  description = "Existing resource group the tests create resources in."
  type        = string
}

variable "test_run_id" {
  description = "Identifies this run. Every resource is tagged with it."
  type        = string
}

variable "test_principal_type" {
  description = "What kind of identity is running the tests: ServicePrincipal in CI, User on your machine."
  type        = string
  default     = "ServicePrincipal"
}

data "azurerm_client_config" "current" {}

data "azurerm_resource_group" "test" {
  name = var.test_resource_group_name
}

resource "random_string" "suffix" {
  length  = 8
  special = false
  upper   = false
}

locals {
  tags = {
    purpose     = "module-test"
    test_run_id = var.test_run_id
  }
}

resource "azurerm_virtual_network" "test" {
  #checkov:skip=CKV2_AZURE_31:Short-lived test network
  name                = "vnet-test-${random_string.suffix.result}"
  location            = data.azurerm_resource_group.test.location
  resource_group_name = data.azurerm_resource_group.test.name
  address_space       = ["192.168.200.0/24"]
  tags                = local.tags
}

resource "azurerm_subnet" "test" {
  #checkov:skip=CKV2_AZURE_31:Short-lived test network
  name                 = "snet-test"
  resource_group_name  = data.azurerm_resource_group.test.name
  virtual_network_name = azurerm_virtual_network.test.name
  address_prefixes     = ["192.168.200.0/27"]
}

# A child name of the real zone, so that test runs at the same time don't clash in one resource group
resource "azurerm_private_dns_zone" "test" {
  name                = "${random_string.suffix.result}.privatelink.vaultcore.azure.net"
  resource_group_name = data.azurerm_resource_group.test.name
  tags                = local.tags
}

resource "azurerm_log_analytics_workspace" "test" {
  name                = "law-test-${random_string.suffix.result}"
  location            = data.azurerm_resource_group.test.location
  resource_group_name = data.azurerm_resource_group.test.name
  sku                 = "PerGB2018"
  retention_in_days   = 30
  tags                = local.tags
}

output "suffix" {
  description = "Random text that makes this run's names unique."
  value       = random_string.suffix.result
}

output "resource_group_name" {
  description = "Resource group the tests create resources in."
  value       = data.azurerm_resource_group.test.name
}

output "location" {
  description = "Region of the test resource group."
  value       = data.azurerm_resource_group.test.location
}

output "tenant_id" {
  description = "Tenant of the identity running the tests."
  value       = data.azurerm_client_config.current.tenant_id
}

output "principal_id" {
  description = "Object ID of the identity running the tests."
  value       = data.azurerm_client_config.current.object_id
}

output "principal_type" {
  description = "Kind of identity running the tests."
  value       = var.test_principal_type
}

output "subnet_id" {
  description = "Subnet for the private endpoint."
  value       = azurerm_subnet.test.id
}

output "private_dns_zone_id" {
  description = "DNS zone for the private endpoint."
  value       = azurerm_private_dns_zone.test.id
}

output "log_analytics_workspace_id" {
  description = "Workspace for the audit logs."
  value       = azurerm_log_analytics_workspace.test.id
}

output "tags" {
  description = "Tags that mark a resource as belonging to this run."
  value       = local.tags
}
