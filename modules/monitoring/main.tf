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
  # null, never {}: with nothing asked for, a plan leaves the defined tags that OCI or somebody else put there alone.
  defined_tags_all = merge(
    { for p in compact([for x in split(",", var.defined_tags_text) : trimspace(x)]) : trimspace(split("=", p)[0]) => trimspace(join("=", slice(split("=", p), 1, length(split("=", p))))) },
    var.defined_tags,
  )
  defined_tags = length(local.defined_tags_all) == 0 ? null : local.defined_tags_all
  # OCI adds these two by itself in most tenancies. Without this, every plan of a stack with defined tags would offer to take them away.
  oracle_tags = length(local.defined_tags_all) == 0 ? null : ["Oracle-Tags.CreatedBy", "Oracle-Tags.CreatedOn"]

  # Without this, a stream of another team that nobody reads for half an hour raises the alarm too.
  streams      = compact([for s in split(",", var.stream_ocids) : trimspace(s)])
  only_streams = length(local.streams) == 0 ? "" : "{resourceId ${length(local.streams) == 1 ? "=" : "=~"} \"${join("|", local.streams)}\"}"

  # Three days is the longest OCI allows: https://docs.oracle.com/en-us/iaas/Content/Monitoring/Reference/mql.htm
  goes_quiet = "OCI ends this alarm after three days, even when nothing was repaired: an OK message alone does not mean that it works again."

  collection_alarms = {
    audit-not-read = {
      on        = var.alarm_audit_not_read
      namespace = "oci_logging"
      query     = "SearchSuccess[1h]{namespace = \"audit\"}.grouping().absent(3d)"
      severity  = "CRITICAL"
      pending   = "PT5M" # the one-hour interval above already holds the wait
      body      = "Nobody has searched the Audit log in this region for more than an hour. Abstract Security reads Audit through Logging Search, so its collection has probably stopped. Check the configuration's status in Abstract, then the user's API key and AbstractSecurityPolicy. ${local.goes_quiet}"
    }
    service-logs-silent = {
      on        = var.alarm_service_logs_silent
      namespace = "oci_logging"
      query     = "BytesIngested[${var.service_logs_silent_hours}h]{logGroupName ${strcontains(var.log_group_name, "*") ? "=~" : "="} \"${var.log_group_name}\"}.grouping().absent(3d)"
      severity  = "WARNING"
      pending   = "PT5M" # the interval above already holds the wait; OCI caps pending at one hour
      body      = "No service log has written to ${var.log_group_name} for ${var.service_logs_silent_hours} hours. The logs may have been disabled, moved or deleted. ${local.goes_quiet}"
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
      query     = "PutMessagesThrottling.Count[5m]${local.only_streams}.groupBy(resourceId).sum() > 0"
      severity  = "WARNING"
      pending   = "PT10M"
      body      = "The stream is refusing writes because it is full for its partitions. Partitions cannot be added to a stream: create a second stream and move some logs to it."
    }
    stream-not-read = {
      on        = true
      namespace = "oci_streaming"
      query     = "GetMessagesSuccess.Count[10m]${local.only_streams}.groupBy(resourceId).absent(3d)"
      severity  = "CRITICAL"
      pending   = "PT30M"
      body      = "A stream that was being read has had no reader for more than 30 minutes. Records are lost when they pass the stream's retention (${var.stream_retention_hours} hours). Check the Abstract configuration that holds the Stream OCIDs. ${local.goes_quiet}"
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

  # Both lists are Oracle's own, from the "network" and "cloudguard" categories of
  # https://github.com/oci-landing-zones/terraform-oci-modules-observability/blob/main/events/preconfigured_events.tf
  network_events = [
    "com.oraclecloud.virtualnetwork.createvcn",
    "com.oraclecloud.virtualnetwork.deletevcn",
    "com.oraclecloud.virtualnetwork.updatevcn",
    "com.oraclecloud.virtualnetwork.createroutetable",
    "com.oraclecloud.virtualnetwork.deleteroutetable",
    "com.oraclecloud.virtualnetwork.updateroutetable",
    "com.oraclecloud.virtualnetwork.changeroutetablecompartment",
    "com.oraclecloud.virtualnetwork.createsecuritylist",
    "com.oraclecloud.virtualnetwork.deletesecuritylist",
    "com.oraclecloud.virtualnetwork.updatesecuritylist",
    "com.oraclecloud.virtualnetwork.changesecuritylistcompartment",
    "com.oraclecloud.virtualnetwork.createnetworksecuritygroup",
    "com.oraclecloud.virtualnetwork.deletenetworksecuritygroup",
    "com.oraclecloud.virtualnetwork.updatenetworksecuritygroup",
    "com.oraclecloud.virtualnetwork.updatenetworksecuritygroupsecurityrules",
    "com.oraclecloud.virtualnetwork.changenetworksecuritygroupcompartment",
    "com.oraclecloud.virtualnetwork.createdrg",
    "com.oraclecloud.virtualnetwork.deletedrg",
    "com.oraclecloud.virtualnetwork.updatedrg",
    "com.oraclecloud.virtualnetwork.createdrgattachment",
    "com.oraclecloud.virtualnetwork.deletedrgattachment",
    "com.oraclecloud.virtualnetwork.updatedrgattachment",
    "com.oraclecloud.virtualnetwork.createinternetgateway",
    "com.oraclecloud.virtualnetwork.deleteinternetgateway",
    "com.oraclecloud.virtualnetwork.updateinternetgateway",
    "com.oraclecloud.virtualnetwork.changeinternetgatewaycompartment",
    "com.oraclecloud.virtualnetwork.createlocalpeeringgateway",
    "com.oraclecloud.virtualnetwork.deletelocalpeeringgateway.end",
    "com.oraclecloud.virtualnetwork.updatelocalpeeringgateway",
    "com.oraclecloud.virtualnetwork.changelocalpeeringgatewaycompartment",
    "com.oraclecloud.natgateway.createnatgateway",
    "com.oraclecloud.natgateway.deletenatgateway",
    "com.oraclecloud.natgateway.updatenatgateway",
    "com.oraclecloud.natgateway.changenatgatewaycompartment",
    "com.oraclecloud.servicegateway.createservicegateway",
    "com.oraclecloud.servicegateway.deleteservicegateway.end",
    "com.oraclecloud.servicegateway.attachserviceid",
    "com.oraclecloud.servicegateway.detachserviceid",
    "com.oraclecloud.servicegateway.updateservicegateway",
    "com.oraclecloud.servicegateway.changeservicegatewaycompartment",
  ]
  cloud_guard_events = [
    "com.oraclecloud.cloudguard.problemdetected",
    "com.oraclecloud.cloudguard.problemdismissed",
    "com.oraclecloud.cloudguard.problemremediated",
  ]
}

# https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/ons_notification_topic
resource "oci_ons_notification_topic" "collection" {
  count          = var.enabled ? 1 : 0
  compartment_id = local.compartment_id
  name           = "${var.topic_name}-${var.region}"
  description    = "Abstract Security collection alerts"
  freeform_tags  = local.tags
  defined_tags   = local.defined_tags
}

# Each address gets a confirmation mail and receives nothing until the link in it is clicked.
resource "oci_ons_subscription" "email" {
  for_each       = var.enabled ? toset(local.emails) : toset([])
  compartment_id = local.compartment_id
  topic_id       = oci_ons_notification_topic.collection[0].id
  protocol       = "EMAIL"
  endpoint       = each.value
  freeform_tags  = local.tags
  defined_tags   = local.defined_tags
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
  defined_tags                     = local.defined_tags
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
  defined_tags   = local.defined_tags
}

resource "oci_ons_subscription" "identity_email" {
  for_each       = var.enabled && var.watch_identity_changes ? toset(local.emails) : toset([])
  provider       = oci.home
  compartment_id = local.compartment_id
  topic_id       = oci_ons_notification_topic.identity[0].id
  protocol       = "EMAIL"
  endpoint       = each.value
  freeform_tags  = local.tags
  defined_tags   = local.defined_tags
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
  defined_tags   = local.defined_tags

  actions {
    actions {
      action_type = "ONS"
      is_enabled  = true
      topic_id    = oci_ons_notification_topic.identity[0].id
    }
  }
}

# ---------------------------------------------------------------- network changes (this region)
# Network events are emitted where the network is, so each region needs its own rule.

resource "oci_events_rule" "network" {
  count          = var.enabled && var.watch_network_changes ? 1 : 0
  compartment_id = var.tenancy_ocid
  display_name   = "abstract-security-network-changes-${var.region}"
  description    = "A change to a network, route table, security list, security group or gateway"
  is_enabled     = true
  condition      = jsonencode({ eventType = local.network_events })
  freeform_tags  = local.tags
  defined_tags   = local.defined_tags

  actions {
    actions {
      action_type = "ONS"
      is_enabled  = true
      topic_id    = oci_ons_notification_topic.collection[0].id
    }
  }
}

# ---------------------------------------------------------------- Cloud Guard problems (home region)
# Oracle's landing zone keeps this rule in the home region, where Cloud Guard normally reports. The check below warns when
# it reports somewhere else.

data "oci_cloud_guard_cloud_guard_configuration" "this" {
  count          = var.enabled && var.watch_cloud_guard_problems ? 1 : 0
  compartment_id = var.tenancy_ocid
}

check "cloud_guard_reports_to_the_home_region" {
  assert {
    condition     = contains(["", local.home_region], coalesce(try(data.oci_cloud_guard_cloud_guard_configuration.this[0].reporting_region, ""), local.home_region))
    error_message = "Cloud Guard does not report to the home region, so the rule abstract-security-cloud-guard-problems may never fire. Create the same rule in the reporting region."
  }
}

resource "oci_ons_notification_topic" "cloud_guard" {
  count          = var.enabled && var.watch_cloud_guard_problems ? 1 : 0
  provider       = oci.home
  compartment_id = local.compartment_id
  name           = "${var.topic_name}-cloud-guard"
  description    = "Cloud Guard problems detected, dismissed and remediated"
  freeform_tags  = local.tags
  defined_tags   = local.defined_tags
}

resource "oci_ons_subscription" "cloud_guard_email" {
  for_each       = var.enabled && var.watch_cloud_guard_problems ? toset(local.emails) : toset([])
  provider       = oci.home
  compartment_id = local.compartment_id
  topic_id       = oci_ons_notification_topic.cloud_guard[0].id
  protocol       = "EMAIL"
  endpoint       = each.value
  freeform_tags  = local.tags
  defined_tags   = local.defined_tags
}

resource "oci_events_rule" "cloud_guard" {
  count          = var.enabled && var.watch_cloud_guard_problems ? 1 : 0
  provider       = oci.home
  compartment_id = var.tenancy_ocid
  display_name   = "abstract-security-cloud-guard-problems"
  description    = "A Cloud Guard problem was detected, dismissed or remediated"
  is_enabled     = true
  condition      = jsonencode({ eventType = local.cloud_guard_events })
  freeform_tags  = local.tags
  defined_tags   = local.defined_tags

  actions {
    actions {
      action_type = "ONS"
      is_enabled  = true
      topic_id    = oci_ons_notification_topic.cloud_guard[0].id
    }
  }
}
