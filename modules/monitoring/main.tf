# Tells you when collection stops, in the customer's own tenancy, without Abstract involved.
# Every alarm query below was run against live OCI metrics (Monitoring SummarizeMetricsData) before
# it was put here; docs/MONITORING-AND-OPERATIONS.md lists which ones returned data.

data "oci_identity_region_subscriptions" "this" {
  tenancy_id = var.tenancy_ocid
}

locals {
  home_region    = one([for r in data.oci_identity_region_subscriptions.this.region_subscriptions : r.region_name if r.is_home_region])
  compartment_id = var.compartment_ocid != "" ? var.compartment_ocid : var.tenancy_ocid
  emails         = distinct(compact(concat(var.alert_emails, [for e in split(",", var.alert_emails_csv) : trimspace(e)])))
  tags           = merge({ "abstract-security" = "monitoring" }, var.freeform_tags)

  collection_alarms = {
    audit-not-read = {
      on        = var.alarm_audit_not_read
      namespace = "oci_logging"
      query     = "SearchSuccess[1h]{namespace = \"audit\"}.grouping().absent(24h)"
      severity  = "CRITICAL"
      pending   = "PT5M" # the one-hour interval above already holds the wait
      body      = "Nobody has searched the Audit log in this region for more than an hour. Abstract Security reads Audit through Logging Search, so its collection has probably stopped. Check the configuration's status in Abstract, then the user's API key and AbstractSecurityPolicy."
    }
    service-logs-silent = {
      on        = var.alarm_service_logs_silent
      namespace = "oci_logging"
      query     = "BytesIngested[${var.service_logs_silent_hours}h]{logGroupName ${strcontains(var.log_group_name, "*") ? "=~" : "="} \"${var.log_group_name}\"}.grouping().absent(24h)"
      severity  = "WARNING"
      pending   = "PT5M" # the interval above already holds the wait; OCI caps pending at one hour
      body      = "No service log has written to ${var.log_group_name} for ${var.service_logs_silent_hours} hours. The logs may have been disabled, moved or deleted."
    }
  }

  streaming_alarms = {
    connector-target-errors = {
      on        = true
      namespace = "oci_service_connector_hub"
      query     = "ErrorsAtTarget[5m]{connectorName =~ \"${var.connector_name_pattern}\"}.groupBy(connectorName).sum() > 0"
      severity  = "CRITICAL"
      pending   = "PT10M"
      body      = "The connector cannot write to the stream. A 404 NotAuthorizedOrNotFound usually means the AbstractSecurityConnectorHub policy or the stream was changed."
    }
    connector-source-errors = {
      on        = true
      namespace = "oci_service_connector_hub"
      query     = "ErrorsAtSource[5m]{connectorName =~ \"${var.connector_name_pattern}\"}.groupBy(connectorName).sum() > 0"
      severity  = "CRITICAL"
      pending   = "PT10M"
      body      = "The connector cannot read its log group. Check that the log group still exists and still holds at least one log."
    }
    connector-behind = {
      on        = true
      namespace = "oci_service_connector_hub"
      query     = "DataFreshness[5m]{connectorName =~ \"${var.connector_name_pattern}\"}.groupBy(connectorName).max() > ${var.connector_lag_minutes * 60000}"
      severity  = "WARNING"
      pending   = "PT15M"
      body      = "Records are more than ${var.connector_lag_minutes} minutes old when the connector delivers them. Split the logs over more connectors or add a filter."
    }
    stream-write-throttled = {
      on        = true
      namespace = "oci_streaming"
      query     = "PutMessagesThrottling.Count[5m].groupBy(resourceId).sum() > 0"
      severity  = "WARNING"
      pending   = "PT10M"
      body      = "The stream is refusing writes because it is full for its partitions. Partitions cannot be added to a stream: create a second stream and move some logs to it."
    }
    stream-not-read = {
      on        = true
      namespace = "oci_streaming"
      query     = "GetMessagesSuccess.Count[10m].groupBy(resourceId).absent(24h)"
      severity  = "CRITICAL"
      pending   = "PT30M"
      body      = "A stream that was being read has had no reader for more than 30 minutes. Records are lost when they pass the stream's retention (${var.stream_retention_hours} hours). Check the Abstract configuration that holds the Stream OCIDs."
    }
  }

  alarms = {
    for k, v in merge(local.collection_alarms, var.watch_streaming ? local.streaming_alarms : {}) : k => v if v.on && var.enabled
  }

  # Names follow Oracle's own landing-zone event list, plus the two API key events from the IAM
  # events reference.
  identity_events = [
    "com.oraclecloud.identitycontrolplane.uploadapikey",
    "com.oraclecloud.identitycontrolplane.deleteapikey",
    "com.oraclecloud.identitycontrolplane.createpolicy",
    "com.oraclecloud.identitycontrolplane.updatepolicy",
    "com.oraclecloud.identitycontrolplane.deletepolicy",
    "com.oraclecloud.identitycontrolplane.createuser",
    "com.oraclecloud.identitycontrolplane.updateuser",
    "com.oraclecloud.identitycontrolplane.updateuserstate",
    "com.oraclecloud.identitycontrolplane.updateusercapabilities",
    "com.oraclecloud.identitycontrolplane.deleteuser",
    "com.oraclecloud.identitycontrolplane.creategroup",
    "com.oraclecloud.identitycontrolplane.updategroup",
    "com.oraclecloud.identitycontrolplane.deletegroup",
    "com.oraclecloud.identitycontrolplane.addusertogroup",
    "com.oraclecloud.identitycontrolplane.removeuserfromgroup",
    "com.oraclecloud.identitycontrolplane.createidentityprovider",
    "com.oraclecloud.identitycontrolplane.updateidentityprovider",
    "com.oraclecloud.identitycontrolplane.deleteidentityprovider",
    "com.oraclecloud.identitycontrolplane.addidpgroupmapping",
    "com.oraclecloud.identitycontrolplane.updateidpgroupmapping",
    "com.oraclecloud.identitycontrolplane.removeidpgroupmapping",
  ]
}

# https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/ons_notification_topic
resource "oci_ons_notification_topic" "collection" {
  count          = var.enabled ? 1 : 0
  compartment_id = local.compartment_id
  name           = "${var.topic_name}-${var.region}"
  description    = "Abstract Security collection alerts"
  freeform_tags  = local.tags
}

# Each address gets a confirmation mail and receives nothing until the link in it is clicked.
resource "oci_ons_subscription" "email" {
  for_each       = var.enabled ? toset(local.emails) : toset([])
  compartment_id = local.compartment_id
  topic_id       = oci_ons_notification_topic.collection[0].id
  protocol       = "EMAIL"
  endpoint       = each.value
  freeform_tags  = local.tags
}

# https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/monitoring_alarm
resource "oci_monitoring_alarm" "collection" {
  for_each = local.alarms

  compartment_id               = local.compartment_id
  display_name                 = "abstract-security-${each.key}"
  namespace                    = each.value.namespace
  query                        = each.value.query
  severity                     = each.value.severity
  body                         = each.value.body
  destinations                 = [oci_ons_notification_topic.collection[0].id]
  is_enabled                   = true
  pending_duration             = each.value.pending
  repeat_notification_duration = var.repeat_notification
  message_format               = "ONS_OPTIMIZED"

  # The metrics sit in the compartment of the resource that emits them. The tenancy root with
  # in_subtree covers them all; a single compartment is for an administrator without root access.
  metric_compartment_id            = var.metric_compartment_ocid != "" ? var.metric_compartment_ocid : var.tenancy_ocid
  metric_compartment_id_in_subtree = var.metric_compartment_ocid == "" || var.metric_compartment_ocid == var.tenancy_ocid
  freeform_tags                    = local.tags
}

# ---------------------------------------------------------------- identity changes (home region)
# A rule only fires for its own compartment and the ones below, and IAM events belong to the root.

resource "oci_ons_notification_topic" "identity" {
  count          = var.enabled && var.watch_identity_changes ? 1 : 0
  provider       = oci.home
  compartment_id = local.compartment_id
  name           = "${var.topic_name}-identity"
  description    = "Changes to users, API keys, groups, policies and identity providers"
  freeform_tags  = local.tags
}

resource "oci_ons_subscription" "identity_email" {
  for_each       = var.enabled && var.watch_identity_changes ? toset(local.emails) : toset([])
  provider       = oci.home
  compartment_id = local.compartment_id
  topic_id       = oci_ons_notification_topic.identity[0].id
  protocol       = "EMAIL"
  endpoint       = each.value
  freeform_tags  = local.tags
}

# https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/events_rule
resource "oci_events_rule" "identity" {
  count          = var.enabled && var.watch_identity_changes ? 1 : 0
  provider       = oci.home
  compartment_id = var.tenancy_ocid
  display_name   = "abstract-security-identity-changes"
  description    = "A change to a user, API key, group or policy that could stop or widen Abstract Security's access"
  is_enabled     = true
  condition      = jsonencode({ eventType = local.identity_events })
  freeform_tags  = local.tags

  actions {
    actions {
      action_type = "ONS"
      is_enabled  = true
      topic_id    = oci_ons_notification_topic.identity[0].id
    }
  }
}
