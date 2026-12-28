# Plan only, on purpose: an apply would run the connect script. Terraform 1.7 or later.
mock_provider "oci" {}
mock_provider "time" {}

override_data {
  target = data.oci_identity_region_subscriptions.this
  values = { region_subscriptions = [
    { region_name = "us-ashburn-1", is_home_region = true, region_key = "IAD", status = "READY", state = "READY", tenancy_id = "t" },
    { region_name = "us-phoenix-1", is_home_region = false, region_key = "PHX", status = "READY", state = "READY", tenancy_id = "t" },
  ] }
}
override_data {
  target = data.oci_cloud_guard_cloud_guard_configuration.this
  values = { status = "DISABLED" }
}
override_data {
  target = data.oci_data_safe_data_safe_configuration.this
  values = { is_enabled = false }
}
override_module {
  target = module.tenancy
  outputs = {
    user_ocid            = "ocid1.user.oc1..example"
    home_region          = "us-ashburn-1"
    service_logs_skipped = {}
    policies             = ["AbstractSecurityPolicy"]
    service_logs_enabled = ["flow-prod-abc123", "bucket-write-a", "bucket-write-b", "bulk-vault-crypto-abc", "files"]
    service_log_groups   = "abstract-security"
    pulled_log_groups    = ["abstract-security"]
    stream_ocids         = "ocid1.stream.oc1..example"
  }
}
override_module {
  target  = module.alarms
  outputs = { alarms = [] }
}

variables {
  tenancy_ocid        = "ocid1.tenancy.oc1..example"
  region              = "us-phoenix-1"
  compartment_ocid    = "ocid1.compartment.oc1..example"
  abstract_account_id = "example"
}

run "defaults_need_nothing_enabled_in_oci" {
  command = plan
  assert {
    condition     = join(",", output.sources) == "audit,service_logs,vss,bastion" && join(",", output.configurations) == "OCI - Pull"
    error_message = "The defaults must validate in a tenancy without Cloud Guard or Data Safe."
  }
  assert {
    condition     = output.service_logs_by_kind == { "Network flow logs" = 1, "Bucket writes" = 2, "Vault key use" = 1, "Listed by hand" = 1 }
    error_message = "Logs are counted by kind."
  }
  assert {
    condition     = join(",", output.other_regions) == "us-ashburn-1"
    error_message = "The other subscribed regions are listed."
  }
}

run "cloud_guard_and_data_safe_are_found" {
  command = plan
  override_data {
    target = data.oci_cloud_guard_cloud_guard_configuration.this
    values = { status = "ENABLED" }
  }
  override_data {
    target = data.oci_data_safe_data_safe_configuration.this
    values = { is_enabled = true }
  }
  assert {
    condition     = join(",", output.sources) == "audit,cloud_guard,service_logs,vss,data_safe,bastion"
    error_message = "auto must pick up both services when they are enabled."
  }
}

run "off_means_off" {
  command = plan
  variables {
    cloud_guard                    = "off"
    data_safe                      = "off"
    collect_vulnerability_scanning = false
    collect_bastion                = false
  }
  assert {
    condition     = length(data.oci_cloud_guard_cloud_guard_configuration.this) == 0 && join(",", output.sources) == "audit,service_logs"
    error_message = "off must not even look the service up."
  }
}

run "one_configuration_per_source_and_one_for_the_stream" {
  command = plan
  variables {
    configuration_layout = "by_source"
    stream_busy_logs     = true
  }
  assert {
    condition     = join("|", output.configurations) == "OCI - Pull - Audit|OCI - Pull - Service logs|OCI - Pull - Vulnerability Scanning|OCI - Pull - Bastion|OCI - Pull - streams"
    error_message = "One configuration per source, plus the stream."
  }
}

run "choose_uses_the_switches" {
  command = plan
  variables {
    log_coverage         = "tenancy"
    log_types            = "choose"
    log_waf              = false
    log_functions        = true
    log_compartment_ocid = "ocid1.compartment.oc1..ignored"
  }
  assert {
    condition     = !contains(local.kinds, "waf") && contains(local.kinds, "functions") && join(",", local.log_compartments) == "ocid1.tenancy.oc1..example"
    error_message = "choose follows the switches, and tenancy covers the root and everything below it."
  }
}

run "more_compartments_need_a_coverage" {
  command = plan
  variables {
    log_coverage              = "none"
    more_log_compartments_csv = "ocid1.compartment.oc1..x"
  }
  expect_failures = [output.configurations]
}

run "an_existing_user_needs_its_ocid" {
  command = plan
  override_module {
    target  = module.connect
    outputs = { configurations = [], sources = [] }
  }
  variables {
    identity           = "existing"
    existing_user_ocid = "ocid1.group.oc1..wrong"
  }
  expect_failures = [output.configurations]
}

run "alarms_need_an_address" {
  command = plan
  variables { create_alarms = true }
  expect_failures = [output.configurations]
}

run "the_api_key_itself_is_refused" {
  command = plan
  variables { abstract_api_key_secret_ocid = "an-api-key" }
  expect_failures = [var.abstract_api_key_secret_ocid]
}
