# Spoke of the organization pattern: this tenancy's busy service logs go to a stream in the hub
# tenancy. Run oci-source-shared-stream-hub first. Audit is NOT sent: pull it with this tenancy's
# own Abstract configuration.

data "oci_identity_region_subscriptions" "this" {
  tenancy_id = var.tenancy_ocid
}

locals {
  home_region    = one([for r in data.oci_identity_region_subscriptions.this.region_subscriptions : r.region_name if r.is_home_region])
  compartment_id = var.compartment_ocid != "" ? var.compartment_ocid : var.tenancy_ocid
  tags           = merge({ "abstract-security" = "shared-stream" }, var.freeform_tags)
  # null, never {}: with nothing asked for, a plan leaves the defined tags that OCI or somebody else put there alone.
  defined_tags_all = merge(
    { for p in compact([for x in split(",", var.defined_tags_text) : trimspace(x)]) : trimspace(split("=", p)[0]) => trimspace(join("=", slice(split("=", p), 1, length(split("=", p))))) },
    var.defined_tags,
  )
  defined_tags = length(local.defined_tags_all) == 0 ? null : local.defined_tags_all
  # OCI adds these two by itself in most tenancies. Without this, every plan of a stack with defined tags would offer to take them away.
  oracle_tags = length(local.defined_tags_all) == 0 ? null : ["Oracle-Tags.CreatedBy", "Oracle-Tags.CreatedOn"]
  # An OCID names its region by key (iad) or by name (eu-frankfurt-1).
  stream_region = lower(try(split(".", var.hub_stream_ocid)[3], ""))
  region_names  = [lower(var.region), lower(try(coalesce(one([for r in data.oci_identity_region_subscriptions.this.region_subscriptions : r.region_key if r.region_name == var.region])), ""))]
  service_logs = merge(var.service_logs, {
    for k, v in jsondecode(var.service_logs_json != "" ? var.service_logs_json : "{}") : k => {
      service        = v.service, resource = v.resource, category = v.category
      compartment_id = try(v.compartment_id, null), parameters = try(v.parameters, null)
    }
  })
}

resource "oci_logging_log_group" "shared" {
  compartment_id = local.compartment_id
  display_name   = var.log_group_name
  description    = "Busy service logs sent to the shared Abstract Security stream in the hub tenancy"
  freeform_tags  = local.tags
  defined_tags   = local.defined_tags

  lifecycle {
    precondition {
      condition     = local.stream_region == "" || contains(local.region_names, local.stream_region)
      error_message = "The hub stream is in ${local.stream_region} and this stack in ${var.region}. Run the spoke in the stream's region: a connector cannot write to a stream in another one."
    }
    precondition {
      condition     = var.hub_tenancy_ocid != var.tenancy_ocid
      error_message = "hub_tenancy_ocid is this tenancy. Run this stack in the tenancies that send logs, not in the hub. To stream the hub's own logs, use the streaming option of the quick start there."
    }
  }
}

resource "oci_logging_log" "service" {
  for_each           = local.service_logs
  display_name       = each.key
  log_group_id       = oci_logging_log_group.shared.id
  log_type           = "SERVICE"
  is_enabled         = true
  retention_duration = var.log_retention_days
  freeform_tags      = local.tags
  defined_tags       = local.defined_tags

  configuration {
    compartment_id = coalesce(each.value.compartment_id, local.compartment_id)
    source {
      source_type = "OCISERVICE"
      service     = each.value.service
      resource    = each.value.resource
      category    = each.value.category
      parameters  = each.value.parameters
    }
  }

  # OCI answers with the log group's compartment, whatever was sent (measured 2026-12-28). Without this, a log whose
  # resource is in another compartment would be deleted and made again by every later apply.
  lifecycle {
    ignore_changes = [configuration[0].compartment_id]
  }
}

# The other half of the pair in the hub. Root compartment only.
resource "oci_identity_policy" "endorse" {
  provider       = oci.home
  compartment_id = var.tenancy_ocid
  name           = "AbstractSecuritySharedStreamEndorse-${var.region}"
  description    = "Abstract Security: this tenancy's connector may write to the shared stream in the hub tenancy"
  statements = [
    "Define tenancy AbstractHub as ${var.hub_tenancy_ocid}",
    "Endorse any-user to use stream-push in tenancy AbstractHub where all {request.principal.type='serviceconnector', request.principal.compartment.id='${local.compartment_id}'}",
  ]
  freeform_tags = local.tags
  defined_tags  = local.defined_tags
}

# A new log is not searchable for some minutes, and Connector Hub refuses the group until it is
# (measured: 4 to 5 minutes).
resource "time_sleep" "logs_searchable" {
  create_duration = "8m"
  triggers        = { log_group_id = oci_logging_log_group.shared.id }
  depends_on      = [oci_logging_log.service]
}

# The Console cannot pick a stream in another tenancy; the API that Terraform uses can.
resource "oci_sch_service_connector" "shared" {
  compartment_id = local.compartment_id
  display_name   = "abstract-security-shared"
  description    = "${var.log_group_name} service logs to the shared stream in the hub tenancy"
  freeform_tags  = local.tags
  defined_tags   = local.defined_tags

  source {
    kind = "logging"
    log_sources {
      compartment_id = local.compartment_id
      log_group_id   = oci_logging_log_group.shared.id
    }
  }

  dynamic "tasks" {
    for_each = var.connector_filter != "" ? [var.connector_filter] : []
    content {
      kind      = "logRule"
      condition = tasks.value
    }
  }

  target {
    kind      = "streaming"
    stream_id = var.hub_stream_ocid
  }

  depends_on = [oci_identity_policy.endorse, time_sleep.logs_searchable]

  lifecycle {
    precondition {
      condition     = length(local.service_logs) > 0
      error_message = "Name at least one service log. Connector Hub will not accept an empty log group."
    }
  }
}
