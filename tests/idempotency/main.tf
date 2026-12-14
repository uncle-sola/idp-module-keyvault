# The module with every feature on. CI applies this, then plans again and fails if the second plan
# has changes: that would mean Azure stores something differently from how the module sets it.

terraform {
  required_version = ">= 1.9.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 4.81.0, < 6.0.0"
    }
  }
}

provider "azurerm" {
  resource_provider_registrations = "none"

  features {
    key_vault {
      purge_soft_delete_on_destroy    = false
      recover_soft_deleted_key_vaults = false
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

module "setup" {
  source = "../setup"

  test_resource_group_name = var.test_resource_group_name
  test_run_id              = var.test_run_id
  test_principal_type      = var.test_principal_type
}

module "keyvault" {
  source = "../../"

  name                       = "kv-idem-${module.setup.suffix}"
  resource_group_name        = module.setup.resource_group_name
  location                   = module.setup.location
  tenant_id                  = module.setup.tenant_id
  purge_protection_enabled   = false
  soft_delete_retention_days = 7
  allowed_ip_ranges          = ["203.0.113.10", "198.51.100.0/24"]
  tags                       = module.setup.tags

  private_endpoint = {
    name                 = "pep-idem-${module.setup.suffix}"
    subnet_id            = module.setup.subnet_id
    private_dns_zone_ids = [module.setup.private_dns_zone_id]
  }

  role_assignments = {
    tester = {
      role           = "Key Vault Secrets User"
      principal_id   = module.setup.principal_id
      principal_type = module.setup.principal_type
    }
  }

  diagnostic_settings = {
    name                       = "logs"
    log_analytics_workspace_id = module.setup.log_analytics_workspace_id
  }
}
