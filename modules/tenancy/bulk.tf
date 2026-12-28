# Bulk service logs beyond VCN flow logs and buckets. Every switch is off by default. Each one lists
# a resource type in the bulk compartments and turns on its security-relevant log. Names carry a
# reserved "bulk-" prefix so the listing guard in logging.tf can recognise them.
# Service, category and resource-type ids are the Logging API's own values (ListServices).

locals {
  bulk_selected = distinct(compact(concat(var.bulk_log_compartment_ocids,
  [for c in split(",", var.bulk_log_compartments_csv) : trimspace(c)])))

  # Child compartments: OCI allows six levels below the root, so six passes reach every one.
  # ManagedCompartmentForPaaS belongs to Oracle; its resources are not the customer's to log.
  tenancy_compartments = [
    for c in try(coalesce(data.oci_identity_compartments.tree[0].compartments, []), []) : c
    if c.state == "ACTIVE" && c.name != "ManagedCompartmentForPaaS"
  ]
  all_compartments = var.bulk_include_child_compartments ? local.tenancy_compartments : []
  bulk_l1          = [for c in local.all_compartments : c.id if contains(local.bulk_selected, c.compartment_id)]
  bulk_l2          = [for c in local.all_compartments : c.id if contains(local.bulk_l1, c.compartment_id)]
  bulk_l3          = [for c in local.all_compartments : c.id if contains(local.bulk_l2, c.compartment_id)]
  bulk_l4          = [for c in local.all_compartments : c.id if contains(local.bulk_l3, c.compartment_id)]
  bulk_l5          = [for c in local.all_compartments : c.id if contains(local.bulk_l4, c.compartment_id)]
  bulk_l6          = [for c in local.all_compartments : c.id if contains(local.bulk_l5, c.compartment_id)]

  # The same six passes for what is left out.
  skip_l0 = distinct(compact([for c in split(",", var.bulk_skip_compartments_csv) : trimspace(c)]))
  skip_l1 = [for c in local.tenancy_compartments : c.id if contains(local.skip_l0, c.compartment_id)]
  skip_l2 = [for c in local.tenancy_compartments : c.id if contains(local.skip_l1, c.compartment_id)]
  skip_l3 = [for c in local.tenancy_compartments : c.id if contains(local.skip_l2, c.compartment_id)]
  skip_l4 = [for c in local.tenancy_compartments : c.id if contains(local.skip_l3, c.compartment_id)]
  skip_l5 = [for c in local.tenancy_compartments : c.id if contains(local.skip_l4, c.compartment_id)]
  skipped = concat(local.skip_l0, local.skip_l1, local.skip_l2, local.skip_l3, local.skip_l4, local.skip_l5)

  bulk_compartments = [for c in distinct(concat(local.bulk_selected,
  local.bulk_l1, local.bulk_l2, local.bulk_l3, local.bulk_l4, local.bulk_l5, local.bulk_l6)) : c if !contains(local.skipped, c)]

  # Full paths, so two compartments with the same name can be told apart.
  path_l1           = { for c in local.tenancy_compartments : c.id => c.name if c.compartment_id == var.tenancy_ocid }
  path_l2           = { for c in local.tenancy_compartments : c.id => "${local.path_l1[c.compartment_id]}/${c.name}" if contains(keys(local.path_l1), c.compartment_id) }
  path_l3           = { for c in local.tenancy_compartments : c.id => "${local.path_l2[c.compartment_id]}/${c.name}" if contains(keys(local.path_l2), c.compartment_id) }
  path_l4           = { for c in local.tenancy_compartments : c.id => "${local.path_l3[c.compartment_id]}/${c.name}" if contains(keys(local.path_l3), c.compartment_id) }
  path_l5           = { for c in local.tenancy_compartments : c.id => "${local.path_l4[c.compartment_id]}/${c.name}" if contains(keys(local.path_l4), c.compartment_id) }
  path_l6           = { for c in local.tenancy_compartments : c.id => "${local.path_l5[c.compartment_id]}/${c.name}" if contains(keys(local.path_l5), c.compartment_id) }
  compartment_paths = merge({ (var.tenancy_ocid) = "(root compartment)" }, local.path_l1, local.path_l2, local.path_l3, local.path_l4, local.path_l5, local.path_l6)

  bulk_gone = ["DELETED", "DELETING", "TERMINATED", "TERMINATING", "PENDING_DELETION", "SCHEDULING_DELETION"]

  # One row per resource found: kind (log name), name, id, compartment, state.
  bulk_found = concat(
    flatten([for c, d in data.oci_kms_vaults.bulk : [for r in coalesce(d.vaults, []) :
    { kind = "vault", name = r.display_name, id = r.id, compartment_id = c, state = r.state }]]),
    flatten([for c, d in data.oci_load_balancer_load_balancers.bulk : [for r in coalesce(d.load_balancers, []) :
    { kind = "lb", name = r.display_name, id = r.id, compartment_id = c, state = r.state }]]),
    flatten([for c, d in data.oci_waf_web_app_firewalls.bulk : [for r in try(d.web_app_firewall_collection[0].items, []) :
    { kind = "waf", name = r.display_name, id = r.id, compartment_id = c, state = r.state }]]),
    flatten([for c, d in data.oci_network_firewall_network_firewalls.bulk : [for r in try(d.network_firewall_collection[0].items, []) :
    { kind = "nfw", name = r.display_name, id = r.id, compartment_id = c, state = r.state }]]),
    flatten([for c, d in data.oci_apigateway_deployments.bulk : [for r in coalesce(d.deployment_collection, []) :
    { kind = "apigw", name = r.display_name, id = r.id, compartment_id = c, state = r.state }]]),
    flatten([for c, d in data.oci_functions_applications.bulk : [for r in coalesce(d.applications, []) :
    { kind = "fn", name = r.display_name, id = r.id, compartment_id = c, state = r.state }]]),
    flatten([for c, d in data.oci_dns_resolvers.bulk : [for r in coalesce(d.resolvers, []) :
    { kind = "dns", name = r.display_name, id = r.id, compartment_id = c, state = r.state }]]),
    flatten([for c, d in data.oci_containerengine_clusters.bulk : [for r in coalesce(d.clusters, []) :
    { kind = "oke", name = r.name, id = r.id, compartment_id = c, state = r.state }]]),
    flatten([for c, d in data.oci_core_ipsec_connections.bulk : [for r in coalesce(d.connections, []) :
    { kind = "vpn", name = r.display_name, id = r.id, compartment_id = c, state = r.state }]]),
  )

  # Which logs each kind gets. Firewall traffic is too busy to pull, so it is only switched on when
  # there is a stream to carry it.
  bulk_kinds = {
    vault = { service = "keymanagementservice", logs = { crypto = "cryptooperations" } }
    lb    = { service = "loadbalancer", logs = { access = "access", error = "error" } }
    waf   = { service = "waf", logs = { all = "all" } }
    nfw   = { service = "ocinetworkfirewall", logs = merge({ threat = "threatlog", url = "url_log" }, var.enable_streaming ? { traffic = "trafficlog" } : {}) }
    apigw = { service = "apigateway", logs = { access = "access", execution = "execution" } }
    fn    = { service = "functions", logs = { invoke = "invoke" } }
    dns   = { service = "dns", logs = { query = "private_resolver_query_response" } }
    oke   = { service = "oke-k8s-cp-prod", logs = { api = "kube-apiserver" } }
    vpn   = { service = "oci_c3_vpn", logs = { tunnel = "read" } }
  }

  # Named after the OCID, not the display name: a renamed resource keeps its log.
  bulk_extra = merge([
    for r in local.bulk_found : {
      for short, category in local.bulk_kinds[r.kind].logs :
      "bulk-${r.kind}-${short}-${substr(r.id, -12, -1)}" => {
        service   = local.bulk_kinds[r.kind].service, resource = r.id, category = category, compartment_id = r.compartment_id
        log_group = category == "trafficlog" ? "stream" : "pull", parameters = null, retention_days = null
      }
    } if !contains(local.bulk_gone, r.state)
  ]...)
}

# https://registry.terraform.io/providers/oracle/oci/latest/docs/data-sources/identity_compartments
data "oci_identity_compartments" "tree" {
  count                     = var.bulk_include_child_compartments || (var.bulk_skip_logged_resources && local.bulk_on) ? 1 : 0
  compartment_id            = var.tenancy_ocid
  compartment_id_in_subtree = true
  access_level              = "ANY"
}

data "oci_kms_vaults" "bulk" {
  for_each       = var.bulk_vault_logs ? toset(local.bulk_compartments) : toset([])
  compartment_id = each.value
}

data "oci_load_balancer_load_balancers" "bulk" {
  for_each       = var.bulk_load_balancer_logs ? toset(local.bulk_compartments) : toset([])
  compartment_id = each.value
}

data "oci_waf_web_app_firewalls" "bulk" {
  for_each       = var.bulk_waf_logs ? toset(local.bulk_compartments) : toset([])
  compartment_id = each.value
}

data "oci_network_firewall_network_firewalls" "bulk" {
  for_each       = var.bulk_network_firewall_logs ? toset(local.bulk_compartments) : toset([])
  compartment_id = each.value
}

data "oci_apigateway_deployments" "bulk" {
  for_each       = var.bulk_api_gateway_logs ? toset(local.bulk_compartments) : toset([])
  compartment_id = each.value
}

data "oci_functions_applications" "bulk" {
  for_each       = var.bulk_functions_logs ? toset(local.bulk_compartments) : toset([])
  compartment_id = each.value
}

data "oci_dns_resolvers" "bulk" {
  for_each       = var.bulk_dns_resolver_logs ? toset(local.bulk_compartments) : toset([])
  compartment_id = each.value
  scope          = "PRIVATE"
}

data "oci_containerengine_clusters" "bulk" {
  for_each       = var.bulk_oke_api_logs ? toset(local.bulk_compartments) : toset([])
  compartment_id = each.value
}

data "oci_core_ipsec_connections" "bulk" {
  for_each       = var.bulk_vpn_logs ? toset(local.bulk_compartments) : toset([])
  compartment_id = each.value
}

# Service limits: 500 logs and 100 log groups per region by default (Logging service limits).
check "log_count_within_default_limit" {
  assert {
    condition     = length(local.all_logs) <= 500
    error_message = "This stack would hold ${length(local.all_logs)} logs. The default limit is 500 per region: ask Oracle for a higher limit first, or cover fewer compartments."
  }
}
