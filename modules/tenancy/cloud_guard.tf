# OPTIONAL, default off. Enabling Cloud Guard is a tenancy-wide decision: it sets a reporting region
# that cannot be changed without disabling and re-enabling Cloud Guard. Pattern follows Oracle's own
# landing-zone module (oci-landing-zones/terraform-oci-modules-security, cloud-guard/).
#
# If Cloud Guard is ALREADY enabled (for example from the Console, which also creates a root target),
# leave enable_cloud_guard = false and attach the three recipes to the existing root target in the
# Console; only one target may exist per compartment, so creating a second one fails.
#
# Destroy: the provider does not disable Cloud Guard on destroy (its Delete returns nil;
# internal/service/cloud_guard/cloud_guard_cloud_guard_configuration_resource.go). Destroying the
# target removes the root target and its recipe attachments.

# https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/cloud_guard_cloud_guard_configuration
resource "oci_cloud_guard_cloud_guard_configuration" "this" {
  count    = var.enable_cloud_guard ? 1 : 0
  provider = oci.home

  compartment_id        = var.tenancy_ocid
  reporting_region      = local.cloud_guard_region
  status                = "ENABLED"
  self_manage_resources = false
}

# The three Oracle-managed detector recipes, looked up by display name.
# https://registry.terraform.io/providers/oracle/oci/latest/docs/data-sources/cloud_guard_detector_recipes
data "oci_cloud_guard_detector_recipes" "oracle" {
  for_each = var.enable_cloud_guard && var.cloud_guard_create_root_target ? toset([
    "OCI Configuration Detector Recipe",
    "OCI Activity Detector Recipe",
    "OCI Threat Detector Recipe",
  ]) : toset([])
  provider = oci.cloud_guard

  compartment_id = var.tenancy_ocid
  display_name   = each.key

  depends_on = [oci_cloud_guard_cloud_guard_configuration.this]
}

# Root compartment target with all three recipes.
# https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/cloud_guard_target
resource "oci_cloud_guard_target" "root" {
  count    = var.enable_cloud_guard && var.cloud_guard_create_root_target ? 1 : 0
  provider = oci.cloud_guard

  compartment_id       = var.tenancy_ocid
  display_name         = "root"
  target_resource_id   = var.tenancy_ocid
  target_resource_type = "COMPARTMENT"
  freeform_tags        = local.tags
  defined_tags         = local.defined_tags

  dynamic "target_detector_recipes" {
    for_each = data.oci_cloud_guard_detector_recipes.oracle
    content {
      detector_recipe_id = target_detector_recipes.value.detector_recipe_collection[0].items[0].id
    }
  }
}
