# Three templates, joined. Nothing is reimplemented here:
#   tenancy  the read-only group, user, policies, log groups, service logs, and the stream when asked for
#   connect  the API signing key and the configurations in Abstract
#   alarms   mail when collection stops
# discover.tf makes the choices.
module "tenancy" {
  source = "./modules/tenancy"

  tenancy_ocid        = var.tenancy_ocid
  region              = var.region
  config_file_profile = var.config_file_profile
  compartment_ocid    = var.compartment_ocid
  freeform_tags       = var.freeform_tags
  defined_tags        = var.defined_tags
  defined_tags_text   = var.defined_tags_text

  create_compartment_policies = var.create_compartment_policies

  create_iam           = var.identity == "create" || var.create_policies
  create_group         = var.identity == "create"
  create_user          = var.identity == "create"
  group_name           = local.group_name
  user_name            = var.user_name
  user_email           = var.user_email
  identity_domain_name = var.identity == "create" ? "" : local.identity_domain_name
  policy_layout        = var.policy_layout
  # Whoever does the Abstract side now: a key that was given once is in use, and dropping it here would delete it in OCI.
  api_public_key_pem = var.identity == "create" ? var.api_public_key_pem : ""

  log_group_layout                = var.log_group_layout
  log_retention_days              = var.log_retention_days
  service_logs_json               = var.more_service_logs_json
  bulk_log_compartments_csv       = join(",", local.log_compartments)
  bulk_include_child_compartments = contains(["compartment_tree", "tenancy"], var.log_coverage)
  bulk_skip_compartments_csv      = var.log_coverage == "none" ? "" : var.skip_compartments_csv
  bulk_vcn_flow_logs              = contains(local.kinds, "network_flows")
  bulk_flow_capture_filter_ocid   = var.flow_capture_filter_ocid
  bulk_flow_logs_to_stream        = var.stream_busy_logs
  bulk_bucket_write_logs          = contains(local.kinds, "bucket_writes")
  bulk_bucket_read_logs           = contains(local.kinds, "bucket_reads")
  bulk_vault_logs                 = contains(local.kinds, "vault")
  bulk_waf_logs                   = contains(local.kinds, "waf")
  bulk_network_firewall_logs      = contains(local.kinds, "network_firewall")
  bulk_load_balancer_logs         = contains(local.kinds, "load_balancer")
  bulk_api_gateway_logs           = contains(local.kinds, "api_gateway")
  bulk_functions_logs             = contains(local.kinds, "functions")
  bulk_dns_resolver_logs          = contains(local.kinds, "dns_queries")
  bulk_oke_api_logs               = contains(local.kinds, "kubernetes_api")
  bulk_vpn_logs                   = contains(local.kinds, "vpn")

  enable_streaming       = var.stream_busy_logs
  stream_partitions      = var.stream_partitions
  stream_retention_hours = var.stream_retention_hours
  connector_filter       = var.stream_filter

  enable_cloud_guard           = var.cloud_guard == "enable"
  enable_vss_scanning          = var.scan_hosts
  vss_scanned_compartment_ocid = var.scan_compartment_ocid
}

module "connect" {
  source = "./modules/connect"

  enabled      = var.abstract_setup == "automatic"
  tenancy_ocid = var.tenancy_ocid
  # The module checks the format. With connected nothing runs in it, and otherwise outputs.tf stops when no user was found.
  user_ocid           = var.identity == "create" ? module.tenancy.user_ocid : startswith(local.existing_user_ocid, "ocid1.user.") ? local.existing_user_ocid : "ocid1.user.not-found"
  home_region         = module.tenancy.home_region
  config_file_profile = var.config_file_profile
  oci_cli_auth        = var.oci_cli_auth

  abstract_account_id          = var.abstract_account_id
  abstract_api_key_source      = var.abstract_api_key_source
  abstract_api_key             = var.abstract_api_key
  abstract_api_key_secret_ocid = var.abstract_api_key_secret_ocid
  abstract_api_url             = var.abstract_api_url
  integration_id               = var.integration_id
  configuration_name           = var.configuration_name
  configuration_layout         = var.configuration_layout
  when_configuration_exists    = var.when_configuration_exists
  run_again                    = var.run_again

  collect_audit                  = true
  collect_service_logs           = true
  collect_cloud_guard            = local.collect_cloud_guard
  collect_vulnerability_scanning = var.collect_vulnerability_scanning || var.scan_hosts
  collect_data_safe              = local.collect_data_safe
  collect_bastion                = var.collect_bastion
  backfill_hours                 = var.backfill_hours

  # Blank reads every log group. With a stream the pulled groups are named, or streamed events would arrive twice.
  service_log_groups = join(",", local.pulled_group_list)
  stream_ocids       = var.stream_busy_logs ? module.tenancy.stream_ocids : ""
  # Never for this stack's own stream: its logs must not be pulled as well.
  stream_is_shared = var.stream_is_shared && !var.stream_busy_logs

  # The policies and the group membership must exist before Abstract validates.
  depends_on = [module.tenancy]
}

module "alarms" {
  source = "./modules/monitoring"

  enabled                    = var.create_alarms
  tenancy_ocid               = var.tenancy_ocid
  region                     = var.region
  config_file_profile        = var.config_file_profile
  compartment_ocid           = var.compartment_ocid
  freeform_tags              = var.freeform_tags
  defined_tags               = var.defined_tags
  defined_tags_text          = var.defined_tags_text
  alert_emails_csv           = var.alert_emails_csv
  alarm_service_logs_silent  = length(local.log_kind_of) > 0
  log_group_name             = var.log_group_layout == "by_service" ? "abstract-security*" : "abstract-security"
  watch_streaming            = var.stream_busy_logs
  stream_ocids               = var.stream_busy_logs ? module.tenancy.stream_ocids : ""
  stream_retention_hours     = var.stream_retention_hours
  watch_identity_changes     = var.create_alarms && var.watch_identity_changes
  watch_network_changes      = var.create_alarms && var.watch_network_changes
  watch_cloud_guard_problems = var.create_alarms && var.watch_cloud_guard_problems
}
