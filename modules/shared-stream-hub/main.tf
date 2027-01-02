# Hub of the organization pattern: one stream that connectors in OTHER tenancies write to.
# Only for busy service logs. Audit stays pulled, one Abstract configuration per tenancy.
#
# Cross-tenancy access needs a pair: Endorse in the tenancy the request comes from (spoke) and Admit
# here. Policies with Define, Endorse or Admit only work in the root compartment.
# https://docs.oracle.com/en/learn/cross-tenency-ch-stream

data "oci_identity_region_subscriptions" "this" {
  tenancy_id = var.tenancy_ocid
}

locals {
  home_region    = one([for r in data.oci_identity_region_subscriptions.this.region_subscriptions : r.region_name if r.is_home_region])
  compartment_id = var.compartment_ocid != "" ? var.compartment_ocid : var.tenancy_ocid
  scope          = local.compartment_id == var.tenancy_ocid ? "tenancy" : "compartment id ${local.compartment_id}"
  tags           = merge({ "abstract-security" = "shared-stream" }, var.freeform_tags)
  # null, never {}: with nothing asked for, a plan leaves the defined tags that OCI or somebody else put there alone.
  defined_tags_all = merge(
    { for p in compact([for x in split(",", var.defined_tags_text) : trimspace(x)]) : trimspace(split("=", p)[0]) => trimspace(join("=", slice(split("=", p), 1, length(split("=", p))))) },
    var.defined_tags,
  )
  defined_tags = length(local.defined_tags_all) == 0 ? null : local.defined_tags_all
  # OCI adds these two by itself in most tenancies. Without this, every plan of a stack with defined tags would offer to take them away.
  oracle_tags = length(local.defined_tags_all) == 0 ? null : ["Oracle-Tags.CreatedBy", "Oracle-Tags.CreatedOn"]
  sources = merge(var.source_tenancies, {
    for k, v in jsondecode(var.source_tenancies_json != "" ? var.source_tenancies_json : "{}") : k => {
      tenancy_ocid = try(coalesce(v.tenancy_ocid), ""), connector_compartment_ocid = try(coalesce(v.connector_compartment_ocid), "")
    }
  })
  bad_sources = [for k, v in local.sources : k if !(can(regex("^[A-Za-z][A-Za-z0-9]*$", k)) && startswith(v.tenancy_ocid, "ocid1.tenancy.") &&
  (v.connector_compartment_ocid == "" || can(regex("^ocid1\\.(compartment|tenancy)\\.", v.connector_compartment_ocid))))]

  # A group outside the Default domain is written '<domain>'/'<group>':
  # https://docs.oracle.com/en-us/iaas/Content/Identity/policysyntax/subject.htm
  typed_group = [for x in split("/", var.group_name) : trim(x, "' ")]
  domain      = length(local.typed_group) == 2 ? local.typed_group[0] : var.identity_domain_name
  group       = length(local.typed_group) == 2 ? local.typed_group[1] : var.group_name
  group_ref   = !contains(["", "Default"], local.domain) ? "'${local.domain}'/'${local.group}'" : can(regex("^[\\w.-]+$", local.group)) ? local.group : "'${local.group}'"
}

resource "oci_streaming_stream" "shared" {
  compartment_id     = local.compartment_id
  name               = var.stream_name
  partitions         = var.stream_partitions
  retention_in_hours = var.stream_retention_hours
  freeform_tags      = local.tags
  defined_tags       = local.defined_tags

  lifecycle {
    precondition {
      condition     = length(local.bad_sources) == 0
      error_message = "Check these source tenancies: ${join(", ", local.bad_sources)}. Each needs a short name of letters and digits that starts with a letter, a tenancy_ocid that starts with ocid1.tenancy., and, when given, a connector_compartment_ocid that starts with ocid1.compartment."
    }
  }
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
  defined_tags  = local.defined_tags
}

resource "oci_identity_policy" "reader" {
  count          = var.create_reader_policy ? 1 : 0
  provider       = oci.home
  compartment_id = local.compartment_id
  name           = "AbstractSecuritySharedStreamRead-${var.region}"
  description    = "Abstract Security: read messages from the shared stream"
  statements     = ["Allow group ${local.group_ref} to use stream-pull in ${local.scope} where target.stream.id='${oci_streaming_stream.shared.id}'"]
  freeform_tags  = local.tags
  defined_tags   = local.defined_tags
}
