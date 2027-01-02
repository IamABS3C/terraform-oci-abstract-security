# OCI answers a log's configuration with the log group's compartment, not the logged resource's. A second plan must not
# take that for a change: replacing the log would lose what it holds. Applied against a mocked provider.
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
  variables {
    # What OCI reports back: the log group's compartment.
    service_logs = { other = { service = "objectstorage", resource = "b", category = "read", compartment_id = "ocid1.compartment.oc1..aaaa" } }
  }
}

run "the_resource_compartment_is_not_a_change" {
  command = plan
  variables {
    service_logs = { other = { service = "objectstorage", resource = "b", category = "read", compartment_id = "ocid1.compartment.oc1..other" } }
  }
  assert {
    condition     = oci_logging_log.service["other"].configuration[0].compartment_id == "ocid1.compartment.oc1..aaaa"
    error_message = "A log whose resource is in another compartment would be replaced by the next apply."
  }
}
