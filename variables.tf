# ---------- Required ----------

variable "name" {
  description = "Name of the Key Vault. Names are unique across the whole of Azure."
  type        = string

  validation {
    condition = (
      can(regex("^[a-zA-Z][a-zA-Z0-9-]{1,22}[a-zA-Z0-9]$", var.name)) &&
      !strcontains(var.name, "--")
    )
    error_message = "name must be 3-24 characters: letters, digits and single hyphens, starting with a letter and ending with a letter or digit."
  }
}

variable "resource_group_name" {
  description = "Name of the existing resource group to create the vault in."
  type        = string
  nullable    = false
}

variable "location" {
  description = "Azure region, e.g. uksouth."
  type        = string
  nullable    = false
}

variable "tenant_id" {
  description = "Entra tenant that authenticates requests to the vault."
  type        = string

  validation {
    condition     = can(regex("^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$", var.tenant_id))
    error_message = "tenant_id must be a GUID."
  }
}

# ---------- Vault settings ----------

variable "sku_name" {
  description = "standard, or premium for HSM-backed keys."
  type        = string
  default     = "standard"

  validation {
    condition     = contains(["standard", "premium"], var.sku_name)
    error_message = "sku_name must be standard or premium."
  }
}

variable "purge_protection_enabled" {
  description = "Stop a deleted vault from being purged until its retention period ends. Once on, Azure doesn't let you turn it off."
  type        = bool
  default     = true
  nullable    = false
}

variable "soft_delete_retention_days" {
  description = "Days a deleted vault or secret can be recovered for (7-90). Azure doesn't let you change this after the vault is created."
  type        = number
  default     = 90

  validation {
    condition     = var.soft_delete_retention_days >= 7 && var.soft_delete_retention_days <= 90 && floor(var.soft_delete_retention_days) == var.soft_delete_retention_days
    error_message = "soft_delete_retention_days must be a whole number from 7 to 90."
  }
}

variable "tags" {
  description = "Tags for every resource the module creates."
  type        = map(string)
  default     = {}
}

# ---------- Network ----------

variable "allowed_ip_ranges" {
  description = "Public IPv4 addresses or CIDR ranges that can reach the vault. Public access is off completely when this is empty."
  type        = set(string)
  default     = []
  nullable    = false

  validation {
    condition = alltrue([
      for range in var.allowed_ip_ranges :
      can(cidrhost(strcontains(range, "/") ? range : "${range}/32", 0)) && !strcontains(range, ":")
    ])
    error_message = "Each entry in allowed_ip_ranges must be an IPv4 address or CIDR range, e.g. 203.0.113.10 or 203.0.113.0/24."
  }

  validation {
    condition = alltrue([
      for range in var.allowed_ip_ranges :
      !can(regex("^(0\\.|10\\.|127\\.|169\\.254\\.|192\\.168\\.|172\\.(1[6-9]|2[0-9]|3[01])\\.)", range)) && !can(regex("/[0-7]$", range))
    ])
    error_message = "allowed_ip_ranges takes public addresses only, in ranges no wider than /8. Use private_endpoint for private networks."
  }
}

variable "private_endpoint" {
  description = <<-EOT
    Private endpoint for the vault, or null for none.

    - `name` - name of the private endpoint.
    - `subnet_id` - subnet to create it in.
    - `private_dns_zone_ids` - privatelink.vaultcore.azure.net zones to register its address in.
    - `private_ip_address` - fixed address in the subnet, or null to let Azure choose. Changing it recreates the endpoint, not the vault. If any endpoint in a subnet has a fixed address, give them all one, so that Azure can't choose an address you have reserved.
  EOT
  type = object({
    name                 = string
    subnet_id            = string
    private_dns_zone_ids = optional(list(string), [])
    private_ip_address   = optional(string)
  })
  default = null

  validation {
    condition     = try(var.private_endpoint.private_ip_address, null) == null || can(cidrnetmask("${var.private_endpoint.private_ip_address}/32"))
    error_message = "private_endpoint.private_ip_address must be an IPv4 address, e.g. 10.0.1.4."
  }
}

# ---------- Access ----------

variable "role_assignments" {
  description = <<-EOT
    Who can use the vault. The map key is a name you choose and must not change later, because it identifies the assignment.

    - `role` - Key Vault Reader, Key Vault Secrets User, Key Vault Secrets Officer, Key Vault Crypto User, Key Vault Crypto Officer or Key Vault Certificates Officer.
    - `principal_id` - object ID of the user, group or service principal in Entra ID.
    - `principal_type` - User, Group or ServicePrincipal.
  EOT
  type = map(object({
    role           = string
    principal_id   = string
    principal_type = string
  }))
  default  = {}
  nullable = false

  # Key Vault Administrator is left out on purpose: the roles here are enough to use a vault
  validation {
    condition = alltrue([
      for assignment in values(var.role_assignments) : contains([
        "Key Vault Reader",
        "Key Vault Secrets User",
        "Key Vault Secrets Officer",
        "Key Vault Crypto User",
        "Key Vault Crypto Officer",
        "Key Vault Certificates Officer",
      ], assignment.role)
    ])
    error_message = "role must be one of the Key Vault data roles listed in the description of role_assignments."
  }

  validation {
    condition = alltrue([
      for assignment in values(var.role_assignments) :
      can(regex("^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$", assignment.principal_id))
    ])
    error_message = "principal_id must be an Entra object ID (a GUID)."
  }

  validation {
    condition     = alltrue([for assignment in values(var.role_assignments) : contains(["User", "Group", "ServicePrincipal"], assignment.principal_type)])
    error_message = "principal_type must be User, Group or ServicePrincipal."
  }
}

# ---------- Logging ----------

variable "diagnostic_settings" {
  description = <<-EOT
    Where to send the vault's audit logs and metrics, or null for nowhere.

    - `name` - name of the diagnostic setting.
    - `log_analytics_workspace_id` - workspace to send them to.
  EOT
  type = object({
    name                       = string
    log_analytics_workspace_id = string
  })
  default = null
}
