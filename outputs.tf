output "configurations" {
  description = "Configurations in Abstract."
  value       = module.connect.configurations
  precondition {
    condition     = var.log_coverage != "none" || var.more_log_compartments_csv == ""
    error_message = "more_log_compartments_csv needs log_coverage = compartment or compartment_tree."
  }
  precondition {
    condition     = var.identity == "create" || startswith(var.existing_user_ocid, "ocid1.user.")
    error_message = "With identity = existing, give the user's OCID in existing_user_ocid (ocid1.user...)."
  }
  precondition {
    condition     = !var.create_alarms || var.alert_emails_csv != ""
    error_message = "Give at least one address in alert_emails_csv, or turn create_alarms off."
  }
}

output "sources" {
  description = "Sources the configurations collect."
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

output "next_steps" {
  description = "What to do after the run."
  value = join("\n", [for i, s in compact([
    "In Abstract, open Pipelines and join each new source to your destinations.",
    "Allow 15 to 30 minutes, then search: events | where vendor == \"Oracle\"",
    var.create_alarms ? "Click the confirmation link mailed to each alarm address." : "",
    var.cloud_guard == "auto" && !local.cloud_guard_found ? "Cloud Guard is not enabled, so it is not collected. Enable it in OCI, then tick it in the Abstract configuration." : "",
    length(module.tenancy.service_logs_enabled) + length(module.tenancy.service_logs_skipped) == 0 ? "No service log was switched on. Edit the stack, choose log_coverage, and apply again to add them." : "Apply the stack again after you add networks, buckets or other resources: new ones are not logged by themselves.",
    anytrue([for v in values(module.tenancy.service_logs_skipped) : strcontains(v, "(switched off)")]) ? "Some resources have a log that somebody switched off. Enable it in OCI Logging: see the output service_logs_skipped." : "",
    length(data.oci_identity_region_subscriptions.this.region_subscriptions) > 1 ? "Service logs in your other regions need the tenancy stack once per region (create_iam = false). See the output other_regions." : "",
    "Delete the Abstract API key you made for this run, and the Vault secret that held it.",
  ]) : "${i + 1}. ${s}"])
}
