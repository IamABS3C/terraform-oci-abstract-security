# Later changes to a stack that was applied. The first run makes it; each run after that plans one change against its state.
# What these mocks cannot show is the order of an apply: that OCI accepts the move out of a group before the group goes.
mock_provider "oci" {}
mock_provider "oci" {
  alias = "home"
}
mock_provider "oci" {
  alias = "cloud_guard"
}
mock_provider "time" {}

override_data {
  target = data.oci_identity_region_subscriptions.this
  values = {
    region_subscriptions = [{ region_name = "us-ashburn-1", is_home_region = true, region_key = "IAD", status = "READY", state = "READY", tenancy_id = "t" }]
  }
}
override_data {
  target = data.oci_core_vcns.bulk
  values = { virtual_networks = [{ id = "ocid1.vcn.oc1.iad.aaaaaaexample1", display_name = "prod", state = "AVAILABLE", compartment_id = "ocid1.compartment.oc1..aaaa" }] }
}
override_data {
  target = data.oci_objectstorage_bucket_summaries.bulk
  values = { bucket_summaries = [{ name = "finance" }, { name = "oci-logs._flowlogs.x" }] }
}
override_data {
  target = data.oci_logging_logs.pull
  values = { logs = [] }
}
override_data {
  target = data.oci_logging_logs.stream
  values = { logs = [] }
}
override_data {
  target = data.oci_logging_log_group.pull
  values = { compartment_id = "ocid1.compartment.oc1..aaaa" }
}

variables {
  tenancy_ocid               = "ocid1.tenancy.oc1..aaaa"
  region                     = "us-ashburn-1"
  compartment_ocid           = "ocid1.compartment.oc1..aaaa"
  bulk_log_compartment_ocids = ["ocid1.compartment.oc1..aaaa"]
}

run "applied" {
  command = apply
}

run "nothing_changes" {
  command = plan
  override_data {
    target = data.oci_logging_logs.pull
    values = { logs = [{ display_name = "bucket-write-finance" }, { display_name = "flow-prod-ample1" }] }
  }
  assert {
    condition     = length(oci_logging_log.service) == 2
    error_message = "The same answers keep both logs."
  }
}

run "a_short_listing_stops_the_plan" {
  command = plan
  override_data {
    target = data.oci_logging_logs.pull
    values = { logs = [{ display_name = "bucket-write-finance" }, { display_name = "flow-prod-ample1" }] }
  }
  override_data {
    target = data.oci_objectstorage_bucket_summaries.bulk
    values = { bucket_summaries = [] }
  }
  expect_failures = [terraform_data.bulk_listing_guard]
}

run "a_short_listing_stops_the_plan_when_a_tag_changes_too" {
  command = plan
  variables {
    freeform_tags = { cost = "1" }
  }
  override_data {
    target = data.oci_logging_logs.pull
    values = { logs = [{ display_name = "bucket-write-finance" }, { display_name = "flow-prod-ample1" }] }
  }
  override_data {
    target = data.oci_objectstorage_bucket_summaries.bulk
    values = { bucket_summaries = [] }
  }
  expect_failures = [terraform_data.bulk_listing_guard]
}

run "another_compartment_stops_the_plan" {
  command = plan
  variables {
    compartment_ocid = "ocid1.compartment.oc1..new"
  }
  override_data {
    target = data.oci_logging_logs.pull
    values = { logs = [{ display_name = "bucket-write-finance" }, { display_name = "flow-prod-ample1" }] }
  }
  override_data {
    target = data.oci_logging_log_groups.all
    values = { log_groups = [{ id = "ocid1.loggroup.oc1.iad.x", display_name = "abstract-security", compartment_id = "ocid1.compartment.oc1..aaaa" }] }
  }
  override_data {
    target = data.oci_logging_logs.other
    values = { logs = [
      { display_name = "bucket-write-finance", is_enabled = true, configuration = [{ source = [{ service = "objectstorage", resource = "finance", category = "write" }] }] },
      { display_name = "flow-prod-ample1", is_enabled = true, configuration = [{ source = [{ service = "flowlogs", resource = "ocid1.vcn.oc1.iad.aaaaaaexample1", category = "vcn" }] }] },
    ] }
  }
  expect_failures = [terraform_data.bulk_listing_guard]
}

run "another_compartment_stops_the_plan_without_bulk_logs_too" {
  command = plan
  variables {
    compartment_ocid           = "ocid1.compartment.oc1..new"
    bulk_log_compartment_ocids = []
  }
  expect_failures = [terraform_data.bulk_listing_guard]
}

run "a_group_renamed_in_the_console_stops_the_plan" {
  command = plan
  override_data {
    target = data.oci_logging_logs.pull
    values = { logs = [{ display_name = "bucket-write-finance" }, { display_name = "flow-prod-ample1" }] }
  }
  override_data {
    target = data.oci_logging_log_groups.all
    values = { log_groups = [{ id = "ocid1.loggroup.oc1.iad.x", display_name = "renamed", compartment_id = "ocid1.compartment.oc1..aaaa" }] }
  }
  override_data {
    target = data.oci_logging_logs.other
    values = { logs = [
      { display_name = "bucket-write-finance", is_enabled = true, configuration = [{ source = [{ service = "objectstorage", resource = "finance", category = "write" }] }] },
      { display_name = "flow-prod-ample1", is_enabled = true, configuration = [{ source = [{ service = "flowlogs", resource = "ocid1.vcn.oc1.iad.aaaaaaexample1", category = "vcn" }] }] },
    ] }
  }
  expect_failures = [terraform_data.bulk_listing_guard]
}

run "the_json_takes_over_a_bulk_log_by_its_name" {
  command = plan
  variables {
    service_logs_json = "{\"bucket-write-finance\":{\"service\":\"objectstorage\",\"resource\":\"finance\",\"category\":\"write\",\"retention_days\":90}}"
  }
  override_data {
    target = data.oci_logging_logs.pull
    values = { logs = [{ display_name = "bucket-write-finance" }, { display_name = "flow-prod-ample1" }] }
  }
  assert {
    condition     = oci_logging_log.service["bucket-write-finance"].retention_duration == 90 && length(oci_logging_log.service) == 2
    error_message = "The log stays and takes the retention of the entry."
  }
}

run "the_json_under_another_name_stops_and_says_what_to_do" {
  command = plan
  variables {
    service_logs_json = "{\"mine\":{\"service\":\"objectstorage\",\"resource\":\"finance\",\"category\":\"write\"}}"
  }
  override_data {
    target = data.oci_logging_logs.pull
    values = { logs = [{ display_name = "bucket-write-finance" }, { display_name = "flow-prod-ample1" }] }
  }
  expect_failures = [terraform_data.bulk_listing_guard]
}

run "single_to_by_service_and_a_short_listing" {
  command = plan
  variables {
    log_group_layout = "by_service"
  }
  override_data {
    target = data.oci_logging_logs.pull
    values = { logs = [{ display_name = "bucket-write-finance" }, { display_name = "flow-prod-ample1" }] }
  }
  override_data {
    target = data.oci_objectstorage_bucket_summaries.bulk
    values = { bucket_summaries = [] }
  }
  expect_failures = [terraform_data.bulk_listing_guard]
}

run "a_group_that_goes_away_keeps_its_logs_from_being_lost" {
  command = plan
  override_data {
    target = data.oci_logging_log_groups.all
    values = { log_groups = [{ id = "ocid1.loggroup.oc1.iad.x", display_name = "abstract-security-object-storage", compartment_id = "ocid1.compartment.oc1..aaaa" }] }
  }
  override_data {
    target = data.oci_logging_logs.retired
    values = { logs = [{ display_name = "bucket-write-finance" }] }
  }
  override_data {
    target = data.oci_objectstorage_bucket_summaries.bulk
    values = { bucket_summaries = [] }
  }
  expect_failures = [terraform_data.bulk_listing_guard]
}

run "a_group_that_goes_away_hands_its_logs_over" {
  command = plan
  override_data {
    target = data.oci_logging_log_groups.all
    values = { log_groups = [{ id = "ocid1.loggroup.oc1.iad.x", display_name = "abstract-security-stream", compartment_id = "ocid1.compartment.oc1..aaaa" }] }
  }
  override_data {
    target = data.oci_logging_logs.retired
    values = { logs = [{ display_name = "flow-prod-ample1" }] }
  }
  assert {
    condition     = length(oci_logging_log.service) == 2 && length(data.oci_logging_logs.retired) == 1
    error_message = "The logs move, so nothing stops."
  }
}

run "firewall_traffic_may_leave_with_the_stream" {
  command = plan
  override_data {
    target = data.oci_network_firewall_network_firewalls.bulk
    values = { network_firewall_collection = [] }
  }
  variables {
    bulk_network_firewall_logs = true
  }
  override_data {
    target = data.oci_logging_log_groups.all
    values = { log_groups = [{ id = "ocid1.loggroup.oc1.iad.x", display_name = "abstract-security-stream", compartment_id = "ocid1.compartment.oc1..aaaa" }] }
  }
  override_data {
    target = data.oci_logging_logs.retired
    values = { logs = [{ display_name = "bulk-nfw-traffic-abc" }] }
  }
  assert {
    condition     = length(local.retired_bulk_logs_missing) == 0
    error_message = "The traffic log exists only with a stream."
  }
}

run "a_group_of_somebody_else_is_not_ours" {
  command = plan
  override_data {
    target = data.oci_logging_log_groups.all
    values = { log_groups = [{ id = "ocid1.loggroup.oc1.iad.x", display_name = "abstract-security-archive", compartment_id = "ocid1.compartment.oc1..aaaa" }] }
  }
  override_data {
    target = data.oci_logging_logs.retired
    values = { logs = [{ display_name = "flow-old" }] }
  }
  assert {
    condition     = length(data.oci_logging_logs.retired) == 0
    error_message = "Only the names this template gives are its own."
  }
}
