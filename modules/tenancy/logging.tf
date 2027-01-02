# Log groups and the service logs enabled into them.
#   abstract-security         every log Abstract pulls (Logging Search). Always created.
#   abstract-security-stream  only with enable_streaming: logs too busy to pull (flow logs, busy firewalls)
# Every log goes in exactly one group, so nothing is collected twice.

locals {
  # Service logs from the typed variable (CLI) and from the JSON text variable (Resource Manager).
  service_logs = merge(
    var.service_logs,
    { for k, v in jsondecode(var.service_logs_json != "" ? var.service_logs_json : "{}") : k => {
      service        = v.service
      resource       = v.resource
      category       = v.category
      log_group      = try(v.log_group, "pull")
      compartment_id = try(v.compartment_id, null)
      parameters     = try(v.parameters, null)
      retention_days = try(v.retention_days, null)
    } }
  )
  # Bulk: every VCN and bucket in the listed compartments (the pattern of Oracle's
  # terraform-oci-modules-observability logging module: service flowlogs category vcn,
  # service objectstorage category write/read, resource = bucket name).
  # local.bulk_compartments, with or without child compartments, is worked out in bulk.tf.
  bulk_flow = var.bulk_vcn_flow_logs ? {
    for p in flatten([for c in local.bulk_compartments : [
      for vcn in coalesce(data.oci_core_vcns.bulk[c].virtual_networks, []) : {
        key = "flow-${replace(lower(vcn.display_name), "/[^a-z0-9]+/", "-")}-${substr(vcn.id, -6, -1)}"
        val = { service = "flowlogs", resource = vcn.id, category = "vcn", compartment_id = c,
          log_group = var.bulk_flow_logs_to_stream ? "stream" : "pull", retention_days = null,
        parameters = var.bulk_flow_capture_filter_ocid != "" ? { capture_filter = var.bulk_flow_capture_filter_ocid } : null }
      } if vcn.state == "AVAILABLE"
    ]]) : p.key => p.val
  } : {}
  bulk_buckets = flatten([for c in local.bulk_compartments : [
    # oci-logs.* buckets are OCI's own (the flow-log archive bucket oci-logs._flowlogs.<compartment>);
    # logging them would only log OCI writing its own archive.
    for b in coalesce(data.oci_objectstorage_bucket_summaries.bulk[c].bucket_summaries, []) : { name = b.name, compartment_id = c }
    if !startswith(b.name, "oci-logs.")
  ]])
  bulk_bucket = merge(
    var.bulk_bucket_write_logs ? { for b in local.bulk_buckets : "bucket-write-${b.name}" => {
      service = "objectstorage", resource = b.name, category = "write", compartment_id = b.compartment_id,
    log_group = "pull", parameters = null, retention_days = null } } : {},
    var.bulk_bucket_read_logs ? { for b in local.bulk_buckets : "bucket-read-${b.name}" => {
      service = "objectstorage", resource = b.name, category = "read", compartment_id = b.compartment_id,
    log_group = "pull", parameters = null, retention_days = null } } : {},
  )
  bulk_logs = merge(local.bulk_flow, local.bulk_bucket, local.bulk_extra)

  # OCI allows one log per service, resource and category, so a second one stops the apply. Resources that a landing
  # zone or another team already logs are left alone. Groups named abstract-security* in this stack's compartment are its
  # own: counting those would plan to delete the logs it made.
  # https://docs.oracle.com/en-us/iaas/Content/Logging/Task/enabling_logging.htm
  log_group_compartments = toset(var.bulk_skip_logged_resources && local.bulk_on ? distinct(concat([var.tenancy_ocid], local.bulk_selected,
  [for c in local.tenancy_compartments : c.id])) : [])
  other_log_groups = {
    for g in flatten([for d in data.oci_logging_log_groups.all : coalesce(d.log_groups, [])]) : g.id => g.display_name...
    if !(g.compartment_id == local.compartment_id && startswith(g.display_name, local.names.log_group_pull))
  }
  logged_elsewhere = flatten([for id, name in local.other_log_groups : [
    for l in coalesce(data.oci_logging_logs.other[id].logs, []) : [
      for s in try(l.configuration[0].source, []) : { service = s.service, resource = s.resource, category = s.category, on = l.is_enabled, where = "${name[0]}/${l.display_name}${l.is_enabled ? "" : " (switched off)"}" }
    ]
  ]])
  # Oracle's landing zones log flows per subnet. When every subnet of a VCN has its log, a VCN log would store each
  # connection twice. With only some of them logged the VCN log is made, so nothing is missed. A subnet may be in another
  # compartment than its VCN, so every compartment is asked, but only when some subnet has a flow log at all.
  vcn_subnets = { for s in flatten([for d in data.oci_core_subnets.bulk : coalesce(d.subnets, [])]) : s.vcn_id => s.id... if s.state == "AVAILABLE" }
  subnet_logs = anytrue([for l in local.logged_elsewhere : l.service == "flowlogs" && l.category != "vcn" && l.on])
  flow_logged = { for l in local.logged_elsewhere : l.resource => l.where... if l.service == "flowlogs" && l.on }
  skipped_logs = { for k, v in local.bulk_logs : k => distinct(concat(
    [for l in local.logged_elsewhere : l.where if l.service == v.service && l.resource == v.resource && contains([v.category, "all"], l.category)],
    v.service != "flowlogs" || !alltrue([for s in lookup(local.vcn_subnets, v.resource, ["none"]) : contains(keys(local.flow_logged), s)]) ? [] :
    flatten([for s in lookup(local.vcn_subnets, v.resource, []) : local.flow_logged[s]]),
  )) }
  # A log named in the JSON text wins over the same one found in bulk. Only the JSON is compared: a resource in
  # var.service_logs may not exist yet, and keys that depend on it cannot be planned.
  named_logs = [for v in values(jsondecode(var.service_logs_json != "" ? var.service_logs_json : "{}")) : "${v.service}/${v.resource}/${v.category}"]
  all_logs = merge({ for k, v in local.bulk_logs : k => v
  if length(local.skipped_logs[k]) == 0 && !contains(local.named_logs, "${v.service}/${v.resource}/${v.category}") }, local.service_logs)

  named_twice = distinct(flatten([for k, v in local.service_logs : [
    for l in local.logged_elsewhere : "${k} (${l.where})" if l.service == v.service && l.resource == v.resource && l.category == v.category
  ]]))

  # log_group_layout = "by_service". The groups follow the switches, not what was found, so a short listing can never
  # remove a group that still holds logs.
  group_names = {
    flowlogs = "network-flows", objectstorage = "object-storage", keymanagementservice = "vault", loadbalancer = "load-balancer",
    waf      = "waf", ocinetworkfirewall = "network-firewall", apigateway = "api-gateway", functions = "functions",
    dns      = "dns", "oke-k8s-cp-prod" = "kubernetes", oci_c3_vpn = "vpn"
  }
  service_group_name = { for s in local.pulled_services : s => "${local.names.log_group_pull}-${lookup(local.group_names, s, replace(s, "/[^a-zA-Z0-9]+/", "-"))}" }
  bulk_on            = length(local.bulk_selected) > 0
  pulled_services = var.log_group_layout == "single" ? toset([]) : toset(concat(
    local.bulk_on && var.bulk_vcn_flow_logs && !var.bulk_flow_logs_to_stream ? ["flowlogs"] : [],
    local.bulk_on && (var.bulk_bucket_write_logs || var.bulk_bucket_read_logs) ? ["objectstorage"] : [],
    local.bulk_on ? [for on in [
      var.bulk_vault_logs ? "keymanagementservice" : "", var.bulk_load_balancer_logs ? "loadbalancer" : "",
      var.bulk_waf_logs ? "waf" : "", var.bulk_network_firewall_logs ? "ocinetworkfirewall" : "",
      var.bulk_api_gateway_logs ? "apigateway" : "", var.bulk_functions_logs ? "functions" : "",
      var.bulk_dns_resolver_logs ? "dns" : "", var.bulk_oke_api_logs ? "oke-k8s-cp-prod" : "",
      var.bulk_vpn_logs ? "oci_c3_vpn" : "",
    ] : on if on != ""] : [],
    [for v in values(local.service_logs) : v.service if v.log_group == "pull"],
  ))

  stream_logs = { for k, v in local.all_logs : k => v if v.log_group == "stream" }
}

# Every log group in the region, to find logs that already exist. One call per compartment: the listing takes a flag for
# child compartments but answers for the named compartment only (measured 2026-12-27).
# https://registry.terraform.io/providers/oracle/oci/latest/docs/data-sources/logging_log_groups
data "oci_logging_log_groups" "all" {
  for_each       = local.log_group_compartments
  compartment_id = each.value
}

data "oci_logging_logs" "other" {
  for_each     = local.other_log_groups
  log_group_id = each.key
}

# https://registry.terraform.io/providers/oracle/oci/latest/docs/data-sources/core_vcns
data "oci_core_vcns" "bulk" {
  for_each       = toset(local.bulk_compartments)
  compartment_id = each.value
}

# https://registry.terraform.io/providers/oracle/oci/latest/docs/data-sources/core_subnets
data "oci_core_subnets" "bulk" {
  for_each       = var.bulk_vcn_flow_logs && local.subnet_logs ? local.log_group_compartments : toset([])
  compartment_id = each.value
}

# https://registry.terraform.io/providers/oracle/oci/latest/docs/data-sources/objectstorage_namespace
data "oci_objectstorage_namespace" "this" {
  compartment_id = var.tenancy_ocid
}

# https://registry.terraform.io/providers/oracle/oci/latest/docs/data-sources/objectstorage_bucket_summaries
data "oci_objectstorage_bucket_summaries" "bulk" {
  for_each       = toset(local.bulk_compartments)
  compartment_id = each.value
  namespace      = data.oci_objectstorage_namespace.this.namespace
}

# create_before_destroy on the groups that a later run can take away: OCI refuses to delete a log group that holds logs, so the
# logs must move out first. Terraform reads this for a removed group from the state, so it works from the
# first apply that had it.
# No log group may have a precondition or postcondition: see "Fail closed" below.
# https://docs.oracle.com/en-us/iaas/Content/Logging/Task/delete-logging-log-group.htm
# https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/logging_log_group
resource "oci_logging_log_group" "pull" {
  compartment_id = local.compartment_id
  display_name   = local.names.log_group_pull
  description    = "Service logs collected by Abstract Security (pulled)"
  freeform_tags  = local.tags
  defined_tags   = local.defined_tags
}

resource "oci_logging_log_group" "by_service" {
  for_each       = local.pulled_services
  compartment_id = local.compartment_id
  display_name   = local.service_group_name[each.value]
  description    = "Service logs collected by Abstract Security (pulled): ${each.value}"
  freeform_tags  = local.tags
  defined_tags   = local.defined_tags

  lifecycle {
    create_before_destroy = true
  }
}

resource "oci_logging_log_group" "stream" {
  count          = var.enable_streaming ? 1 : 0
  compartment_id = local.compartment_id
  display_name   = local.names.log_group_stream
  description    = "Service logs delivered to Abstract Security through OCI Streaming"
  freeform_tags  = local.tags
  defined_tags   = local.defined_tags

  lifecycle {
    create_before_destroy = true
  }
}

# One service log per entry in service_logs. service/category ids are the Logging API values
# (see terraform.tfvars.example and README for the verified list).
# https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/logging_log
resource "oci_logging_log" "service" {
  for_each = local.all_logs

  display_name = each.key
  log_group_id = (each.value.log_group == "pull" && var.log_group_layout == "by_service" ? oci_logging_log_group.by_service[each.value.service].id :
    each.value.log_group == "pull" ? oci_logging_log_group.pull.id :
    each.value.log_group == "stream" ? oci_logging_log_group.stream[0].id :
  oci_logging_log_group.extra[each.value.log_group].id)
  log_type           = "SERVICE"
  is_enabled         = true
  retention_duration = coalesce(each.value.retention_days, var.log_retention_days)
  freeform_tags      = local.tags
  defined_tags       = local.defined_tags

  configuration {
    # The compartment of the resource being logged; defaults to the log group's compartment.
    compartment_id = coalesce(each.value.compartment_id, local.compartment_id)

    source {
      source_type = "OCISERVICE"
      service     = each.value.service
      resource    = each.value.resource
      category    = each.value.category
      parameters  = each.value.parameters
    }
  }

  lifecycle {
    # OCI answers with the log group's compartment, whatever was sent (measured 2026-12-28). Without this, a log whose
    # resource is in another compartment would be deleted and made again by every later apply.
    ignore_changes = [configuration[0].compartment_id]

    precondition {
      condition     = contains(concat(["pull", "stream"], keys(var.extra_streams)), each.value.log_group)
      error_message = "The log ${each.key}: log_group must be \"pull\", \"stream\" or a key of extra_streams."
    }
    precondition {
      condition     = each.value.log_group == "pull" || var.enable_streaming
      error_message = "The log ${each.key} is meant for a stream (log_group = \"${each.value.log_group}\"), and streaming is off. Turn streaming on (enable_streaming, in the quick start stream_busy_logs), or take log_group out to have the log pulled."
    }
  }
}

# A log asked for by name. Bulk leaves these out by itself. A warning, not a stop: a listing is a moment old.
check "named_logs_exist_elsewhere" {
  assert {
    condition     = length(local.named_twice) == 0
    error_message = "Another log group already holds a log for the same resource and category: ${join(", ", local.named_twice)}. OCI allows one, so the apply will be refused. Take the entry out (Abstract can read the log where it is), or delete the other log first."
  }
}

check "streamed_logs_need_streaming" {
  assert {
    condition     = length(local.stream_logs) == 0 || var.enable_streaming
    error_message = "Some service logs are set to the stream (log_group = \"stream\" or bulk_flow_logs_to_stream) but enable_streaming is false. Set enable_streaming = true or keep them in abstract-security."
  }
}

# Fail closed on a short listing. ListBuckets can intermittently answer 404 NamespaceNotFound for a
# namespace that exists; the provider reads that as "no buckets", and the plan would then destroy the
# bucket's log. A bulk log that already exists but is missing from this run's discovery stops the
# plan instead of being deleted.
#
# The groups' OCIDs go through locals on purpose. Terraform puts off a data source that names a managed resource directly
# until the apply when that resource has any change of its own, a tag for example, and by then the logs are gone. Through a
# local it is read while planning. On the run that makes the group its OCID is not known yet and the reading waits, which is
# right: a new group holds nothing. https://developer.hashicorp.com/terraform/language/data-sources
locals {
  pull_group_id     = oci_logging_log_group.pull.id
  service_group_ids = { for s, g in oci_logging_log_group.by_service : s => g.id }
  stream_group_id   = one(oci_logging_log_group.stream[*].id)
}

# Where the group is now, whatever compartment_ocid says.
# https://registry.terraform.io/providers/oracle/oci/latest/docs/data-sources/logging_log_group
data "oci_logging_log_group" "pull" {
  log_group_id = local.pull_group_id
}

# https://registry.terraform.io/providers/oracle/oci/latest/docs/data-sources/logging_logs
data "oci_logging_logs" "pull" {
  log_group_id = local.pull_group_id
}

data "oci_logging_logs" "by_service" {
  for_each     = local.pulled_services
  log_group_id = local.service_group_ids[each.value]
}

data "oci_logging_logs" "stream" {
  count        = var.enable_streaming ? 1 : 0
  log_group_id = local.stream_group_id
}

# Groups of this stack that this run takes away (streaming off, another layout). They have left the configuration, so they are
# found by the exact names this template gives, in the listing above.
data "oci_logging_logs" "retired" {
  for_each     = local.retired_groups
  log_group_id = each.key
}

# One guard per log group. On the run that first creates abstract-security-stream, the stream
# group's listing is unknown at plan time; a single combined condition would then be unknown too and
# Terraform would defer it to apply, after the destroy was already planned. Split, the pull guard
# still decides at plan time.
locals {
  bulk_name_re = "^(flow|bucket-write|bucket-read|bulk-[a-z]+)-"

  retired_names = setsubtract(
    [for n in concat([for g in values(local.group_names) : "${local.names.log_group_pull}-${g}"], [local.names.log_group_stream]) : n],
    concat(values(local.service_group_name), var.enable_streaming ? [local.names.log_group_stream] : []),
  )
  retired_groups = {
    for g in flatten([for d in data.oci_logging_log_groups.all : coalesce(d.log_groups, [])]) : g.id => g.display_name...
    if g.compartment_id == local.compartment_id && contains(local.retired_names, g.display_name)
  }
  # Kinds that are still switched on. What was switched off, or needs the stream that goes away, may leave with its group.
  bulk_kind_on = {
    flow       = var.bulk_vcn_flow_logs, bucket-write = var.bulk_bucket_write_logs, bucket-read = var.bulk_bucket_read_logs,
    bulk-vault = var.bulk_vault_logs, bulk-lb = var.bulk_load_balancer_logs, bulk-waf = var.bulk_waf_logs,
    bulk-nfw   = var.bulk_network_firewall_logs, bulk-apigw = var.bulk_api_gateway_logs, bulk-fn = var.bulk_functions_logs,
    bulk-dns   = var.bulk_dns_resolver_logs, bulk-oke = var.bulk_oke_api_logs, bulk-vpn = var.bulk_vpn_logs
  }

  pull_bulk_logs_missing = [
    for l in coalesce(data.oci_logging_logs.pull.logs, []) : l.display_name
    if can(regex(local.bulk_name_re, l.display_name)) && !contains(keys(local.all_logs), l.display_name)
  ]
  service_bulk_logs_missing = {
    for s in local.pulled_services : s => [
      for l in coalesce(data.oci_logging_logs.by_service[s].logs, []) : l.display_name
      if can(regex(local.bulk_name_re, l.display_name)) && !contains(keys(local.all_logs), l.display_name)
    ]
  }
  stream_bulk_logs_missing = [
    for l in try(coalesce(data.oci_logging_logs.stream[0].logs, []), []) : l.display_name
    if can(regex(local.bulk_name_re, l.display_name)) && !contains(keys(local.all_logs), l.display_name)
  ]
  retired_bulk_logs_missing = flatten([for d in data.oci_logging_logs.retired : [
    for l in coalesce(d.logs, []) : l.display_name
    if try(local.bulk_kind_on[regex(local.bulk_name_re, l.display_name)[0]], false) && !contains(keys(local.all_logs), l.display_name) && !(startswith(l.display_name, "bulk-nfw-traffic-") && !var.enable_streaming)
  ]])

  # Why a resource that was found gets no log in this run. Anything else in the lists above was not found.
  bulk_left_out = { for k, v in local.bulk_logs : k => (
    length(local.skipped_logs[k]) > 0 ?
    "another log group has it now: ${join(", ", local.skipped_logs[k])}. If that is this stack's own group under a new name, give the group its old name back" :
    "an entry in the JSON of other service logs is for the same log. Give that entry the name ${k}: the log then stays, with the settings of the entry"
  ) if !contains(keys(local.all_logs), k) }
  bulk_not_found = "its resource was not found"
  bulk_guard_message = join(" ", [
    "The plan was stopped, because it would delete these logs and the records OCI keeps in them.",
    "Not found has four usual causes: OCI's listing came back short, so run the plan again; the resource was deleted or renamed; its compartment is left out or no longer covered; its kind of log was switched off.",
    "To let a log go on purpose, delete it in the Console (Logging, Log groups) and run the plan again.",
  ])

  pull_group_compartment = data.oci_logging_log_group.pull.compartment_id
  pull_group_moved       = local.pull_group_compartment != local.compartment_id
  # With the full path when the tree of compartments was read.
  compartment_named = [for c in [local.pull_group_compartment, local.compartment_id] : contains(keys(local.compartment_paths), c) ? "${local.compartment_paths[c]}, ${c}" : c]
}

resource "terraform_data" "bulk_listing_guard" {
  input = length(local.pull_bulk_logs_missing)
  lifecycle {
    precondition {
      condition     = !local.pull_group_moved
      error_message = "The log group ${local.names.log_group_pull} of this stack is in the compartment ${local.compartment_named[0]}, and the stack now asks for ${local.compartment_named[1]}. The plan was stopped, because moving the log groups can delete the service logs and the records OCI keeps in them. Choose the first compartment again (compartment_ocid). Or, if somebody moved the log group in the Console, move it back there."
    }
    precondition {
      condition     = local.pull_group_moved || length(local.pull_bulk_logs_missing) == 0
      error_message = "${local.names.log_group_pull} holds logs that this plan does not: ${join("; ", [for n in local.pull_bulk_logs_missing : "${n} (${lookup(local.bulk_left_out, n, local.bulk_not_found)})"])}. ${local.bulk_guard_message}"
    }
    precondition {
      condition     = length(local.retired_bulk_logs_missing) == 0
      error_message = "A log group that this plan removes holds logs that the plan does not move: ${join("; ", [for n in local.retired_bulk_logs_missing : "${n} (${lookup(local.bulk_left_out, n, local.bulk_not_found)})"])}. ${local.bulk_guard_message}"
    }
  }
}

resource "terraform_data" "bulk_listing_guard_service" {
  for_each = local.pulled_services
  input    = length(local.service_bulk_logs_missing[each.value])
  lifecycle {
    precondition {
      condition     = local.pull_group_moved || length(local.service_bulk_logs_missing[each.value]) == 0
      error_message = "${local.service_group_name[each.value]} holds logs that this plan does not: ${join("; ", [for n in local.service_bulk_logs_missing[each.value] : "${n} (${lookup(local.bulk_left_out, n, local.bulk_not_found)})"])}. ${local.bulk_guard_message}"
    }
  }
}

resource "terraform_data" "bulk_listing_guard_stream" {
  count = var.enable_streaming ? 1 : 0
  input = length(local.stream_bulk_logs_missing)
  lifecycle {
    precondition {
      condition     = local.pull_group_moved || length(local.stream_bulk_logs_missing) == 0
      error_message = "${local.names.log_group_stream} holds logs that this plan does not: ${join("; ", [for n in local.stream_bulk_logs_missing : "${n} (${lookup(local.bulk_left_out, n, local.bulk_not_found)})"])}. ${local.bulk_guard_message}"
    }
  }
}
