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

run "a_region_that_is_not_the_streams_is_refused" {
  command = plan
  variables {
    region       = "eu-frankfurt-1"
    service_logs = { "prod-flows" = { service = "flowlogs", resource = "ocid1.vcn.oc1.iad.bbbb", category = "vcn" } }
  }
  expect_failures = [oci_logging_log_group.shared]
}

run "a_stream_named_by_its_full_region_is_accepted" {
  command = plan
  variables {
    hub_stream_ocid = "ocid1.stream.oc1.us-ashburn-1.aaaa"
    service_logs    = { "prod-flows" = { service = "flowlogs", resource = "ocid1.vcn.oc1.iad.bbbb", category = "vcn" } }
  }
}

run "the_hub_cannot_be_its_own_spoke" {
  command = plan
  variables {
    hub_tenancy_ocid = "ocid1.tenancy.oc1..bbbb"
    service_logs     = { "prod-flows" = { service = "flowlogs", resource = "ocid1.vcn.oc1.iad.bbbb", category = "vcn" } }
  }
  expect_failures = [oci_logging_log_group.shared]
}

run "defined_tags_from_both_fields" {
  command = plan
  variables {
    service_logs      = { "prod-flows" = { service = "flowlogs", resource = "ocid1.vcn.oc1.iad.bbbb", category = "vcn" } }
    defined_tags      = { "Finance.CostCenter" = "42" }
    defined_tags_text = " Operations.Owner = secops , Finance.Env=a=b"
  }
  assert {
    condition     = alltrue([for t in [oci_logging_log_group.shared.defined_tags, oci_logging_log.service["prod-flows"].defined_tags, oci_identity_policy.endorse.defined_tags, oci_sch_service_connector.shared.defined_tags] : t == tomap({ "Finance.CostCenter" = "42", "Operations.Owner" = "secops", "Finance.Env" = "a=b" })])
    error_message = "Every resource that takes defined tags gets those of both fields."
  }
}

run "no_defined_tags_means_null" {
  command = plan
  variables {
    service_logs = { "prod-flows" = { service = "flowlogs", resource = "ocid1.vcn.oc1.iad.bbbb", category = "vcn" } }
  }
  assert {
    condition     = local.defined_tags == null
    error_message = "An empty map would take away tags that OCI or somebody else added."
  }
}

run "a_defined_tag_without_a_namespace_is_refused" {
  command = plan
  variables {
    defined_tags_text = "CostCenter=42"
    service_logs      = { "prod-flows" = { service = "flowlogs", resource = "ocid1.vcn.oc1.iad.bbbb", category = "vcn" } }
  }
  expect_failures = [var.defined_tags_text]
}

run "a_defined_tag_key_without_a_namespace_is_refused" {
  command = plan
  variables {
    defined_tags = { CostCenter = "42" }
    service_logs = { "prod-flows" = { service = "flowlogs", resource = "ocid1.vcn.oc1.iad.bbbb", category = "vcn" } }
  }
  expect_failures = [var.defined_tags]
}

run "a_defined_tag_without_a_value_is_refused" {
  command = plan
  variables {
    defined_tags_text = "Finance.CostCenter="
    service_logs      = { "prod-flows" = { service = "flowlogs", resource = "ocid1.vcn.oc1.iad.bbbb", category = "vcn" } }
  }
  expect_failures = [var.defined_tags_text]
}

run "a_defined_tag_given_twice_is_refused" {
  command = plan
  variables {
    defined_tags_text = "Finance.CostCenter=1, finance.costcenter=2"
    service_logs      = { "prod-flows" = { service = "flowlogs", resource = "ocid1.vcn.oc1.iad.bbbb", category = "vcn" } }
  }
  expect_failures = [var.defined_tags_text]
}

run "the_tags_oracle_adds_by_itself_are_left_alone" {
  command = plan
  variables {
    defined_tags_text = "Finance.CostCenter=42"
    service_logs      = { "prod-flows" = { service = "flowlogs", resource = "ocid1.vcn.oc1.iad.bbbb", category = "vcn" } }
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
