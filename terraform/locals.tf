locals {
  is_ai_architecture = lower(var.architecture_type) == "ai"
  name_suffix        = "${var.prefix}-${var.location}"
  unique_suffix      = random_string.suffix.result

  ticket_tags = {
    approvedAtUtc      = trimspace(var.approved_at_utc)
    approvedBy         = trimspace(var.approved_by)
    budget             = trimspace(var.budget_amount) != "" ? "£${trimspace(var.budget_amount)}" : ""
    scenario           = trimspace(var.ticket_scenario)
    status             = trimspace(var.ticket_status)
    ticketId           = trimspace(var.ticket_id)
    ticketPartitionKey = trimspace(var.partition_key)
  }

  # Empty ticket values are dropped so a manual run doesn't stamp blank tags.
  tags = merge(
    {
      architecture = lower(var.architecture_type)
      managed_by   = "terraform"
      workload     = var.prefix
    },
    { for key, value in local.ticket_tags : key => value if value != "" },
  )
}
