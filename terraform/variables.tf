variable "adev_sp_display_name_prefix" {
  type        = string
  description = "Display-name prefix for the optional ADev service principal."
  default     = "sp-adev"
}

variable "adev_sp_role_definition_name" {
  type        = string
  description = "Azure role given to the optional ADev service principal on the landing zone resource group."
  default     = "Contributor"
}

variable "approved_at_utc" {
  type        = string
  description = "When the ticket was approved, copied onto the resources as a tag."
  default     = ""
}

variable "approved_by" {
  type        = string
  description = "Who approved the ticket, copied onto the resources as a tag."
  default     = ""
}

variable "architecture_type" {
  type        = string
  description = "The landing zone profile to deploy: baseline, or ai to add Azure OpenAI."
  default     = "baseline"
  validation {
    condition     = contains(["baseline", "ai"], lower(var.architecture_type))
    error_message = "architecture_type must be baseline or ai."
  }
}

variable "budget_amount" {
  type        = string
  description = "Monthly budget in GBP, copied onto the resources as a tag."
  default     = ""
}

variable "create_adev_identity" {
  type        = bool
  description = "Whether to create an Entra app and service principal for the application team and store its details in Key Vault."
  default     = false
}

variable "firewall_private_ip" {
  type        = string
  description = "Private IP of the hub firewall that all internet-bound traffic is routed through."
  default     = "10.10.0.4"
  validation {
    condition     = can(cidrhost("${var.firewall_private_ip}/32", 0))
    error_message = "firewall_private_ip must be an IPv4 address, for example 10.10.0.4."
  }
}

variable "key_vault_allowed_ip_ranges" {
  type        = list(string)
  description = "Public IPv4 ranges allowed through the Key Vault firewall. The pipeline sets this to its own runner address."
  default     = []
  validation {
    condition     = alltrue([for range in var.key_vault_allowed_ip_ranges : can(cidrhost(range, 0))])
    error_message = "Every key_vault_allowed_ip_ranges entry must be an IPv4 CIDR range, for example 203.0.113.10/32."
  }
}

variable "location" {
  type        = string
  description = "Azure region for the landing zone."
  default     = "uksouth"
}

variable "openai_location" {
  type        = string
  description = "Azure region for Azure OpenAI in the ai profile. Pick one with the models and quota you need."
  default     = "swedencentral"
}

variable "partition_key" {
  type        = string
  description = "Approval ticket partition key, copied onto the resources as a tag."
  default     = ""
}

variable "prefix" {
  type        = string
  description = "Short workload name used in every resource name."
  default     = "naugdemo"
  validation {
    # 4-12 characters keeps the storage account name within Azure's 24-character limit.
    condition     = can(regex("^[a-z0-9]{4,12}$", var.prefix))
    error_message = "prefix must be 4-12 lowercase letters or digits."
  }
}

variable "private_endpoint_subnet_cidr" {
  type        = string
  description = "Address range for the private endpoint subnet. Must sit inside vnet_cidr."
  default     = "10.20.2.0/24"
  validation {
    condition     = can(cidrhost(var.private_endpoint_subnet_cidr, 0))
    error_message = "private_endpoint_subnet_cidr must be an IPv4 CIDR range, for example 10.20.2.0/24."
  }
}

variable "ticket_id" {
  type        = string
  description = "Approval ticket ID, copied onto the resources as a tag."
  default     = ""
}

variable "ticket_scenario" {
  type        = string
  description = "Approval ticket scenario, copied onto the resources as a tag."
  default     = ""
}

variable "ticket_status" {
  type        = string
  description = "Approval ticket status, copied onto the resources as a tag."
  default     = ""
}

variable "vnet_cidr" {
  type        = string
  description = "Address space for the landing zone virtual network."
  default     = "10.20.0.0/16"
  validation {
    condition     = can(cidrhost(var.vnet_cidr, 0))
    error_message = "vnet_cidr must be an IPv4 CIDR range, for example 10.20.0.0/16."
  }
}

variable "workload_subnet_cidr" {
  type        = string
  description = "Address range for the workload subnet. Must sit inside vnet_cidr."
  default     = "10.20.1.0/24"
  validation {
    condition     = can(cidrhost(var.workload_subnet_cidr, 0))
    error_message = "workload_subnet_cidr must be an IPv4 CIDR range, for example 10.20.1.0/24."
  }
}
