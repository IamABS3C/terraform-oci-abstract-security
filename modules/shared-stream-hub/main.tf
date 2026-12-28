# Hub of the organization pattern: one stream that connectors in OTHER tenancies write to.
# Only for busy service logs. Audit stays pulled, one Abstract configuration per tenancy.
#
# Cross-tenancy access needs a pair: Endorse in the tenancy the request comes from (spoke) and Admit
# here. Policies with Define, Endorse or Admit only work in the root compartment.
# https://docs.oracle.com/en-us/iaas/Content/Identity/policieshow/iam-cross-domain.htm

data "oci_identity_region_subscriptions" "this" {
  tenancy_id = var.tenancy_ocid
}

locals {
  home_region    = one([for r in data.oci_identity_region_subscriptions.this.region_subscriptions : r.region_name if r.is_home_region])
  compartment_id = var.compartment_ocid != "" ? var.compartment_ocid : var.tenancy_ocid
  scope          = local.compartment_id == var.tenancy_ocid ? "tenancy" : "compartment id ${local.compartment_id}"
  tags           = merge({ "abstract-security" = "shared-stream" }, var.freeform_tags)
  sources = merge(var.source_tenancies, {
    for k, v in jsondecode(var.source_tenancies_json != "" ? var.source_tenancies_json : "{}") : k => {
      tenancy_ocid = v.tenancy_ocid, connector_compartment_ocid = try(v.connector_compartment_ocid, "")
    }
  })
}

resource "oci_streaming_stream" "shared" {
  compartment_id     = local.compartment_id
  name               = var.stream_name
  partitions         = var.stream_partitions
  retention_in_hours = var.stream_retention_hours
  freeform_tags      = local.tags
}

# One policy per spoke, so a tenancy can be let in or shut out on its own.
resource "oci_identity_policy" "admit" {
  for_each       = local.sources
  provider       = oci.home
  compartment_id = var.tenancy_ocid
  name           = "AbstractSecuritySharedStreamAdmit-${each.key}-${var.region}"
  description    = "Abstract Security: connectors in ${each.key} may write to the ${var.stream_name} stream"
  statements = [
    "Define tenancy ${each.key} as ${each.value.tenancy_ocid}",
    "Admit any-user of tenancy ${each.key} to use stream-push in ${local.scope} where all {request.principal.type='serviceconnector', target.stream.id='${oci_streaming_stream.shared.id}'${each.value.connector_compartment_ocid != "" ? ", request.principal.compartment.id='${each.value.connector_compartment_ocid}'" : ""}}",
  ]
  freeform_tags = local.tags
}

resource "oci_identity_policy" "reader" {
  count          = var.create_reader_policy ? 1 : 0
  provider       = oci.home
  compartment_id = local.compartment_id
  name           = "AbstractSecuritySharedStreamRead-${var.region}"
  description    = "Abstract Security: read messages from the shared stream"
  statements     = ["Allow group ${can(regex("^[\\w.-]+$", var.group_name)) ? var.group_name : "'${var.group_name}'"} to use stream-pull in ${local.scope} where target.stream.id='${oci_streaming_stream.shared.id}'"]
  freeform_tags  = local.tags
}
