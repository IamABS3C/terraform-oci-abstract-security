# Look-ups that let the stack choose for itself. Nothing here writes.

# https://registry.terraform.io/providers/oracle/oci/latest/docs/data-sources/identity_region_subscriptions
data "oci_identity_region_subscriptions" "this" {
  tenancy_id = var.tenancy_ocid
}

# Read only on "auto": choose "off" when this look-up is refused.
# https://registry.terraform.io/providers/oracle/oci/latest/docs/data-sources/cloud_guard_cloud_guard_configuration
data "oci_cloud_guard_cloud_guard_configuration" "this" {
  count          = var.cloud_guard == "auto" ? 1 : 0
  compartment_id = var.tenancy_ocid
}

# https://registry.terraform.io/providers/oracle/oci/latest/docs/data-sources/data_safe_data_safe_configuration
data "oci_data_safe_data_safe_configuration" "this" {
  count          = var.data_safe == "auto" ? 1 : 0
  compartment_id = var.tenancy_ocid
}

locals {
  cloud_guard_found = try(data.oci_cloud_guard_cloud_guard_configuration.this[0].status, "") == "ENABLED"
  data_safe_found   = try(data.oci_data_safe_data_safe_configuration.this[0].is_enabled, false)

  collect_cloud_guard = var.cloud_guard == "enable" || local.cloud_guard_found
  collect_data_safe   = var.data_safe == "on" || local.data_safe_found

  # The kinds of service log each choice switches on. Streaming adds the firewall traffic log by itself.
  recommended = ["network_flows", "bucket_writes", "vault", "waf", "network_firewall", "load_balancer", "api_gateway", "kubernetes_api", "vpn"]
  everything  = concat(local.recommended, ["bucket_reads", "functions", "dns_queries"])
  chosen = compact([
    var.log_network_flows ? "network_flows" : "", var.log_bucket_writes ? "bucket_writes" : "", var.log_bucket_reads ? "bucket_reads" : "",
    var.log_vault ? "vault" : "", var.log_waf ? "waf" : "", var.log_network_firewall ? "network_firewall" : "",
    var.log_load_balancer ? "load_balancer" : "", var.log_api_gateway ? "api_gateway" : "", var.log_functions ? "functions" : "",
    var.log_dns_queries ? "dns_queries" : "", var.log_kubernetes_api ? "kubernetes_api" : "", var.log_vpn ? "vpn" : "",
  ])
  kinds = var.log_types == "recommended" ? local.recommended : var.log_types == "everything" ? local.everything : local.chosen

  log_compartments = distinct(compact(concat(
    var.log_coverage == "tenancy" ? [var.tenancy_ocid] : contains(["compartment", "compartment_tree"], var.log_coverage) ? [coalesce(var.log_compartment_ocid, var.compartment_ocid)] : [],
    [for c in split(",", var.more_log_compartments_csv) : trimspace(c)],
  )))

  # What was found, by kind, from the names the tenancy module gives its logs.
  kind_labels = {
    flow    = "Network flow logs", bucket-write = "Bucket writes", bucket-read = "Bucket reads", bulk-vault = "Vault key use",
    bulk-lb = "Load balancer", bulk-waf = "WAF", bulk-nfw = "Network Firewall", bulk-apigw = "API Gateway",
    bulk-fn = "Functions", bulk-dns = "DNS queries", bulk-oke = "Kubernetes API", bulk-vpn = "Site-to-Site VPN"
  }
  log_kind_of = [for n in module.tenancy.service_logs_enabled : try(local.kind_labels[regex("^(flow|bucket-write|bucket-read|bulk-[a-z]+)-", n)[0]], "Listed by hand")]
}
