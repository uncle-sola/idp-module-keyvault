# Plan tests: what the module would create, and which inputs it refuses. The provider is mocked, so
# they need no Azure access and create nothing.

mock_provider "azurerm" {}

variables {
  name                = "kv-plan-test"
  resource_group_name = "rg-plan-test"
  location            = "uksouth"
  tenant_id           = "11111111-1111-1111-1111-111111111111"
}

# ---------- Defaults ----------

run "defaults_are_secure" {
  command = plan

  assert {
    condition     = azurerm_key_vault.this.rbac_authorization_enabled
    error_message = "RBAC authorization must be on."
  }
  assert {
    condition     = azurerm_key_vault.this.purge_protection_enabled
    error_message = "Purge protection must be on by default."
  }
  assert {
    condition     = azurerm_key_vault.this.soft_delete_retention_days == 90
    error_message = "Soft delete must keep deleted items for 90 days by default."
  }
  assert {
    condition     = !azurerm_key_vault.this.public_network_access_enabled
    error_message = "Public access must be off by default."
  }
  assert {
    condition     = azurerm_key_vault.this.network_acls[0].default_action == "Deny"
    error_message = "The firewall must deny by default."
  }
  assert {
    condition     = azurerm_key_vault.this.sku_name == "standard"
    error_message = "The default SKU must be standard."
  }
}

run "defaults_create_only_the_vault" {
  command = plan

  assert {
    condition     = length(azurerm_private_endpoint.this) == 0 && length(azurerm_role_assignment.this) == 0 && length(azurerm_monitor_diagnostic_setting.this) == 0
    error_message = "The private endpoint, role assignments and diagnostic setting must be optional."
  }
  assert {
    condition     = output.private_ip_address == null
    error_message = "private_ip_address must be null without a private endpoint."
  }
}

# ---------- Overrides ----------

run "settings_can_be_overridden" {
  command = plan

  variables {
    sku_name                   = "premium"
    purge_protection_enabled   = false
    soft_delete_retention_days = 7
    tags                       = { team = "payments" }
  }

  assert {
    condition = (
      azurerm_key_vault.this.sku_name == "premium" &&
      !azurerm_key_vault.this.purge_protection_enabled &&
      azurerm_key_vault.this.soft_delete_retention_days == 7 &&
      azurerm_key_vault.this.tags["team"] == "payments"
    )
    error_message = "The SKU, purge protection, retention and tags must come from the inputs."
  }
}

run "allowed_ips_open_the_firewall_only_to_them" {
  command = plan

  variables {
    allowed_ip_ranges = ["203.0.113.10", "198.51.100.0/24"]
  }

  assert {
    condition     = azurerm_key_vault.this.public_network_access_enabled
    error_message = "Public access must be on when there are allowed IPs."
  }
  assert {
    condition     = azurerm_key_vault.this.network_acls[0].default_action == "Deny"
    error_message = "The firewall must still deny everyone else."
  }
  assert {
    condition     = azurerm_key_vault.this.network_acls[0].ip_rules == toset(["203.0.113.10", "198.51.100.0/24"])
    error_message = "The firewall must allow exactly the listed ranges."
  }
}

run "private_endpoint_is_created" {
  command = plan

  variables {
    private_endpoint = {
      name                 = "pep-plan-test"
      subnet_id            = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet/subnets/snet"
      private_dns_zone_ids = ["/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg/providers/Microsoft.Network/privateDnsZones/privatelink.vaultcore.azure.net"]
    }
  }

  assert {
    condition     = azurerm_private_endpoint.this[0].private_service_connection[0].subresource_names == tolist(["vault"])
    error_message = "The private endpoint must connect to the vault."
  }
  assert {
    condition     = length(azurerm_private_endpoint.this[0].private_dns_zone_group) == 1
    error_message = "The private endpoint must register in the DNS zone."
  }
  assert {
    condition     = !azurerm_key_vault.this.public_network_access_enabled
    error_message = "A private endpoint must not turn public access on."
  }
}

run "private_endpoint_without_dns" {
  command = plan

  variables {
    private_endpoint = {
      name      = "pep-plan-test"
      subnet_id = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet/subnets/snet"
    }
  }

  assert {
    condition     = length(azurerm_private_endpoint.this[0].private_dns_zone_group) == 0
    error_message = "There must be no DNS zone group without a zone."
  }
}

run "azure_chooses_the_private_address_by_default" {
  command = plan

  variables {
    private_endpoint = {
      name      = "pep-plan-test"
      subnet_id = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet/subnets/snet"
    }
  }

  assert {
    condition     = length(azurerm_private_endpoint.this[0].ip_configuration) == 0
    error_message = "Callers who set no address must see no change."
  }
}

run "the_private_address_can_be_fixed" {
  command = plan

  variables {
    private_endpoint = {
      name               = "pep-plan-test"
      subnet_id          = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet/subnets/snet"
      private_ip_address = "10.0.1.4"
    }
  }

  assert {
    condition = (
      one(azurerm_private_endpoint.this[0].ip_configuration).private_ip_address == "10.0.1.4" &&
      one(azurerm_private_endpoint.this[0].ip_configuration).subresource_name == "vault"
    )
    error_message = "The endpoint must use the address it was given, for the vault."
  }
}

run "roles_and_logging_are_created" {
  command = plan

  variables {
    role_assignments = {
      owner = {
        role           = "Key Vault Secrets Officer"
        principal_id   = "22222222-2222-2222-2222-222222222222"
        principal_type = "User"
      }
      app = {
        role           = "Key Vault Secrets User"
        principal_id   = "33333333-3333-3333-3333-333333333333"
        principal_type = "ServicePrincipal"
      }
    }
    diagnostic_settings = {
      name                       = "logs"
      log_analytics_workspace_id = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg/providers/Microsoft.OperationalInsights/workspaces/law"
    }
  }

  assert {
    condition     = azurerm_role_assignment.this["owner"].role_definition_name == "Key Vault Secrets Officer" && azurerm_role_assignment.this["app"].principal_type == "ServicePrincipal"
    error_message = "Each role assignment must use its own role and principal."
  }
  assert {
    condition     = one(azurerm_monitor_diagnostic_setting.this[0].enabled_log).category_group == "audit"
    error_message = "Audit logs must be sent to the workspace."
  }
}

# ---------- Refused inputs ----------

run "refuses_a_malformed_private_address" {
  command = plan
  variables {
    private_endpoint = {
      name               = "pep-plan-test"
      subnet_id          = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet/subnets/snet"
      private_ip_address = "10.0.1.400"
    }
  }
  expect_failures = [var.private_endpoint]
}

run "refuses_a_name_over_24_characters" {
  command = plan
  variables {
    name = "kv-this-name-is-too-long-1"
  }
  expect_failures = [var.name]
}

run "refuses_a_name_starting_with_a_digit" {
  command = plan
  variables {
    name = "1kv-test"
  }
  expect_failures = [var.name]
}

run "refuses_double_hyphens" {
  command = plan
  variables {
    name = "kv--test"
  }
  expect_failures = [var.name]
}

run "refuses_a_bad_tenant" {
  command = plan
  variables {
    tenant_id = "contoso"
  }
  expect_failures = [var.tenant_id]
}

run "refuses_an_unknown_sku" {
  command = plan
  variables {
    sku_name = "basic"
  }
  expect_failures = [var.sku_name]
}

run "refuses_retention_under_7_days" {
  command = plan
  variables {
    soft_delete_retention_days = 6
  }
  expect_failures = [var.soft_delete_retention_days]
}

run "refuses_retention_over_90_days" {
  command = plan
  variables {
    soft_delete_retention_days = 91
  }
  expect_failures = [var.soft_delete_retention_days]
}

run "refuses_a_malformed_ip" {
  command = plan
  variables {
    allowed_ip_ranges = ["203.0.113.300"]
  }
  expect_failures = [var.allowed_ip_ranges]
}

run "refuses_the_whole_internet" {
  command = plan
  variables {
    allowed_ip_ranges = ["0.0.0.0/0"]
  }
  expect_failures = [var.allowed_ip_ranges]
}

run "refuses_a_private_range" {
  command = plan
  variables {
    allowed_ip_ranges = ["10.16.0.0/16"]
  }
  expect_failures = [var.allowed_ip_ranges]
}

run "refuses_the_administrator_role" {
  command = plan
  variables {
    role_assignments = {
      admin = {
        role           = "Key Vault Administrator"
        principal_id   = "22222222-2222-2222-2222-222222222222"
        principal_type = "User"
      }
    }
  }
  expect_failures = [var.role_assignments]
}

run "refuses_a_principal_that_is_not_an_object_id" {
  command = plan
  variables {
    role_assignments = {
      someone = {
        role           = "Key Vault Secrets User"
        principal_id   = "someone@example.com"
        principal_type = "User"
      }
    }
  }
  expect_failures = [var.role_assignments]
}
