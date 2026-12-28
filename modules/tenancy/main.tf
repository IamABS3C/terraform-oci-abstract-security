# Shared lookups and names.

# https://registry.terraform.io/providers/oracle/oci/latest/docs/data-sources/identity_region_subscriptions
data "oci_identity_region_subscriptions" "this" {
  tenancy_id = var.tenancy_ocid
}

locals {
  detected_home_region = one([for r in data.oci_identity_region_subscriptions.this.region_subscriptions : r.region_name if r.is_home_region])
  home_region          = var.home_region != "" ? var.home_region : local.detected_home_region
  cloud_guard_region   = var.cloud_guard_reporting_region != "" ? var.cloud_guard_reporting_region : local.home_region

  # Customer-facing names. They match the Abstract Security OCI deployment guide.
  names = {
    group             = var.group_name
    user              = var.user_name
    policy_required   = "AbstractSecurityPolicy"
    policy_streaming  = "AbstractSecurityStreaming"
    policy_connector  = "AbstractSecurityConnectorHub-${var.region}"
    policy_vss        = "AbstractSecurityScanning"
    log_group_pull    = "abstract-security"
    log_group_stream  = "abstract-security-stream"
    stream            = "abstract-security"
    connector         = "abstract-security"
    vss_recipe_target = "abstract-security"
  }

  compartment_id        = var.compartment_ocid != "" ? var.compartment_ocid : var.tenancy_ocid
  stream_compartment_id = var.stream_compartment_ocid != "" ? var.stream_compartment_ocid : local.compartment_id
  vss_compartment_id    = var.vss_scanned_compartment_ocid != "" ? var.vss_scanned_compartment_ocid : local.compartment_id

  tags = merge({ "abstract-security" = "collector" }, var.freeform_tags)
}

check "home_region_is_home" {
  assert {
    condition     = var.home_region == "" || var.home_region == local.detected_home_region
    error_message = "home_region (${var.home_region}) is not the tenancy's home region (${coalesce(local.detected_home_region, "unknown")}). IAM changes must be made in the home region."
  }
}
