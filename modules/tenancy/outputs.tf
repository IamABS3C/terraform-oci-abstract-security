# Values to paste into the Abstract Security form for "Oracle Cloud Infrastructure Security Logs".
# Output names follow the form's field keys; descriptions carry the form's field labels
# (integrations/oci-security-logs/manifest.json).

locals {
  pulled_group_names = concat([oci_logging_log_group.pull.display_name], sort([for g in oci_logging_log_group.by_service : g.display_name]))
  # Groups that hold logs this stack left out: named with ours when streaming, or Abstract would stop reading them.
  # Abstract takes group names, not OCIDs. A group elsewhere that is also called abstract-security-stream can therefore not
  # be named without pulling this stack's streamed logs too, so it is left out and the check below says what that leaves unread.
  skipped_where    = distinct(flatten(values(local.skipped_logs)))
  skipped_groups   = [for g in distinct([for w in local.skipped_where : split("/", w)[0]]) : g if !startswith(g, local.names.log_group_stream)]
  skipped_streamed = var.enable_streaming ? sort([for w in local.skipped_where : w if startswith(w, local.names.log_group_stream)]) : []
  stream_ocids     = join(",", concat(oci_streaming_stream.abstract[*].id, [for k in sort(keys(oci_streaming_stream.extra)) : oci_streaming_stream.extra[k].id]))
}

output "abstract_form" {
  description = "Values for the Abstract Security OCI form, by form field label."
  value = {
    "Tenancy OCID"       = var.tenancy_ocid
    "User OCID"          = try(oci_identity_user.abstract[0].id, "(existing user: copy its OCID from the Console)")
    "Key fingerprint"    = try(oci_identity_api_key.abstract[0].fingerprint, "(shown next to the API key after you add it in the Console)")
    "Home region"        = local.home_region
    "Service log groups" = var.enable_streaming ? "${join(", ", local.pulled_group_names)}, plus any other log group to keep pulling (never ${local.names.log_group_stream})" : "(leave blank: every log group is read)"
    "Stream OCIDs"       = var.enable_streaming ? local.stream_ocids : "(none: streaming not enabled)"
  }
}

output "tenancy_ocid" {
  description = "Abstract form: Tenancy OCID."
  value       = var.tenancy_ocid
}

output "user_ocid" {
  description = "Abstract form: User OCID."
  value       = try(oci_identity_user.abstract[0].id, null)
}

output "fingerprint" {
  description = "Abstract form: Key fingerprint (only when api_public_key_pem was given)."
  value       = try(oci_identity_api_key.abstract[0].fingerprint, null)
}

output "home_region" {
  description = "Abstract form: Home region."
  value       = local.home_region
}

output "service_log_groups" {
  description = "Abstract form: Service log groups. Only needed with streaming, so the streamed group is not pulled too; otherwise leave the field blank. Once filled in, only the listed groups are read, so add every other group you still want pulled."
  value       = var.enable_streaming ? join(",", distinct(concat(local.pulled_group_names, local.skipped_groups))) : ""
}

# A warning, not a stop: when another stack streams that group, nothing is missing.
check "logs_in_another_stream_group" {
  assert {
    condition     = length(local.skipped_streamed) == 0
    error_message = "Another log group with the name ${local.names.log_group_stream} already holds: ${join(", ", local.skipped_streamed)}. Abstract does not pull a log group with that name, because the streamed logs of this stack would arrive twice. If those logs already reach Abstract through a stream of their own, there is nothing to do. If not, move them in OCI Logging to a log group with another name, and apply again."
  }
}

output "pulled_log_groups" {
  description = "Every log group this stack made for pulled logs."
  value       = local.pulled_group_names
}

output "stream_ocids" {
  description = "Abstract form: Stream OCIDs, for the Streams configuration. Join the outputs of every region with commas."
  value       = var.enable_streaming ? local.stream_ocids : null
}

output "stream_ocids_by_name" {
  description = "Every stream by name, for one Abstract configuration per stream instead of one for all."
  value = merge(
    var.enable_streaming ? { (local.names.stream) = oci_streaming_stream.abstract[0].id } : {},
    { for k, s in oci_streaming_stream.extra : s.name => s.id },
  )
}

output "group_name" {
  description = "The group the policies grant to, as written in the policy statements."
  value       = local.group_ref
}

output "region" {
  description = "Region this run created log groups, stream and connector in."
  value       = var.region
}

output "log_group_ids" {
  description = "OCIDs of the pulled and streamed log groups."
  value = {
    (local.names.log_group_pull)   = oci_logging_log_group.pull.id
    (local.names.log_group_stream) = try(oci_logging_log_group.stream[0].id, null)
  }
}

output "service_logs_enabled" {
  description = "Every service log this stack enabled, by name (bulk and listed)."
  value       = sort(keys(local.all_logs))
}

output "compartments_covered" {
  description = "Every compartment the bulk switches looked in, by full path."
  value       = sort([for c in local.bulk_compartments : lookup(local.compartment_paths, c, c)])
}

output "compartments_left_out" {
  description = "Compartments left out by bulk_skip_compartments_csv, with everything below them, by full path."
  value       = sort([for c in distinct(local.skipped) : lookup(local.compartment_paths, c, c)])
}

output "compartments_not_found" {
  description = "Compartments that were given and are not active compartments of this tenancy."
  value       = length(local.tenancy_compartments) == 0 ? [] : [for c in distinct(concat(local.bulk_selected, local.skip_l0)) : c if !contains(keys(local.compartment_paths), c)]
}

output "log_groups_seen" {
  description = "Names of the log groups found in this region, to check names given by hand."
  value       = sort(distinct([for g in flatten([for d in data.oci_logging_log_groups.all : coalesce(d.log_groups, [])]) : g.display_name]))
}

output "service_logs_skipped" {
  description = "Logs left out because one already exists: log group and name. One marked (switched off) collects nothing until somebody enables it."
  value       = { for k, v in local.skipped_logs : k => join(", ", v) if length(v) > 0 }
}

output "connector_id" {
  description = "Connector Hub connector OCID."
  value       = try(oci_sch_service_connector.abstract[0].id, null)
}

output "policies" {
  description = "Policies created, by name."
  value = compact(concat([for p in oci_identity_policy.by_source : p.name], [for p in oci_identity_policy.connector_hub_extra : p.name], [
    try(oci_identity_policy.required[0].name, ""),
    try(oci_identity_policy.streaming[0].name, ""),
    try(oci_identity_policy.connector_hub[0].name, ""),
    try(oci_identity_policy.vss_service[0].name, ""),
  ]))
}

output "policy_statements" {
  description = "Every policy this stack created, with its statements word for word, for a review or to recreate by hand."
  value = { for p in concat(
    oci_identity_policy.required[*], values(oci_identity_policy.by_source)[*], oci_identity_policy.streaming[*],
    oci_identity_policy.connector_hub[*], values(oci_identity_policy.connector_hub_extra)[*], oci_identity_policy.vss_service[*],
  ) : p.name => p.statements }
}

output "next_steps" {
  description = "What is left to do by hand."
  value       = <<-EOT
    1. ${var.api_public_key_pem == "" ? "Add an API key to the user in the Console (user, API keys, Add API key, Generate API key pair) and download the private key." : "Enter the private key you generated (never uploaded here) in the Abstract form."}
    2. In Abstract: one configuration with the values in abstract_form (Stream OCIDs left empty).
    3. ${var.enable_streaming ? "A second configuration for the stream: untick every source and paste stream_ocids." : "Streaming not enabled: no second configuration needed."}
    4. Resources created after this run are not logged until the stack is applied again.
  EOT
}
