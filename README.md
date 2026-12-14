# idp-module-keyvault

A reusable Terraform module that creates an Azure Key Vault with secure defaults. It is part of the
IDP self-service platform, and works on its own too.

It creates the vault and, if you ask for them, a private endpoint, role assignments and audit
logging. It never reads or writes secrets, so none end up in Terraform state.

## Defaults

| Setting | Default | Can you change it? |
|---|---|---|
| Access model | Azure RBAC, no access policies | No |
| Public network access | Off | Yes: list the public addresses to allow in `allowed_ip_ranges` |
| Firewall | Denies everyone not listed | No |
| Purge protection | On | Yes, but once it's on, Azure doesn't let you turn it off |
| Soft delete | 90 days | Yes, 7-90 days, only when the vault is created |

The firewall lets trusted Microsoft services through (`bypass = "AzureServices"`). They still need a
role on the vault.

## Usage

```hcl
data "azurerm_client_config" "current" {}

module "keyvault" {
  source = "git::https://github.com/uncle-sola/idp-module-keyvault.git?ref=v1.1.0"

  name                = "dev-idp-uks-kv-payments"
  resource_group_name = "dev-idp-uks-rg-payments"
  location            = "uksouth"
  tenant_id           = data.azurerm_client_config.current.tenant_id

  private_endpoint = {
    name                 = "dev-idp-uks-pep-payments"
    subnet_id            = var.subnet_id
    private_dns_zone_ids = [var.keyvault_dns_zone_id]
  }

  role_assignments = {
    payments_team = {
      role           = "Key Vault Secrets Officer"
      principal_id   = var.payments_group_object_id
      principal_type = "Group"
    }
  }
}
```

Pin `ref` to a release. See [examples/default](examples/default) for the smallest configuration and
[examples/complete](examples/complete) for every feature.

### Good to know

- **Permissions:** whoever runs Terraform needs to create Key Vaults in the resource group, and to
  assign roles if you use `role_assignments`.
- **Connecting privately:** use the vault's normal address (`vault_uri`). It resolves to the private
  endpoint wherever the `privatelink.vaultcore.azure.net` zone is linked.
- **Names are global:** a plan can't tell that someone else is using a name. The apply fails if so.
- **Deleted names stay taken** until the vault is purged or its soft delete period ends.

## Running it locally

`scripts/tf.sh` runs the examples and tests with your own `az login`:

```bash
./scripts/tf.sh validate                  # formatting, the module and both examples
./scripts/tf.sh test                      # plan tests, no Azure needed
EXAMPLE=complete ./scripts/tf.sh plan     # plan an example
EXAMPLE=complete ./scripts/tf.sh apply    # shows the saved plan and asks first
EXAMPLE=complete ./scripts/tf.sh destroy-non-protected   # keep the vault, destroy the rest
EXAMPLE=complete ./scripts/tf.sh destroy                 # destroy everything, vault included
```

See [CONTRIBUTING.md](CONTRIBUTING.md) for how to change the module and how releases work.

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
|------|---------|
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.9.0 |
| <a name="requirement_azurerm"></a> [azurerm](#requirement\_azurerm) | >= 4.81.0, < 6.0.0 |

## Providers

| Name | Version |
|------|---------|
| <a name="provider_azurerm"></a> [azurerm](#provider\_azurerm) | >= 4.81.0, < 6.0.0 |

## Modules

No modules.

## Resources

| Name | Type |
|------|------|
| [azurerm_key_vault.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/key_vault) | resource |
| [azurerm_monitor_diagnostic_setting.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_diagnostic_setting) | resource |
| [azurerm_private_endpoint.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/private_endpoint) | resource |
| [azurerm_role_assignment.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/role_assignment) | resource |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_location"></a> [location](#input\_location) | Azure region, e.g. uksouth. | `string` | n/a | yes |
| <a name="input_name"></a> [name](#input\_name) | Name of the Key Vault. Names are unique across the whole of Azure. | `string` | n/a | yes |
| <a name="input_resource_group_name"></a> [resource\_group\_name](#input\_resource\_group\_name) | Name of the existing resource group to create the vault in. | `string` | n/a | yes |
| <a name="input_tenant_id"></a> [tenant\_id](#input\_tenant\_id) | Entra tenant that authenticates requests to the vault. | `string` | n/a | yes |
| <a name="input_allowed_ip_ranges"></a> [allowed\_ip\_ranges](#input\_allowed\_ip\_ranges) | Public IPv4 addresses or CIDR ranges that can reach the vault. Public access is off completely when this is empty. | `set(string)` | `[]` | no |
| <a name="input_diagnostic_settings"></a> [diagnostic\_settings](#input\_diagnostic\_settings) | Where to send the vault's audit logs and metrics, or null for nowhere.<br/><br/>- `name` - name of the diagnostic setting.<br/>- `log_analytics_workspace_id` - workspace to send them to. | <pre>object({<br/>    name                       = string<br/>    log_analytics_workspace_id = string<br/>  })</pre> | `null` | no |
| <a name="input_private_endpoint"></a> [private\_endpoint](#input\_private\_endpoint) | Private endpoint for the vault, or null for none.<br/><br/>- `name` - name of the private endpoint.<br/>- `subnet_id` - subnet to create it in.<br/>- `private_dns_zone_ids` - privatelink.vaultcore.azure.net zones to register its address in.<br/>- `private_ip_address` - fixed address in the subnet, or null to let Azure choose. Changing it recreates the endpoint, not the vault. If any endpoint in a subnet has a fixed address, give them all one, so that Azure can't choose an address you have reserved. | <pre>object({<br/>    name                 = string<br/>    subnet_id            = string<br/>    private_dns_zone_ids = optional(list(string), [])<br/>    private_ip_address   = optional(string)<br/>  })</pre> | `null` | no |
| <a name="input_purge_protection_enabled"></a> [purge\_protection\_enabled](#input\_purge\_protection\_enabled) | Stop a deleted vault from being purged until its retention period ends. Once on, Azure doesn't let you turn it off. | `bool` | `true` | no |
| <a name="input_role_assignments"></a> [role\_assignments](#input\_role\_assignments) | Who can use the vault. The map key is a name you choose and must not change later, because it identifies the assignment.<br/><br/>- `role` - Key Vault Reader, Key Vault Secrets User, Key Vault Secrets Officer, Key Vault Crypto User, Key Vault Crypto Officer or Key Vault Certificates Officer.<br/>- `principal_id` - object ID of the user, group or service principal in Entra ID.<br/>- `principal_type` - User, Group or ServicePrincipal. | <pre>map(object({<br/>    role           = string<br/>    principal_id   = string<br/>    principal_type = string<br/>  }))</pre> | `{}` | no |
| <a name="input_sku_name"></a> [sku\_name](#input\_sku\_name) | standard, or premium for HSM-backed keys. | `string` | `"standard"` | no |
| <a name="input_soft_delete_retention_days"></a> [soft\_delete\_retention\_days](#input\_soft\_delete\_retention\_days) | Days a deleted vault or secret can be recovered for (7-90). Azure doesn't let you change this after the vault is created. | `number` | `90` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | Tags for every resource the module creates. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| <a name="output_id"></a> [id](#output\_id) | Resource ID of the Key Vault. |
| <a name="output_name"></a> [name](#output\_name) | Name of the Key Vault. |
| <a name="output_private_ip_address"></a> [private\_ip\_address](#output\_private\_ip\_address) | Private endpoint's IP address, or null if there is no private endpoint. |
| <a name="output_vault_uri"></a> [vault\_uri](#output\_vault\_uri) | Address applications use to reach the vault, e.g. https://example.vault.azure.net/. |
<!-- END_TF_DOCS -->
