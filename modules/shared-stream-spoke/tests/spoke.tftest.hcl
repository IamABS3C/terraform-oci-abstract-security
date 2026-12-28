# Planned against a mocked provider: no tenancy, no credentials. Terraform 1.7 or later.
mock_provider "oci" {}
mock_provider "oci" {
  alias = "home"
}
mock_provider "time" {}
override_data {
  target = data.oci_identity_region_subscriptions.this
  values = {
    region_subscriptions = [{ region_name = "us-ashburn-1", is_home_region = true, region_key = "IAD", status = "READY", state = "READY", tenancy_id = "t" }]
  }
}
variables {
  tenancy_ocid     = "ocid1.tenancy.oc1..bbbb"
  region           = "us-ashburn-1"
  compartment_ocid = "ocid1.compartment.oc1..bbbb"
  hub_tenancy_ocid = "ocid1.tenancy.oc1..aaaa"
  hub_stream_ocid  = "ocid1.stream.oc1.iad.aaaa"
}

run "writes_to_the_hub_stream" {
  command = plan
  variables {
    service_logs = { "prod-flows" = { service = "flowlogs", resource = "ocid1.vcn.oc1.iad.bbbb", category = "vcn" } }
  }
  assert {
    condition     = oci_sch_service_connector.shared.target[0].stream_id == "ocid1.stream.oc1.iad.aaaa" && startswith(oci_identity_policy.endorse.statements[1], "Endorse any-user to use stream-push in tenancy AbstractHub")
    error_message = "The connector targets the hub stream and the policy endorses it."
  }
}

run "no_log_is_refused" {
  command         = plan
  expect_failures = [oci_sch_service_connector.shared]
}
