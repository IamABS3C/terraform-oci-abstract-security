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
    condition     = join(",", sort(keys(terraform_data.run_keep[0].triggers_replace))) == "account,api,groups,layout,name,run_again,streams,tenancy,user" && join(",", sort(keys(terraform_data.answers[0].input))) == "account,api,groups,home_region,layout,mode,name,run_again,sources,streams,tenancy,user"
    error_message = "Only the answers may be kept in state."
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
    condition     = join(",", terraform_data.run_keep[0].triggers_replace.streams) == "ocid1.stream.oc1.iad.example"
    error_message = "This design must plan."
  }
}

run "an_api_key_in_the_secret_field_is_refused" {
  command = plan
  variables { abstract_api_key_secret_ocid = "not-an-ocid" }
  expect_failures = [terraform_data.connect]
}

run "a_shared_stream_goes_beside_every_log_group" {
  command = plan
  variables {
    stream_ocids     = "ocid1.stream.oc1.iad.example"
    stream_is_shared = true
  }
  assert {
    condition     = length(output.configurations) == 2
    error_message = "The shared stream holds other tenancies' logs, so pulling every group here is no double."
  }
}

run "a_layout_names_every_configuration" {
  command = plan
  variables { configuration_layout = "service_logs_apart" }
  assert {
    condition     = join("|", output.configurations) == "Oracle Cloud Infrastructure|Oracle Cloud Infrastructure - Service logs"
    error_message = "Service logs get their own configuration."
  }
}

run "update_makes_every_setting_count" {
  command = plan
  variables { when_configuration_exists = "update" }
  assert {
    condition     = terraform_data.run_update[0].triggers_replace.sources == tolist(["audit", "cloud_guard", "service_logs"])
    error_message = "With update, a changed source must run the script again."
  }
}

run "off_runs_nothing_and_still_names_the_configuration" {
  command = plan
  variables {
    enabled             = false
    abstract_account_id = ""
  }
  assert {
    condition     = length(concat(terraform_data.answers, terraform_data.connect, terraform_data.run_keep, terraform_data.run_update)) == 0 && join("|", output.configurations) == "Oracle Cloud Infrastructure"
    error_message = "The quick start needs the names for its handover sheet."
  }
}

run "a_typed_key_plans_and_stays_out_of_state" {
  command = plan
  variables {
    abstract_api_key_source = "typed_here"
    abstract_api_key        = "dummy-key"
  }
  assert {
    condition     = join(",", sort(keys(terraform_data.run_keep[0].triggers_replace))) == "account,api,groups,layout,name,run_again,streams,tenancy,user" && join(",", sort(keys(terraform_data.answers[0].input))) == "account,api,groups,home_region,layout,mode,name,run_again,sources,streams,tenancy,user"
    error_message = "Neither the key nor where it comes from may be kept in state."
  }
}

run "typed_here_needs_a_key" {
  command = plan
  variables { abstract_api_key_source = "typed_here" }
  expect_failures = [terraform_data.connect]
}

run "a_secret_ocid_in_the_key_field_is_refused" {
  command = plan
  variables {
    abstract_api_key_source = "typed_here"
    abstract_api_key        = "ocid1.vaultsecret.oc1.iad.example"
  }
  expect_failures = [terraform_data.connect]
}

run "a_key_with_a_space_is_refused" {
  command = plan
  variables {
    abstract_api_key_source = "typed_here"
    abstract_api_key        = "two words"
  }
  expect_failures = [terraform_data.connect]
}

run "an_account_is_needed" {
  command = plan
  variables { abstract_account_id = "" }
  expect_failures = [terraform_data.connect]
}
