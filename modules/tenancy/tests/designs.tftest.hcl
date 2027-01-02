# Each documented design, planned against a mocked provider: no tenancy, no credentials.
#   terraform test        (Terraform 1.7 or later; the template itself runs on 1.5)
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

run "default_is_pull_only" {
  command = plan
  assert {
    condition     = length(oci_identity_policy.required) == 1 && length(oci_streaming_stream.abstract) == 0 && length(oci_sch_service_connector.abstract) == 0
    error_message = "The default must be one policy and no stream."
  }
  assert {
    condition     = length(local.policy_statements) == 9 && alltrue([for s in local.policy_statements : can(regex(" to (read|inspect) ", s))])
    error_message = "The default policy is nine statements, all read or inspect."
  }
  assert {
    condition     = length(oci_logging_log.service) == 2 && !anytrue([for k in keys(oci_logging_log.service) : strcontains(k, "oci-logs.")])
    error_message = "One VCN and one bucket give one flow log and one write log; OCI's own archive bucket is skipped."
  }
}

run "policy_per_source" {
  command = plan
  variables {
    policy_layout                      = "by_source"
    service_log_read_compartment_ocids = ["ocid1.compartment.oc1..aaaa"]
    allow_data_safe                    = false
  }
  assert {
    condition     = length(local.policies_by_source) == 6 && !contains(keys(local.policies_by_source), "AbstractSecurityDataSafe")
    error_message = "One policy per allowed source."
  }
  assert {
    condition     = alltrue([for s in local.policies_by_source["AbstractSecurityServiceLogs"] : endswith(s, "in compartment id ocid1.compartment.oc1..aaaa")]) && endswith(local.policies_by_source["AbstractSecurityAudit"][0], "in tenancy")
    error_message = "Only the service log statements are limited to the compartment."
  }
  assert {
    condition     = alltrue([for p in ["AbstractSecurityAudit", "AbstractSecurityServiceLogs"] : anytrue([for s in local.policies_by_source[p] : strcontains(s, "read log-content")])])
    error_message = "Audit and service logs must each hold read log-content, so either policy can be removed."
  }
}

run "busy_network" {
  command = plan
  variables {
    enable_streaming         = true
    bulk_flow_logs_to_stream = true
    connector_filter         = "data.action = 'REJECT'"
  }
  assert {
    condition     = length(local.stream_logs) == 1 && length(oci_sch_service_connector.abstract) == 1
    error_message = "The flow log goes to the stream and the bucket log stays pulled."
  }
  assert {
    condition     = output.service_log_groups == "abstract-security"
    error_message = "With a stream, the form must list the pulled group only."
  }
}

run "stream_without_a_log_is_refused" {
  command = plan
  variables {
    enable_streaming = true
  }
  expect_failures = [oci_sch_service_connector.abstract]
}

run "two_streams" {
  command = plan
  variables {
    enable_streaming         = true
    bulk_flow_logs_to_stream = true
    extra_streams            = { firewall = { partitions = 2, retention_hours = 72 } }
    service_logs             = { "nfw-traffic" = { service = "ocinetworkfirewall", resource = "ocid1.networkfirewall.oc1.iad.aaaa", category = "trafficlog", log_group = "firewall" } }
  }
  assert {
    condition     = oci_streaming_stream.extra["firewall"].partitions == 2 && length(oci_sch_service_connector.extra) == 1
    error_message = "An extra stream has its own partitions and connector."
  }
}

run "second_region_writes_no_identity" {
  command = plan
  variables {
    region                      = "us-phoenix-1"
    create_iam                  = false
    create_compartment_policies = false
  }
  assert {
    condition     = length(oci_identity_user.abstract) + length(oci_identity_group.abstract) + length(oci_identity_policy.required) == 0
    error_message = "Later regions must not touch identity."
  }
}

run "short_listing_deletes_nothing" {
  command = apply # the log group is new here, so its listing is only known at apply; the provider is mocked
  override_data {
    target = data.oci_logging_logs.pull
    values = { logs = [{ display_name = "bucket-write-payroll" }] }
  }
  expect_failures = [terraform_data.bulk_listing_guard]
}

run "one_log_group_per_service" {
  command = plan
  variables {
    log_group_layout = "by_service"
    bulk_vault_logs  = true
  }
  override_data {
    target = data.oci_logging_logs.by_service
    values = { logs = [] }
  }
  override_data {
    target = data.oci_kms_vaults.bulk
    values = { vaults = [] }
  }
  assert {
    condition     = join(",", output.pulled_log_groups) == "abstract-security,abstract-security-network-flows,abstract-security-object-storage,abstract-security-vault"
    error_message = "One group per kind that is switched on, found or not."
  }
}

run "a_short_listing_stops_the_plan_in_a_service_group" {
  command = apply
  variables { log_group_layout = "by_service" }
  override_data {
    target = data.oci_logging_logs.by_service
    values = { logs = [{ display_name = "bucket-write-vanished" }] }
  }
  expect_failures = [terraform_data.bulk_listing_guard_service]
}

run "a_resource_logged_elsewhere_is_left_alone" {
  command = plan
  override_data {
    target = data.oci_logging_log_groups.all
    values = { log_groups = [
      { id = "ocid1.loggroup.oc1.iad.lz", display_name = "landing-zone-flow-logs", compartment_id = "ocid1.compartment.oc1..net" },
      { id = "ocid1.loggroup.oc1.iad.ours", display_name = "abstract-security", compartment_id = "ocid1.compartment.oc1..aaaa" },
    ] }
  }
  override_data {
    target = data.oci_logging_logs.other
    values = { logs = [{ display_name = "prod-flow", is_enabled = false, configuration = [{ source = [{ service = "flowlogs", resource = "ocid1.vcn.oc1.iad.aaaaaaexample1", category = "vcn" }] }] }] }
  }
  assert {
    condition     = join(",", keys(oci_logging_log.service)) == "bucket-write-finance"
    error_message = "The VCN has a flow log already, so only the bucket gets one."
  }
  assert {
    condition     = output.service_logs_skipped == { "flow-prod-ample1" = "landing-zone-flow-logs/prod-flow (switched off)" }
    error_message = "What was left out, and where it is, must be reported."
  }
  assert {
    condition     = length(data.oci_logging_logs.other) == 1
    error_message = "This stack's own log group must not count, or its own logs would be deleted."
  }
}

run "a_stream_group_elsewhere_is_not_pulled" {
  command = plan
  variables {
    enable_streaming       = true
    bulk_bucket_write_logs = true
    service_logs = {
      busy = { service = "objectstorage", resource = "busy", category = "read", log_group = "stream" }
    }
  }
  override_data {
    target = data.oci_logging_log_groups.all
    values = { log_groups = [
      { id = "ocid1.loggroup.oc1.iad.a", display_name = "abstract-security-stream", compartment_id = "ocid1.compartment.oc1..old" },
      { id = "ocid1.loggroup.oc1.iad.b", display_name = "abstract-security", compartment_id = "ocid1.compartment.oc1..old" },
    ] }
  }
  override_data {
    target = data.oci_logging_logs.other
    values = { logs = [{ display_name = "prod-flow", is_enabled = true, configuration = [{ source = [{ service = "flowlogs", resource = "ocid1.vcn.oc1.iad.aaaaaaexample1", category = "vcn" }] }] }] }
  }
  expect_failures = [check.logs_in_another_stream_group]
  assert {
    condition     = output.service_log_groups == "abstract-security"
    error_message = "A group with the stream group's name must never be pulled, and no name may be listed twice."
  }
}

run "a_vcn_whose_subnets_are_all_logged_is_left_alone" {
  command = plan
  override_data {
    target = data.oci_core_subnets.bulk
    values = { subnets = [{ id = "ocid1.subnet.oc1.iad.s1", vcn_id = "ocid1.vcn.oc1.iad.aaaaaaexample1", state = "AVAILABLE" }] }
  }
  override_data {
    target = data.oci_logging_log_groups.all
    values = { log_groups = [{ id = "ocid1.loggroup.oc1.iad.lz", display_name = "lz-flow-logs-group", compartment_id = "ocid1.compartment.oc1..net" }] }
  }
  override_data {
    target = data.oci_logging_logs.other
    values = { logs = [{ display_name = "web-subnet", is_enabled = true, configuration = [{ source = [{ service = "flowlogs", resource = "ocid1.subnet.oc1.iad.s1", category = "subnet" }] }] }] }
  }
  assert {
    condition     = join(",", keys(oci_logging_log.service)) == "bucket-write-finance"
    error_message = "Every subnet is logged, so a VCN log would store each connection twice."
  }
}

run "a_vcn_with_one_subnet_not_logged_gets_its_log" {
  command = plan
  override_data {
    target = data.oci_core_subnets.bulk
    values = { subnets = [
      { id = "ocid1.subnet.oc1.iad.s1", vcn_id = "ocid1.vcn.oc1.iad.aaaaaaexample1", state = "AVAILABLE" },
      { id = "ocid1.subnet.oc1.iad.s2", vcn_id = "ocid1.vcn.oc1.iad.aaaaaaexample1", state = "AVAILABLE" },
    ] }
  }
  override_data {
    target = data.oci_logging_log_groups.all
    values = { log_groups = [{ id = "ocid1.loggroup.oc1.iad.lz", display_name = "lz-flow-logs-group", compartment_id = "ocid1.compartment.oc1..net" }] }
  }
  override_data {
    target = data.oci_logging_logs.other
    values = { logs = [{ display_name = "web-subnet", is_enabled = true, configuration = [{ source = [{ service = "flowlogs", resource = "ocid1.subnet.oc1.iad.s1", category = "subnet" }] }] }] }
  }
  assert {
    condition     = contains(keys(oci_logging_log.service), "flow-prod-ample1")
    error_message = "One subnet has no log, so the VCN needs one."
  }
}

run "a_subnet_in_a_compartment_that_is_not_covered_counts" {
  command = plan
  override_data {
    target = data.oci_identity_compartments.tree
    values = { compartments = [{ id = "ocid1.compartment.oc1..app", name = "app", state = "ACTIVE", compartment_id = "ocid1.tenancy.oc1..aaaa" }] }
  }
  override_data {
    target = data.oci_logging_log_groups.all
    values = { log_groups = [{ id = "ocid1.loggroup.oc1.iad.lz", display_name = "lz-flow-logs-group", compartment_id = "ocid1.compartment.oc1..net" }] }
  }
  override_data {
    target = data.oci_logging_logs.other
    values = { logs = [{ display_name = "web-subnet", is_enabled = true, configuration = [{ source = [{ service = "flowlogs", resource = "ocid1.subnet.oc1.iad.s1", category = "subnet" }] }] }] }
  }
  override_data {
    target = data.oci_core_subnets.bulk
    values = { subnets = [{ id = "ocid1.subnet.oc1.iad.s1", vcn_id = "ocid1.vcn.oc1.iad.aaaaaaexample1", state = "AVAILABLE" }] }
  }
  assert {
    condition     = contains(keys(data.oci_core_subnets.bulk), "ocid1.compartment.oc1..app")
    error_message = "A subnet can be in another compartment than its VCN, so every compartment is asked."
  }
}

run "no_subnet_log_means_no_subnet_listing" {
  command = plan
  assert {
    condition     = length(data.oci_core_subnets.bulk) == 0
    error_message = "Without a flow log on a subnet the listing changes nothing, so it must not be asked for."
  }
}

run "a_branch_can_be_left_out" {
  command = plan
  variables {
    bulk_log_compartment_ocids      = ["ocid1.tenancy.oc1..aaaa"]
    bulk_include_child_compartments = true
    bulk_skip_compartments_csv      = "ocid1.compartment.oc1..dev, ocid1.compartment.oc1..typo"
  }
  override_data {
    target = data.oci_core_vcns.bulk
    values = { virtual_networks = [] }
  }
  override_data {
    target = data.oci_objectstorage_bucket_summaries.bulk
    values = { bucket_summaries = [] }
  }
  override_data {
    target = data.oci_identity_compartments.tree
    values = { compartments = [
      { id = "ocid1.compartment.oc1..prod", name = "prod", state = "ACTIVE", compartment_id = "ocid1.tenancy.oc1..aaaa" },
      { id = "ocid1.compartment.oc1..net", name = "net", state = "ACTIVE", compartment_id = "ocid1.compartment.oc1..prod" },
      { id = "ocid1.compartment.oc1..dev", name = "dev", state = "ACTIVE", compartment_id = "ocid1.tenancy.oc1..aaaa" },
      { id = "ocid1.compartment.oc1..devnet", name = "net", state = "ACTIVE", compartment_id = "ocid1.compartment.oc1..dev" },
      { id = "ocid1.compartment.oc1..old", name = "old", state = "DELETED", compartment_id = "ocid1.tenancy.oc1..aaaa" },
    ] }
  }
  assert {
    condition     = join("|", output.compartments_covered) == "(root compartment)|prod|prod/net"
    error_message = "The branch and everything below it is left out."
  }
  assert {
    condition     = contains(output.compartments_left_out, "dev/net") && join("|", output.compartments_not_found) == "ocid1.compartment.oc1..typo"
    error_message = "What was left out and what does not exist are both named."
  }
}

run "a_log_named_in_json_is_not_made_twice" {
  command = plan
  variables {
    service_logs_json = "{\"mine\":{\"service\":\"objectstorage\",\"resource\":\"finance\",\"category\":\"write\"}}"
  }
  assert {
    condition     = contains(keys(oci_logging_log.service), "mine") && !contains(keys(oci_logging_log.service), "bucket-write-finance")
    error_message = "OCI allows one log per service, resource and category: the named one must replace the one found in bulk."
  }
}

run "json_entries_may_differ_in_shape" {
  command = plan
  variables {
    service_logs_json = "{\"a\":{\"service\":\"flowlogs\",\"resource\":\"r1\",\"category\":\"subnet\",\"parameters\":{\"capture_filter\":\"c\"}},\"b\":{\"service\":\"functions\",\"resource\":\"r2\",\"category\":\"invoke\"}}"
  }
  assert {
    condition     = contains(keys(oci_logging_log.service), "a") && contains(keys(oci_logging_log.service), "b")
    error_message = "Entries with and without parameters must plan together."
  }
}

run "a_group_name_with_a_space_is_quoted" {
  command = plan
  variables {
    group_name = "Security Readers"
  }
  assert {
    condition     = alltrue([for s in local.policy_statements : startswith(s, "Allow group 'Security Readers' to ")])
    error_message = "A group name with a space must be quoted in every statement."
  }
}

run "anything_but_a_public_key_is_refused_before_the_key_is_planned" {
  command = plan
  variables { api_public_key_pem = "-----BEGIN SOMETHING ELSE-----" }
  expect_failures = [oci_identity_user.abstract]
}

run "a_log_for_a_stream_that_is_off_is_refused_in_words" {
  command = plan
  variables {
    service_logs = { busy = { service = "objectstorage", resource = "busy", category = "read", log_group = "stream" } }
  }
  expect_failures = [oci_logging_log.service, check.streamed_logs_need_streaming]
}

run "flow_logs_for_a_stream_that_is_off_are_refused_in_words" {
  command = plan
  variables { bulk_flow_logs_to_stream = true }
  expect_failures = [oci_logging_log.service, check.streamed_logs_need_streaming]
}

run "json_without_a_resource_is_refused" {
  command = plan
  variables { service_logs_json = "{\"files\":{\"service\":\"filestorage\",\"category\":\"nfslogs\"}}" }
  expect_failures = [var.service_logs_json]
}

run "a_json_list_is_refused" {
  command = plan
  variables { service_logs_json = "[1]" }
  expect_failures = [var.service_logs_json]
}

run "a_named_log_that_exists_elsewhere_is_warned_about" {
  command = plan
  variables { service_logs_json = "{\"mine\":{\"service\":\"objectstorage\",\"resource\":\"finance\",\"category\":\"write\"}}" }
  override_data {
    target = data.oci_logging_log_groups.all
    values = { log_groups = [{ id = "ocid1.loggroup.oc1.iad.lz", display_name = "landing-zone", compartment_id = "ocid1.compartment.oc1..net" }] }
  }
  override_data {
    target = data.oci_logging_logs.other
    values = { logs = [{ display_name = "finance", is_enabled = true, configuration = [{ source = [{ service = "objectstorage", resource = "finance", category = "write" }] }] }] }
  }
  expect_failures = [check.named_logs_exist_elsewhere]
}

run "a_stream_in_the_root_compartment_is_warned_about" {
  command = plan
  variables {
    compartment_ocid         = "ocid1.tenancy.oc1..aaaa"
    enable_streaming         = true
    bulk_flow_logs_to_stream = true
  }
  override_data {
    target = data.oci_logging_log_group.pull
    values = { compartment_id = "ocid1.tenancy.oc1..aaaa" }
  }
  expect_failures = [check.stream_compartment_is_not_the_root]
}

run "no_defined_tags_means_null" {
  command = plan
  assert {
    condition     = local.defined_tags == null
    error_message = "An empty map would take away tags that OCI or somebody else added."
  }
}

run "defined_tags_from_both_fields_reach_everything" {
  command = plan
  variables {
    defined_tags             = { "Operations.Team" = "security, EU" }
    defined_tags_text        = "Finance.CostCenter=42, Finance.Note=a=b"
    enable_streaming         = true
    bulk_flow_logs_to_stream = true
    enable_vss_scanning      = true
    log_group_layout         = "by_service"
    policy_layout            = "by_source"
    extra_streams            = { firewall = {} }
    service_logs             = { "nfw-traffic" = { service = "ocinetworkfirewall", resource = "ocid1.networkfirewall.oc1.iad.aaaa", category = "trafficlog", log_group = "firewall" } }
  }
  assert {
    condition     = jsonencode(local.defined_tags) == jsonencode({ "Operations.Team" = "security, EU", "Finance.CostCenter" = "42", "Finance.Note" = "a=b" })
    error_message = "Both fields are used together."
  }
  assert {
    condition = alltrue([for x in concat(
      oci_identity_group.abstract[*].defined_tags, oci_identity_user.abstract[*].defined_tags, [for p in oci_identity_policy.by_source : p.defined_tags],
      oci_identity_policy.streaming[*].defined_tags, oci_identity_policy.connector_hub[*].defined_tags, [for p in oci_identity_policy.connector_hub_extra : p.defined_tags],
      oci_identity_policy.vss_service[*].defined_tags, [oci_logging_log_group.pull.defined_tags], [for g in oci_logging_log_group.by_service : g.defined_tags],
      oci_logging_log_group.stream[*].defined_tags, [for g in oci_logging_log_group.extra : g.defined_tags], [for l in oci_logging_log.service : l.defined_tags],
      oci_streaming_stream.abstract[*].defined_tags, [for s in oci_streaming_stream.extra : s.defined_tags], oci_sch_service_connector.abstract[*].defined_tags,
      [for c in oci_sch_service_connector.extra : c.defined_tags], oci_vulnerability_scanning_host_scan_recipe.abstract[*].defined_tags,
      oci_vulnerability_scanning_host_scan_target.abstract[*].defined_tags,
    ) : jsonencode(x) == jsonencode(local.defined_tags)])
    error_message = "Everything that can carry a defined tag gets them."
  }
}
