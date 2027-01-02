# OPTIONAL, default off. Host scan recipe (Oracle's free OCI agent + port scan) and a target covering
# one compartment in this region. Hosts need the Vulnerability Scanning plugin of the Oracle Cloud
# Agent enabled. The service policy is in iam.tf (oci_identity_policy.vss_service).

# https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/vulnerability_scanning_host_scan_recipe
resource "oci_vulnerability_scanning_host_scan_recipe" "abstract" {
  count = var.enable_vss_scanning ? 1 : 0

  compartment_id = local.vss_compartment_id
  display_name   = local.names.vss_recipe_target
  freeform_tags  = local.tags
  defined_tags   = local.defined_tags

  port_settings {
    scan_level = var.vss_port_scan_level
  }

  agent_settings {
    scan_level = var.vss_agent_scan_level
    agent_configuration {
      vendor = "OCI"
    }
  }

  schedule {
    type        = var.vss_schedule
    day_of_week = var.vss_schedule == "WEEKLY" ? var.vss_day_of_week : null
  }
}

# https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/vulnerability_scanning_host_scan_target
resource "oci_vulnerability_scanning_host_scan_target" "abstract" {
  count = var.enable_vss_scanning ? 1 : 0

  compartment_id        = local.vss_compartment_id
  display_name          = local.names.vss_recipe_target
  description           = "Hosts scanned for Abstract Security"
  target_compartment_id = local.vss_compartment_id
  host_scan_recipe_id   = oci_vulnerability_scanning_host_scan_recipe.abstract[0].id
  freeform_tags         = local.tags
  defined_tags          = local.defined_tags

  depends_on = [oci_identity_policy.vss_service]
}
