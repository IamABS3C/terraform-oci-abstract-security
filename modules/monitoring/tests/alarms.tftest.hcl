# Planned against a mocked provider: no tenancy, no credentials. Terraform 1.7 or later.
mock_provider "oci" {}
mock_provider "oci" {
  alias = "home"
}
override_data {
  target = data.oci_identity_region_subscriptions.this
  values = {
    region_subscriptions = [{ region_name = "us-ashburn-1", is_home_region = true, region_key = "IAD", status = "READY", state = "READY", tenancy_id = "t" }]
  }
}
variables {
  tenancy_ocid     = "ocid1.tenancy.oc1..aaaa"
  region           = "us-ashburn-1"
  compartment_ocid = "ocid1.compartment.oc1..aaaa"
  alert_emails     = ["security-logs@example.com"]
}

run "pull_only" {
  command = plan
  assert {
    condition     = length(oci_monitoring_alarm.collection) == 2 && length(oci_events_rule.identity) == 0
    error_message = "The default is the two alarms on pulled sources."
  }
}

run "with_streaming_and_identity" {
  command = plan
  variables {
    watch_streaming        = true
    watch_identity_changes = true
  }
  assert {
    condition     = length(oci_monitoring_alarm.collection) == 7 && length(oci_events_rule.identity) == 1
    error_message = "Two pull alarms, five streaming alarms and the identity rule."
  }
  assert {
    condition = alltrue([for e in ["createuser", "creategroup", "createpolicy", "addusertogroup", "uploadapikey"] :
    strcontains(oci_events_rule.identity[0].condition, "identitycontrolplane.${e}\"")])
    error_message = "The rule must report new access, not only changes to existing access."
  }
}

run "alarm_timing_and_streams" {
  command = plan
  variables {
    watch_streaming = true
  }
  assert {
    condition     = strcontains(oci_monitoring_alarm.collection["stream-not-read"].query, "groupBy(resourceId)")
    error_message = "A healthy stream must not hide one that is no longer read."
  }
  assert {
    condition     = oci_monitoring_alarm.collection["audit-not-read"].pending_duration == "PT5M"
    error_message = "The query interval is already an hour; a long pending time doubles it."
  }
}

run "one_compartment" {
  command = plan
  variables {
    metric_compartment_ocid = "ocid1.compartment.oc1..aaaa"
    alarm_audit_not_read    = false
  }
  assert {
    condition     = alltrue([for a in oci_monitoring_alarm.collection : !a.metric_compartment_id_in_subtree])
    error_message = "A single compartment must not be read with its subtree."
  }
}

run "network_and_cloud_guard_mail" {
  command = plan
  variables {
    watch_network_changes      = true
    watch_cloud_guard_problems = true
  }
  override_data {
    target = data.oci_cloud_guard_cloud_guard_configuration.this
    values = { status = "ENABLED", reporting_region = "us-ashburn-1" }
  }
  assert {
    condition     = join(",", output.rules) == "abstract-security-network-changes-us-ashburn-1,abstract-security-cloud-guard-problems"
    error_message = "One rule for each, and none for identity."
  }
  assert {
    condition = alltrue([for e in ["virtualnetwork.updatesecuritylist", "virtualnetwork.updateroutetable", "natgateway.createnatgateway", "servicegateway.deleteservicegateway.end"] :
    strcontains(oci_events_rule.network[0].condition, "com.oraclecloud.${e}\"")])
    error_message = "Security lists, routes and gateways must all be reported."
  }
}

run "cloud_guard_in_another_region_is_said" {
  command = plan
  variables { watch_cloud_guard_problems = true }
  override_data {
    target = data.oci_cloud_guard_cloud_guard_configuration.this
    values = { status = "ENABLED", reporting_region = "us-phoenix-1" }
  }
  expect_failures = [check.cloud_guard_reports_to_the_home_region]
}

run "without_a_stream_named_every_stream_is_watched" {
  command = plan
  variables { watch_streaming = true }
  assert {
    condition = (oci_monitoring_alarm.collection["stream-write-throttled"].query == "PutMessagesThrottling.Count[5m].groupBy(resourceId).sum() > 0" &&
    startswith(oci_monitoring_alarm.collection["stream-not-read"].query, "GetMessagesSuccess.Count[10m].groupBy(resourceId).absent("))
    error_message = "A stack made before stream_ocids existed keeps its query."
  }
}

run "only_the_named_streams_are_watched" {
  command = plan
  variables {
    watch_streaming = true
    stream_ocids    = "ocid1.stream.oc1.iad.a, ocid1.stream.oc1.iad.b"
  }
  assert {
    condition = (startswith(oci_monitoring_alarm.collection["stream-write-throttled"].query, "PutMessagesThrottling.Count[5m]{resourceId =~ \"ocid1.stream.oc1.iad.a|ocid1.stream.oc1.iad.b\"}.groupBy") &&
    startswith(oci_monitoring_alarm.collection["stream-not-read"].query, "GetMessagesSuccess.Count[10m]{resourceId =~ \"ocid1.stream.oc1.iad.a|ocid1.stream.oc1.iad.b\"}.groupBy"))
    error_message = "Another team's stream must not raise an alarm that says to check Abstract."
  }
}

run "one_named_stream_is_matched_exactly" {
  command = plan
  variables {
    watch_streaming = true
    stream_ocids    = "ocid1.stream.oc1.iad.a"
  }
  assert {
    condition     = strcontains(oci_monitoring_alarm.collection["stream-not-read"].query, "{resourceId = \"ocid1.stream.oc1.iad.a\"}")
    error_message = "One stream needs no fuzzy match."
  }
}

run "something_else_than_a_stream_is_refused" {
  command = plan
  variables { stream_ocids = "my-stream" }
  expect_failures = [var.stream_ocids]
}

run "defined_tags_from_both_fields" {
  command = plan
  variables {
    watch_identity_changes     = true
    watch_network_changes      = true
    watch_cloud_guard_problems = true
    defined_tags               = { "Finance.CostCenter" = "42" }
    defined_tags_text          = " Operations.Owner = secops , Finance.Env=a=b"
  }
  override_data {
    target = data.oci_cloud_guard_cloud_guard_configuration.this
    values = { status = "ENABLED", reporting_region = "us-ashburn-1" }
  }
  assert {
    condition = alltrue([for t in [oci_ons_notification_topic.collection[0].defined_tags, oci_ons_notification_topic.identity[0].defined_tags, oci_ons_notification_topic.cloud_guard[0].defined_tags,
      oci_ons_subscription.email["security-logs@example.com"].defined_tags, oci_ons_subscription.identity_email["security-logs@example.com"].defined_tags,
      oci_ons_subscription.cloud_guard_email["security-logs@example.com"].defined_tags, oci_monitoring_alarm.collection["audit-not-read"].defined_tags,
    oci_events_rule.identity[0].defined_tags, oci_events_rule.network[0].defined_tags, oci_events_rule.cloud_guard[0].defined_tags] : t == tomap({ "Finance.CostCenter" = "42", "Operations.Owner" = "secops", "Finance.Env" = "a=b" })])
    error_message = "Every resource that takes defined tags gets those of both fields."
  }
}

run "no_defined_tags_means_null" {
  command = plan
  assert {
    condition     = local.defined_tags == null
    error_message = "An empty map would take away tags that OCI or somebody else added."
  }
}

run "a_defined_tag_without_a_namespace_is_refused" {
  command = plan
  variables { defined_tags_text = "CostCenter=42" }
  expect_failures = [var.defined_tags_text]
}

run "a_defined_tag_key_without_a_namespace_is_refused" {
  command = plan
  variables { defined_tags = { CostCenter = "42" } }
  expect_failures = [var.defined_tags]
}

run "an_absence_alarm_lasts_a_weekend_and_says_when_it_stops" {
  command = plan
  variables { watch_streaming = true }
  assert {
    condition = alltrue([for k in ["audit-not-read", "service-logs-silent", "stream-not-read"] :
    endswith(oci_monitoring_alarm.collection[k].query, ".absent(3d)") && strcontains(oci_monitoring_alarm.collection[k].body, "three days")])
    error_message = "OCI ends an absence alarm after its detection period, repaired or not. Three days is the longest it allows."
  }
}

run "a_defined_tag_without_a_value_is_refused" {
  command = plan
  variables {
    defined_tags_text = "Finance.CostCenter="
  }
  expect_failures = [var.defined_tags_text]
}

run "a_defined_tag_given_twice_is_refused" {
  command = plan
  variables {
    defined_tags_text = "Finance.CostCenter=1, finance.costcenter=2"
  }
  expect_failures = [var.defined_tags_text]
}

run "the_tags_oracle_adds_by_itself_are_left_alone" {
  command = plan
  variables {
    defined_tags_text = "Finance.CostCenter=42"
  }
  assert {
    condition     = jsonencode(local.oracle_tags) == jsonencode(["Oracle-Tags.CreatedBy", "Oracle-Tags.CreatedOn"])
    error_message = "Every later plan would offer to take away the two tags that OCI adds to new objects."
  }
  assert {
    condition     = local.oracle_tags != null && length(regexall("(?m)^provider \"oci\"", file("versions.tf"))) == length(regexall("(?m)^  ignore_defined_tags = local.oracle_tags$", file("versions.tf")))
    error_message = "Every provider block needs ignore_defined_tags."
  }
}
