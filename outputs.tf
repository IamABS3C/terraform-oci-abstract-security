# A warning, not a stop: a tenancy can be set to allow users without an address.
check "user_email" {
  assert {
    condition     = var.identity != "create" || var.user_email != ""
    error_message = "No user_email for the new user. Most tenancies refuse a user without one, and the apply then stops after it made the group."
  }
}

output "configurations" {
  description = "Configurations in Abstract: created by this run, or to be created by hand with abstract_setup = manual."
  value       = local.connected ? [] : module.connect.configurations
  precondition {
    condition     = var.log_coverage != "none" || var.more_log_compartments_csv == ""
    error_message = "more_log_compartments_csv needs log_coverage = compartment or compartment_tree."
  }
  precondition {
    condition     = var.identity == "create" || local.connected || startswith(var.existing_user_ocid, "ocid1.user.")
    error_message = "With identity = existing, give the user's OCID in existing_user_ocid (ocid1.user...)."
  }
  precondition {
    condition     = var.identity == "existing" || var.create_policies
    error_message = "create_policies = false needs identity = existing: a new group has no access without its policies."
  }
  precondition {
    condition     = var.api_public_key_pem == "" || var.identity == "create"
    error_message = "api_public_key_pem is used only with identity = create. For an existing user, add the key in the OCI Console."
  }
  precondition {
    condition     = !var.create_alarms || var.alert_emails_csv != ""
    error_message = "Give at least one address in alert_emails_csv, or turn create_alarms off."
  }
}

output "sources" {
  description = "Sources asked for here. A configuration that was already in Abstract keeps its own unless when_configuration_exists = update."
  value       = module.connect.sources
}

output "service_logs_by_kind" {
  description = "How many service logs this stack switched on, by kind."
  value       = { for k in distinct(local.log_kind_of) : k => length([for x in local.log_kind_of : x if x == k]) }
}

output "service_logs_enabled" {
  description = "Every service log this stack switched on."
  value       = module.tenancy.service_logs_enabled
}

output "service_logs_skipped" {
  description = "Logs left out because one already exists: log group and name. Abstract reads those too. One marked (switched off) collects nothing until somebody enables it."
  value       = module.tenancy.service_logs_skipped
}

output "log_groups" {
  description = "Log groups made for pulled logs."
  value       = module.tenancy.pulled_log_groups
}

output "user_ocid" {
  description = "The read-only user."
  value       = var.identity == "create" ? module.tenancy.user_ocid : var.existing_user_ocid
}

output "policies" {
  description = "Policies created, by name."
  value       = module.tenancy.policies
}

output "stream_ocids" {
  description = "Streams, when logs are streamed."
  value       = var.stream_busy_logs ? module.tenancy.stream_ocids : "none"
}

output "alarms" {
  description = "Alarms created."
  value       = module.alarms.alarms
}

output "other_regions" {
  description = "Other subscribed regions. Audit there is collected already; their service logs need one more stack each."
  value       = sort([for r in data.oci_identity_region_subscriptions.this.region_subscriptions : r.region_name if r.region_name != var.region])
}

output "source_status" {
  description = "Every source and kind of service log: collected or not, and how to turn it on."
  value       = local.source_status
}

output "policy_statements" {
  description = "Every policy this stack created, with its statements word for word."
  value       = module.tenancy.policy_statements
}

output "abstract_form" {
  description = "The values of each configuration by field label of the Abstract form, for a script or a second pair of eyes. Holds no key."
  value       = local.connected ? [] : local.abstract_form
}

output "handover" {
  description = "One sheet to copy: the values for the Abstract form, the policies, what was made in OCI, every source with its state, and what is left to do. Holds no key."
  value       = local.handover
}

output "next_steps" {
  description = "What to do after the run."
  value       = join("\n", [for i, s in local.to_do : "${i + 1}. ${s}"])
}
