# Plan only, on purpose: an apply would run the script.
variables {
  tenancy_ocid        = "ocid1.tenancy.oc1..example"
  user_ocid           = "ocid1.user.oc1..example"
  home_region         = "us-ashburn-1"
  abstract_account_id = "example"
}

run "defaults_match_the_abstract_form" {
  command = plan
  assert {
    condition     = join(",", output.sources) == "audit,cloud_guard,service_logs"
    error_message = "The default sources must be the ones the Abstract form ticks."
  }
}

run "nothing_secret_in_state" {
  command = plan
  variables { abstract_api_key_secret_ocid = "ocid1.vaultsecret.oc1.iad.example" }
  assert {
    condition     = join(",", sort(keys(terraform_data.connect.triggers_replace))) == "account,api,name,tenancy,user"
    error_message = "Only these five values may be kept in state."
  }
}

run "streams_need_a_list_of_pulled_groups" {
  command = plan
  variables { stream_ocids = "ocid1.stream.oc1.iad.example" }
  expect_failures = [terraform_data.connect]
}

run "the_streamed_group_cannot_be_pulled" {
  command = plan
  variables {
    stream_ocids       = "ocid1.stream.oc1.iad.example"
    service_log_groups = "abstract-security, abstract-security-stream"
  }
  expect_failures = [terraform_data.connect]
}

run "streams_become_a_second_configuration" {
  command = plan
  variables {
    stream_ocids       = "ocid1.stream.oc1.iad.example"
    service_log_groups = "abstract-security"
  }
  assert {
    condition     = length(terraform_data.connect.triggers_replace) == 6
    error_message = "This design must plan."
  }
}

run "an_api_key_in_the_secret_field_is_refused" {
  command = plan
  variables { abstract_api_key_secret_ocid = "not-an-ocid" }
  expect_failures = [var.abstract_api_key_secret_ocid]
}

run "a_layout_names_every_configuration" {
  command = plan
  variables { configuration_layout = "service_logs_apart" }
  assert {
    condition     = join("|", output.configurations) == "Oracle Cloud Infrastructure|Oracle Cloud Infrastructure - Service logs"
    error_message = "Service logs get their own configuration."
  }
}
