locals {
  # Public access is only on when someone is allowed to use it
  public_network_access_enabled = length(var.allowed_ip_ranges) > 0
}

resource "azurerm_key_vault" "this" {
  #checkov:skip=CKV_AZURE_189:Public access is off unless the caller lists allowed_ip_ranges, and the firewall then denies everyone else
  #checkov:skip=CKV2_AZURE_32:The private endpoint is optional, because some callers have no virtual network
  #checkov:skip=CKV_AZURE_42:Purge protection is on by default. Callers can turn it off for short-lived vaults
  #checkov:skip=CKV_AZURE_110:Purge protection is on by default. Callers can turn it off for short-lived vaults
  name                = var.name
  location            = var.location
  resource_group_name = var.resource_group_name
  tenant_id           = var.tenant_id
  sku_name            = var.sku_name
  tags                = var.tags

  rbac_authorization_enabled = true
  purge_protection_enabled   = var.purge_protection_enabled
  soft_delete_retention_days = var.soft_delete_retention_days

  public_network_access_enabled = local.public_network_access_enabled

  network_acls {
    default_action = "Deny"
    bypass         = "AzureServices"
    ip_rules       = var.allowed_ip_ranges
  }
}

resource "azurerm_role_assignment" "this" {
  for_each = var.role_assignments

  scope                = azurerm_key_vault.this.id
  role_definition_name = each.value.role
  principal_id         = each.value.principal_id
  principal_type       = each.value.principal_type
}

resource "azurerm_private_endpoint" "this" {
  count = var.private_endpoint == null ? 0 : 1

  name                = var.private_endpoint.name
  location            = var.location
  resource_group_name = var.resource_group_name
  subnet_id           = var.private_endpoint.subnet_id
  tags                = var.tags

  private_service_connection {
    name                           = var.private_endpoint.name
    private_connection_resource_id = azurerm_key_vault.this.id
    subresource_names              = ["vault"]
    is_manual_connection           = false
  }

  dynamic "ip_configuration" {
    for_each = var.private_endpoint.private_ip_address == null ? [] : [var.private_endpoint.private_ip_address]

    content {
      name               = "default"
      private_ip_address = ip_configuration.value
      subresource_name   = "vault"
      member_name        = "default"
    }
  }

  dynamic "private_dns_zone_group" {
    for_each = length(var.private_endpoint.private_dns_zone_ids) > 0 ? [1] : []

    content {
      name                 = "default"
      private_dns_zone_ids = var.private_endpoint.private_dns_zone_ids
    }
  }
}

resource "azurerm_monitor_diagnostic_setting" "this" {
  count = var.diagnostic_settings == null ? 0 : 1

  name                       = var.diagnostic_settings.name
  target_resource_id         = azurerm_key_vault.this.id
  log_analytics_workspace_id = var.diagnostic_settings.log_analytics_workspace_id

  enabled_log {
    category_group = "audit"
  }

  enabled_metric {
    category = "AllMetrics"
  }
}
