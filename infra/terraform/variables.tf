variable "prefix" {
  description = "Prefix for resource naming."
  type        = string
  default     = "naugdemo"
}

variable "location" {
  description = "Azure region for deployment."
  type        = string
  default     = "uksouth"
}

variable "architecture_type" {
  description = "Application landing zone architecture to deploy (baseline or ai)."
  type        = string

  validation {
    condition     = contains(["baseline", "ai"], lower(var.architecture_type))
    error_message = "architecture_type must be either 'baseline' or 'ai'."
  }

  default = "baseline"
}

variable "vnet_cidr" {
  description = "Address space for the application landing zone virtual network."
  type        = string
  default     = "10.20.0.0/16"
}

variable "workload_subnet_cidr" {
  description = "Address prefix for the workload subnet."
  type        = string
  default     = "10.20.1.0/24"
}

variable "private_endpoint_subnet_cidr" {
  description = "Address prefix for the private endpoint subnet."
  type        = string
  default     = "10.20.2.0/24"
}

variable "firewall_private_ip" {
  description = "Firewall private IP used as the next hop for the default route."
  type        = string
  default     = "10.10.0.4"
}

variable "openai_location" {
  description = "Azure region for Azure OpenAI in the AI application landing zone variant."
  type        = string
  default     = "swedencentral"
}

variable "adev_sp_display_name_prefix" {
  description = "Display-name prefix for the ADev service principal created during vending."
  type        = string
  default     = "sp-adev"
}

variable "adev_sp_role_definition_name" {
  description = "Azure RBAC role granted to the ADev service principal on the vended resource group."
  type        = string
  default     = "Contributor"
}

variable "create_adev_identity" {
  description = "Whether to create the ADev Entra app, service principal, role assignment, and related Key Vault secrets."
  type        = bool
  default     = false
}

variable "partition_key" {
  description = "Approval ticket partition key used for tagging."
  type        = string
  default     = ""
}

variable "ticket_id" {
  description = "Approval ticket ID used for tagging."
  type        = string
  default     = ""
}

variable "ticket_status" {
  description = "Approval ticket status used for tagging."
  type        = string
  default     = ""
}

variable "ticket_scenario" {
  description = "Approval ticket scenario used for tagging."
  type        = string
  default     = ""
}

variable "approved_by" {
  description = "Approval ticket approver used for tagging."
  type        = string
  default     = ""
}

variable "approved_at_utc" {
  description = "Approval timestamp used for tagging."
  type        = string
  default     = ""
}

variable "budget_amount" {
  description = "Monthly budget amount in GBP used for tags and subscription budget automation."
  type        = string
  default     = ""
}

variable "key_vault_allowed_ip_ranges" {
  description = "IPv4 CIDR ranges allowed to access Key Vault data plane during provisioning."
  type        = list(string)
  default     = []
}

variable "deploy_decision_engine_resources" {
  description = "Whether Terraform should deploy the decision-engine Function App and its approval data resources. Keep false when CLI owns decision-engine provisioning."
  type        = bool
  default     = false
}
