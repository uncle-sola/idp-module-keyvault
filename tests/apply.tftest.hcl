# Apply tests: create a real vault in the module test resource group, check it, and destroy it.
# They need TF_VAR_test_resource_group_name and TF_VAR_test_run_id, and an Azure sign-in.
# scripts/tf.sh test apply sets them up locally.
#
# Purge protection is off and retention is 7 days, so a deleted test vault disappears after a week.
# It isn't purged straight away, because the test identity has no access outside its resource group.

provider "azurerm" {
  resource_provider_registrations = "none"

  features {
    key_vault {
      purge_soft_delete_on_destroy    = false
      recover_soft_deleted_key_vaults = false
    }
  }
}

run "setup" {
  module {
    source = "./tests/setup"
  }
}

run "private_vault" {
  command = apply

  variables {
    name                       = "kv-test-${run.setup.suffix}"
    resource_group_name        = run.setup.resource_group_name
    location                   = run.setup.location
    tenant_id                  = run.setup.tenant_id
    purge_protection_enabled   = false
    soft_delete_retention_days = 7
    tags                       = run.setup.tags

    private_endpoint = {
      name                 = "pep-test-${run.setup.suffix}"
      subnet_id            = run.setup.subnet_id
      private_dns_zone_ids = [run.setup.private_dns_zone_id]
    }

    role_assignments = {
      tester = {
        role           = "Key Vault Secrets User"
        principal_id   = run.setup.principal_id
        principal_type = run.setup.principal_type
      }
    }

    diagnostic_settings = {
      name                       = "logs"
      log_analytics_workspace_id = run.setup.log_analytics_workspace_id
    }
  }

  assert {
    condition     = output.vault_uri == "https://kv-test-${run.setup.suffix}.vault.azure.net/"
    error_message = "vault_uri must be the vault's address."
  }
  assert {
    condition     = startswith(output.private_ip_address, "192.168.200.")
    error_message = "private_ip_address must come from the test subnet."
  }
  assert {
    condition     = azurerm_role_assignment.this["tester"].scope == output.id
    error_message = "The role must be assigned on the vault itself."
  }
}

# Read the vault back from Azure, rather than trusting what Terraform asked for
run "azure_has_the_private_settings" {
  module {
    source = "./tests/read"
  }

  variables {
    name                = run.private_vault.name
    resource_group_name = run.setup.resource_group_name
  }

  assert {
    condition     = !output.public_network_access_enabled
    error_message = "Public access must be off in Azure."
  }
  assert {
    condition     = output.rbac_authorization_enabled
    error_message = "RBAC authorization must be on in Azure."
  }
  assert {
    condition     = output.default_action == "Deny"
    error_message = "The firewall must deny by default in Azure."
  }
}

# Change the same vault: allow a public range
run "allow_a_public_range" {
  command = apply

  variables {
    name                       = "kv-test-${run.setup.suffix}"
    resource_group_name        = run.setup.resource_group_name
    location                   = run.setup.location
    tenant_id                  = run.setup.tenant_id
    purge_protection_enabled   = false
    soft_delete_retention_days = 7
    tags                       = run.setup.tags
    allowed_ip_ranges          = ["203.0.113.0/24"]
  }

  assert {
    condition     = output.id == run.private_vault.id
    error_message = "Changing the firewall must not replace the vault."
  }
  assert {
    condition     = output.private_ip_address == null
    error_message = "Removing the private endpoint must clear private_ip_address."
  }
}

run "azure_has_the_public_range" {
  module {
    source = "./tests/read"
  }

  variables {
    name                = run.allow_a_public_range.name
    resource_group_name = run.setup.resource_group_name
  }

  assert {
    condition     = output.public_network_access_enabled && output.default_action == "Deny"
    error_message = "Public access must be on, with everyone else denied."
  }
  assert {
    condition     = output.ip_rules == toset(["203.0.113.0/24"])
    error_message = "The firewall must allow only the listed range."
  }
}
