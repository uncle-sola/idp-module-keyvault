output "id" {
  description = "Resource ID of the Key Vault."
  value       = azurerm_key_vault.this.id
}

output "name" {
  description = "Name of the Key Vault."
  value       = azurerm_key_vault.this.name
}

output "vault_uri" {
  description = "Address applications use to reach the vault, e.g. https://example.vault.azure.net/."
  value       = azurerm_key_vault.this.vault_uri
}

output "private_ip_address" {
  description = "Private endpoint's IP address, or null if there is no private endpoint."
  value       = one(azurerm_private_endpoint.this[*].private_service_connection[0].private_ip_address)
}
