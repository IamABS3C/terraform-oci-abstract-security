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
  source_tenancies = {
    Production = { tenancy_ocid = "ocid1.tenancy.oc1..bbbb", connector_compartment_ocid = "ocid1.compartment.oc1..bbbb" }
    Sandbox    = { tenancy_ocid = "ocid1.tenancy.oc1..cccc" }
  }
}

run "one_admit_policy_per_tenancy" {
  command = apply # the statements hold the new stream's OCID; the provider is mocked, nothing is created
  assert {
    condition     = length(oci_identity_policy.admit) == 2 && alltrue([for p in oci_identity_policy.admit : startswith(p.statements[0], "Define tenancy ") && startswith(p.statements[1], "Admit any-user of tenancy ")])
    error_message = "Each source tenancy gets its own Define and Admit pair."
  }
  assert {
    condition     = strcontains(oci_identity_policy.admit["Production"].statements[1], "request.principal.compartment.id='ocid1.compartment.oc1..bbbb'") && !strcontains(oci_identity_policy.admit["Sandbox"].statements[1], "request.principal.compartment.id")
    error_message = "The connector compartment limits the statement only where it is given."
  }
  assert {
    condition     = strcontains(oci_identity_policy.reader[0].statements[0], "where target.stream.id='${oci_streaming_stream.shared.id}'")
    error_message = "Abstract may read this stream only, not every stream in the compartment."
  }
}
