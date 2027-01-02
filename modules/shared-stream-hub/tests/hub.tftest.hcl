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

run "a_plain_group_name_gives_the_same_policy_as_before" {
  command = apply
  assert {
    condition     = oci_identity_policy.reader[0].statements[0] == "Allow group AbstractSecurity to use stream-pull in compartment id ocid1.compartment.oc1..aaaa where target.stream.id='${oci_streaming_stream.shared.id}'"
    error_message = "An upgrade must not change the policy of a group in the Default domain."
  }
}

run "a_group_in_another_domain_by_its_own_field" {
  command = apply
  variables { identity_domain_name = "Corp" }
  assert {
    condition     = startswith(oci_identity_policy.reader[0].statements[0], "Allow group 'Corp'/'AbstractSecurity' to use stream-pull in ")
    error_message = "Oracle's form is '<domain>'/'<group>'."
  }
}

run "a_group_in_another_domain_typed_with_quotes" {
  command = apply
  variables { group_name = "'Corp'/'AbstractSecurity'" }
  assert {
    condition     = startswith(oci_identity_policy.reader[0].statements[0], "Allow group 'Corp'/'AbstractSecurity' to use stream-pull in ")
    error_message = "Typed as the variable says, the quotes must not be doubled."
  }
}

run "a_group_in_another_domain_typed_without_quotes" {
  command = apply
  variables { group_name = "Corp/Abstract Security" }
  assert {
    condition     = startswith(oci_identity_policy.reader[0].statements[0], "Allow group 'Corp'/'Abstract Security' to use stream-pull in ")
    error_message = "A slash separates the domain and the group."
  }
}

run "the_default_domain_and_a_name_with_a_space" {
  command = apply
  variables {
    identity_domain_name = "Default"
    group_name           = "Abstract Security"
  }
  assert {
    condition     = startswith(oci_identity_policy.reader[0].statements[0], "Allow group 'Abstract Security' to use stream-pull in ")
    error_message = "The Default domain is not named, and a name with a space keeps its quotes."
  }
}

run "the_form_checks_the_short_name" {
  command = plan
  variables { source_tenancies_json = "{\"Prod East\":{\"tenancy_ocid\":\"ocid1.tenancy.oc1..dddd\"}}" }
  expect_failures = [oci_streaming_stream.shared]
}

run "the_form_checks_the_tenancy" {
  command = plan
  variables { source_tenancies_json = "{\"Prod\":{\"tenancy_ocid\":\"ocid1.compartment.oc1..oops\"}}" }
  expect_failures = [oci_streaming_stream.shared]
}

run "the_form_checks_that_there_is_a_tenancy" {
  command = plan
  variables { source_tenancies_json = "{\"Prod\":{}}" }
  expect_failures = [oci_streaming_stream.shared]
}

run "a_compartment_left_out_or_null_means_any" {
  command = apply
  variables { source_tenancies_json = "{\"A\":{\"tenancy_ocid\":\"ocid1.tenancy.oc1..dddd\",\"connector_compartment_ocid\":null},\"B\":{\"tenancy_ocid\":\"ocid1.tenancy.oc1..eeee\"}}" }
  assert {
    condition     = alltrue([for k in ["A", "B"] : !strcontains(oci_identity_policy.admit[k].statements[1], "request.principal.compartment.id")])
    error_message = "Without a compartment the statement has no compartment condition."
  }
}

run "defined_tags_from_both_fields" {
  command = plan
  variables {
    defined_tags      = { "Finance.CostCenter" = "42" }
    defined_tags_text = " Operations.Owner = secops , Finance.Env=a=b"
  }
  assert {
    condition     = alltrue([for t in [oci_streaming_stream.shared.defined_tags, oci_identity_policy.reader[0].defined_tags, oci_identity_policy.admit["Sandbox"].defined_tags] : t == tomap({ "Finance.CostCenter" = "42", "Operations.Owner" = "secops", "Finance.Env" = "a=b" })])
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
