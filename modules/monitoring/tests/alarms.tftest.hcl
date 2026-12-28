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
