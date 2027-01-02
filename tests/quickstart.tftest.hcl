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
    policy_statements    = { AbstractSecurityPolicy = ["Allow group AbstractSecurity to read audit-events in tenancy"] }
    fingerprint          = "aa:bb"
    group_name           = "AbstractSecurity"
    service_logs_enabled = ["flow-prod-abc123", "bucket-write-a", "bucket-write-b", "bulk-vault-crypto-abc", "files"]
    service_log_groups   = "abstract-security"
    pulled_log_groups    = ["abstract-security"]
    stream_ocids         = "ocid1.stream.oc1..example"

    compartments_covered   = ["(root compartment)", "prod/net"]
    compartments_left_out  = []
    compartments_not_found = []
    log_groups_seen        = ["abstract-security", "landing-zone"]
  }
}
override_data {
  target = data.oci_identity_tenancy.this
  values = { name = "examplecorp" }
}
override_module {
  target  = module.alarms
  outputs = { alarms = [], rules = [] }
}

variables {
  tenancy_ocid        = "ocid1.tenancy.oc1..example"
  region              = "us-phoenix-1"
  compartment_ocid    = "ocid1.compartment.oc1..example"
  abstract_account_id = "example"
  user_email          = "security-logs@example.com"
}

run "a_new_user_without_an_address_is_warned_about" {
  command = plan
  variables { user_email = "" }
  expect_failures = [check.user_email]
}

run "a_typed_key_reaches_the_connect_module" {
  command = plan
  variables {
    abstract_api_key_source = "typed_here"
    abstract_api_key        = "dummy-key"
  }
  assert {
    condition     = join(",", output.configurations) == "OCI - Pull"
    error_message = "A typed key must plan."
  }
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
    other_log_groups_csv = "landing-zone"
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

# With abstract_setup = automatic the connect template stops first, with the same advice (its own tests).
run "the_api_key_itself_is_refused" {
  command = plan
  variables {
    abstract_setup               = "manual"
    abstract_api_key_secret_ocid = "an-api-key"
  }
  expect_failures = [output.configurations]
}

run "by_hand_needs_no_account_and_lists_every_field" {
  command = plan
  variables {
    abstract_setup      = "manual"
    abstract_account_id = ""
  }
  assert {
    condition     = output.abstract_form[0]["User OCID"] == "ocid1.user.oc1..example" && output.abstract_form[0]["Home region"] == "us-ashburn-1" && output.abstract_form[0]["Key fingerprint"] == "(shown by OCI when you add the API key)"
    error_message = "The form values must be complete without the Abstract API."
  }
  assert {
    condition     = strcontains(output.abstract_form[0]["Sources: untick"], "Cloud Guard problems and sightings") && !strcontains(output.abstract_form[0]["Sources: tick"], "Cloud Guard")
    error_message = "Cloud Guard is ticked by default in the form, so the sheet must say to untick it."
  }
  assert {
    condition     = strcontains(output.handover, "Allow group AbstractSecurity to read audit-events in tenancy") && strcontains(output.next_steps, "1. In the OCI Console open Identity & Security")
    error_message = "The sheet holds the statements word for word and starts with the key."
  }
}

run "by_hand_with_a_public_key" {
  command = plan
  variables {
    abstract_setup     = "manual"
    api_public_key_pem = "-----BEGIN PUBLIC KEY-----"
  }
  assert {
    condition     = output.abstract_form[0]["Key fingerprint"] == "aa:bb" && strcontains(output.next_steps, "1. In Abstract open Connectors")
    error_message = "With a public key there is no key to add by hand."
  }
}

# With identity = create the tenancy template stops first, on the user it would make (its own tests).
run "a_private_key_is_refused" {
  command = plan
  variables {
    abstract_setup     = "manual"
    identity           = "existing"
    api_public_key_pem = "-----BEGIN SOMETHING ELSE-----"
  }
  expect_failures = [output.configurations]
}

run "the_sheet_splits_sources_like_the_script" {
  command = plan
  variables {
    abstract_setup       = "manual"
    configuration_layout = "service_logs_apart"
    stream_busy_logs     = true
    other_log_groups_csv = "landing-zone"
  }
  assert {
    condition     = join("|", [for f in output.abstract_form : f["Connector name"]]) == "OCI - Pull|OCI - Pull - Service logs|OCI - Pull - streams"
    error_message = "One block per configuration."
  }
  assert {
    condition     = output.abstract_form[0]["Service log groups"] == "(leave empty)" && output.abstract_form[1]["Service log groups"] == "abstract-security, landing-zone" && output.abstract_form[2]["Stream OCIDs"] == "ocid1.stream.oc1..example" && output.abstract_form[2]["Sources: tick"] == "(none)"
    error_message = "Pulled groups go with service logs, streams go alone."
  }
}

run "a_second_region_adds_nothing_to_abstract" {
  command = plan
  variables {
    abstract_setup      = "connected"
    abstract_account_id = ""
    identity            = "existing" # and no existing_user_ocid: it is not needed here
    create_policies     = false
  }
  assert {
    condition     = length(output.configurations) == 0 && length(output.abstract_form) == 0 && strcontains(output.handover, "already connected") && strcontains(output.handover, "Nothing was sent to Abstract by this run") && strcontains(output.next_steps, "Nothing was sent to Abstract by this run") && !strcontains(output.handover, "nothing to do")
    error_message = "connected must not name or make a configuration."
  }
}

run "a_second_region_with_a_stream_names_it" {
  command = plan
  variables {
    abstract_setup      = "connected"
    abstract_account_id = ""
    identity            = "existing"
    create_policies     = false
    stream_busy_logs    = true
  }
  assert {
    condition     = strcontains(output.handover, "has to be added by hand") && strcontains(output.next_steps, "ocid1.stream.oc1..example") && !strcontains(output.handover, "nothing to do")
    error_message = "connected with a stream leaves something to do in Abstract."
  }
}

run "a_public_key_in_use_is_not_refused_later" {
  command = plan
  variables {
    abstract_setup      = "connected"
    abstract_account_id = ""
    api_public_key_pem  = "-----BEGIN PUBLIC KEY-----"
  }
  expect_failures = [check.connected_makes_a_user]
  assert {
    condition     = length(output.configurations) == 0
    error_message = "A stack that was manual may go on as connected with its key."
  }
}

run "a_new_group_needs_its_policies" {
  command = plan
  variables { create_policies = false }
  expect_failures = [output.configurations]
}

run "every_source_has_a_state" {
  command = plan
  assert {
    condition     = output.source_status["Bucket writes"] == "2 switched on by this stack" && startswith(output.source_status["Cloud Guard"], "Not collected: Cloud Guard is not enabled") && startswith(output.source_status["WAF"], "No such resource") && startswith(output.source_status["DNS queries"], "Not chosen")
    error_message = "Each source says whether it is collected and what to do."
  }
}

run "advice_follows_what_was_found" {
  command = plan
  assert {
    condition     = strcontains(join("|", output.recommendations), "Enable Cloud Guard") && strcontains(join("|", output.recommendations), "Turn on the alarms") && strcontains(join("|", output.recommendations), "Cover the whole tenancy") && strcontains(output.handover, "5. RECOMMENDED FOR THIS TENANCY")
    error_message = "The plan advises on what is off."
  }
}

run "nothing_to_advise_when_all_is_on" {
  command = plan
  variables {
    log_coverage           = "tenancy"
    log_types              = "choose"
    log_network_flows      = true
    stream_busy_logs       = true
    other_log_groups_csv   = "landing-zone"
    cloud_guard            = "off"
    data_safe              = "off"
    create_alarms          = true
    alert_emails_csv       = "soc@example.com"
    watch_identity_changes = true
  }
  assert {
    condition     = join("|", output.recommendations) == "Nothing to add: the recommended settings are on."
    error_message = "Advice that was followed, or refused on purpose, is not repeated."
  }
}

run "the_sheet_names_tenancy_regions_and_compartments" {
  command = plan
  assert {
    condition     = strcontains(output.handover, "Tenancy: examplecorp (ocid1.tenancy.oc1..example)") && strcontains(output.handover, "Regions: home us-ashburn-1, this run us-phoenix-1, subscribed us-ashburn-1, us-phoenix-1") && strcontains(output.handover, "  prod/net")
    error_message = "Names are written out in full."
  }
}

run "a_region_without_a_subscription_stops" {
  command = plan
  variables { region = "eu-frankfurt-1" }
  expect_failures = [output.configurations]
}

run "an_unknown_compartment_is_named" {
  command = plan
  override_module {
    target = module.tenancy
    outputs = {
      user_ocid            = "ocid1.user.oc1..example", home_region = "us-ashburn-1", service_logs_skipped = {}, policies = [], policy_statements = {}, fingerprint = "", group_name = "AbstractSecurity",
      service_logs_enabled = [], service_log_groups = "abstract-security", pulled_log_groups = ["abstract-security"], stream_ocids = "ocid1.stream.oc1..example",
      compartments_covered = [], compartments_left_out = [], compartments_not_found = ["ocid1.compartment.oc1..typo"], log_groups_seen = ["abstract-security"]
    }
  }
  expect_failures = [check.compartments]
}

run "the_streamed_group_cannot_be_pulled_too" {
  command = plan
  variables {
    stream_busy_logs     = true
    other_log_groups_csv = "landing-zone, abstract-security-stream"
  }
  expect_failures = [var.other_log_groups_csv]
}

run "a_misspelt_log_group_is_named" {
  command = plan
  variables {
    stream_busy_logs     = true
    other_log_groups_csv = "landing-zone, landing-zoen"
  }
  expect_failures = [check.log_groups]
}

run "wrong_values_are_refused" {
  command = plan
  variables {
    configuration_name        = "OCI "
    more_log_compartments_csv = "prod"
    skip_compartments_csv     = "ocid1.tenancy.oc1..example"
    flow_capture_filter_ocid  = "filter"
    alert_emails_csv          = "soc"
  }
  expect_failures = [var.configuration_name, var.more_log_compartments_csv, var.skip_compartments_csv, var.flow_capture_filter_ocid, var.alert_emails_csv]
}

run "a_user_and_group_can_be_looked_up" {
  command = plan
  variables {
    abstract_setup       = "manual"
    abstract_account_id  = ""
    identity             = "existing"
    existing_user_ocid   = "collector"
    existing_group_ocid  = "ocid1.group.oc1..example"
    identity_domain_ocid = "ocid1.domain.oc1..example"
  }
  override_data {
    target = data.oci_identity_users.chosen
    values = { users = [{ id = "ocid1.user.oc1..found", name = "collector" }] }
  }
  override_data {
    target = data.oci_identity_group.chosen
    values = { name = "Collectors" }
  }
  override_data {
    target = data.oci_identity_domain.chosen
    values = { display_name = "Security" }
  }
  assert {
    condition     = output.user_ocid == "ocid1.user.oc1..found" && local.group_name == "Collectors" && local.identity_domain_name == "Security"
    error_message = "Names come from what was picked."
  }
}

run "a_user_name_that_does_not_exist_stops" {
  command = plan
  variables {
    abstract_setup      = "manual"
    abstract_account_id = ""
    identity            = "existing"
    existing_user_ocid  = "nobody"
  }
  override_data {
    target = data.oci_identity_users.chosen
    values = { users = [] }
  }
  expect_failures = [output.configurations]
}

run "an_api_key_with_a_space_is_refused" {
  command = plan
  variables {
    abstract_setup          = "manual"
    abstract_api_key_source = "typed_here"
    abstract_api_key        = "dummy key"
  }
  expect_failures = [output.configurations]
}

run "a_list_of_commas_is_no_address" {
  command = plan
  variables {
    create_alarms    = true
    alert_emails_csv = " , "
  }
  expect_failures = [output.configurations]
}

run "a_log_group_that_was_not_given_is_named" {
  command = plan
  variables { stream_busy_logs = true }
  expect_failures = [check.log_groups_not_given]
}

run "connected_that_makes_a_user_is_warned_about" {
  command = plan
  variables {
    abstract_setup      = "connected"
    abstract_account_id = ""
  }
  expect_failures = [check.connected_makes_a_user]
}

run "json_without_a_resource_is_refused" {
  command = plan
  variables { more_service_logs_json = "{\"files\":{\"service\":\"filestorage\",\"category\":\"nfslogs\"}}" }
  expect_failures = [var.more_service_logs_json]
}

run "defined_tags_need_a_namespace_and_a_key" {
  command = plan
  variables {
    defined_tags      = { CostCenter = "42" }
    defined_tags_text = "Finance.CostCenter"
  }
  expect_failures = [var.defined_tags, var.defined_tags_text]
}

run "the_same_defined_tag_twice_is_refused" {
  command = plan
  variables { defined_tags_text = "Finance.CostCenter=42,finance.costcenter=43" }
  expect_failures = [var.defined_tags_text]
}

run "no_answer_about_data_safe_is_off" {
  command = plan
  override_data {
    target = data.oci_data_safe_data_safe_configuration.this
    values = { is_enabled = null }
  }
  assert {
    condition     = !local.collect_data_safe
    error_message = "A look-up without an answer must not stop the plan."
  }
}
