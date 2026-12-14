# Reads a vault back from Azure, so the apply tests check what exists and not what was asked for.

terraform {
  required_version = ">= 1.9.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 4.81.0, < 6.0.0"
    }
  }
}

variable "name" {
  description = "Name of the vault to read."
  type        = string
}

variable "resource_group_name" {
  description = "Resource group the vault is in."
  type        = string
}

data "azurerm_key_vault" "this" {
  name                = var.name
  resource_group_name = var.resource_group_name
}

output "public_network_access_enabled" {
  description = "Whether public access is on."
  value       = data.azurerm_key_vault.this.public_network_access_enabled
}

output "rbac_authorization_enabled" {
  description = "Whether the vault uses RBAC instead of access policies."
  value       = data.azurerm_key_vault.this.rbac_authorization_enabled
}

output "default_action" {
  description = "What the firewall does with traffic no rule allows."
  value       = data.azurerm_key_vault.this.network_acls[0].default_action
}

output "ip_rules" {
  description = "Public ranges the firewall allows."
  value       = toset(data.azurerm_key_vault.this.network_acls[0].ip_rules)
}
