# Optional (enable_streaming): one stream and one Connector Hub connector in this region, for logs
# too busy to pull. The connector reads ONLY the
# abstract-security-stream log group. _Audit is deliberately NOT a source: Audit is pulled by the
# collector, and a log that reaches Abstract both ways is stored twice.

# Streams created without stream_pool_id go in the region's DefaultPool.
# Partitions and retention cannot be changed after creation (changing them replaces the stream).
# https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/streaming_stream
resource "oci_streaming_stream" "abstract" {
  count = var.enable_streaming ? 1 : 0

  compartment_id     = local.stream_compartment_id
  name               = local.names.stream
  partitions         = var.stream_partitions
  retention_in_hours = var.stream_retention_hours
  freeform_tags      = local.tags
  defined_tags       = local.defined_tags
}

# https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/sch_service_connector
# Logging Search, which Connector Hub uses to read a log group, only sees a log some minutes after
# the log is created or moved into the group. Until then the connector create fails with
# "400-InvalidParameter, Invalid query. No log sources found to be read" (observed for 4 to 5
# minutes after a log moved in). This wait runs once, when the stream log group is created; a log added to the group
# later does not change the connector, so it never waits again.
resource "time_sleep" "stream_logs_searchable" {
  count = var.enable_streaming ? 1 : 0

  create_duration = "8m"
  triggers = {
    log_group_id = oci_logging_log_group.stream[0].id
  }
  depends_on = [oci_logging_log.service]
}

resource "oci_sch_service_connector" "abstract" {
  count = var.enable_streaming ? 1 : 0

  compartment_id = local.compartment_id
  display_name   = local.names.connector
  description    = "${local.names.log_group_stream} service logs to the ${local.names.stream} stream (Audit is pulled, not streamed)"
  freeform_tags  = local.tags
  defined_tags   = local.defined_tags

  source {
    kind = "logging"
    log_sources {
      compartment_id = local.compartment_id
      log_group_id   = oci_logging_log_group.stream[0].id
      # log_id left unset: every log in the group, including ones added later.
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
    stream_id = oci_streaming_stream.abstract[0].id
  }

  # The service policy must exist before the connector writes, and Connector Hub refuses a log
  # group with no logs in it ("No log sources found to be read").
  depends_on = [oci_identity_policy.connector_hub, oci_logging_log.service, time_sleep.stream_logs_searchable]

  lifecycle {
    precondition {
      condition     = length(local.stream_logs) > 0
      error_message = "Streaming is on, but there is no busy log to stream. Either no VCN flow log or firewall traffic log was found, or another log group already has them: see the output service_logs_skipped. Turn streaming off, or name a log with log_group = \"stream\" in service_logs (more_service_logs_json in the quick start)."
    }
  }
}

# ---------------------------------------------------------------- more streams (extra_streams)
# One log group, stream, connector and Connector Hub policy per entry, so a source can have its own
# partitions, retention, filter and Abstract configuration.

locals {
  extra_streams = var.enable_streaming ? var.extra_streams : {}
}

resource "oci_logging_log_group" "extra" {
  for_each       = local.extra_streams
  compartment_id = local.compartment_id
  display_name   = "${local.names.log_group_stream}-${each.key}"
  description    = "Service logs delivered to Abstract Security through the ${local.names.stream}-${each.key} stream"
  freeform_tags  = local.tags
  defined_tags   = local.defined_tags

  lifecycle {
    create_before_destroy = true # see logging.tf
  }
}

resource "oci_streaming_stream" "extra" {
  for_each           = local.extra_streams
  compartment_id     = local.stream_compartment_id
  name               = "${local.names.stream}-${each.key}"
  partitions         = each.value.partitions
  retention_in_hours = each.value.retention_hours
  freeform_tags      = local.tags
  defined_tags       = local.defined_tags
}

resource "oci_identity_policy" "connector_hub_extra" {
  for_each = local.extra_streams
  provider = oci.home

  compartment_id = local.stream_compartment_id
  name           = "${local.names.policy_connector}-${each.key}"
  description    = "Abstract Security: Connector Hub may push logs to the ${local.names.stream}-${each.key} stream in ${var.region}"
  statements = [
    "Allow any-user to use stream-push in ${local.stream_scope} where all {request.principal.type='serviceconnector', target.stream.id='${oci_streaming_stream.extra[each.key].id}', request.principal.compartment.id='${local.compartment_id}'}",
  ]
  freeform_tags = local.tags
  defined_tags  = local.defined_tags
}

resource "time_sleep" "extra_logs_searchable" {
  for_each        = local.extra_streams
  create_duration = "8m"
  triggers        = { log_group_id = oci_logging_log_group.extra[each.key].id }
  depends_on      = [oci_logging_log.service]
}

resource "oci_sch_service_connector" "extra" {
  for_each       = local.extra_streams
  compartment_id = local.compartment_id
  display_name   = "${local.names.connector}-${each.key}"
  description    = "${local.names.log_group_stream}-${each.key} service logs to the ${local.names.stream}-${each.key} stream"
  freeform_tags  = local.tags
  defined_tags   = local.defined_tags

  source {
    kind = "logging"
    log_sources {
      compartment_id = local.compartment_id
      log_group_id   = oci_logging_log_group.extra[each.key].id
    }
  }

  dynamic "tasks" {
    for_each = each.value.filter != "" ? [each.value.filter] : []
    content {
      kind      = "logRule"
      condition = tasks.value
    }
  }

  target {
    kind      = "streaming"
    stream_id = oci_streaming_stream.extra[each.key].id
  }

  depends_on = [oci_identity_policy.connector_hub_extra, oci_logging_log.service, time_sleep.extra_logs_searchable]

  lifecycle {
    precondition {
      condition     = length([for k, v in local.all_logs : k if v.log_group == each.key]) > 0
      error_message = "extra_streams[\"${each.key}\"] has no service log. Set log_group = \"${each.key}\" on at least one; Connector Hub will not accept an empty log group."
    }
  }
}

# The policy covers a whole compartment, so that more streams and later regions need no new one.
check "stream_compartment_is_not_the_root" {
  assert {
    condition     = !(var.enable_streaming && var.create_compartment_policies && local.stream_compartment_id == var.tenancy_ocid)
    error_message = "The stream goes in the root compartment, so Abstract Security's user may read every stream of the tenancy, also those that have nothing to do with security logs. Choose a compartment that holds only these streams (stream_compartment_ocid, in the quick start the compartment for the log groups). On a stack that was applied, read the plan first."
  }
}

check "extra_streams_need_streaming" {
  assert {
    condition     = length(var.extra_streams) == 0 || var.enable_streaming
    error_message = "extra_streams is set but enable_streaming is false, so none of those streams will be created."
  }
}
