# Abstract Security - OCI collector setup.
# Provider: oracle/oci, https://registry.terraform.io/providers/oracle/oci/latest/docs
# Every resource argument in this module was checked against the 10.1.0 provider schema
# (`terraform providers schema -json`) and the registry page cited above each resource type.

terraform {
  # 1.5 for `check` blocks. Resource Manager runs Terraform 1.5.x:
  # https://docs.oracle.com/en-us/iaas/Content/ResourceManager/Reference/terraformversions.htm
  required_version = ">= 1.5.0"

  required_providers {
    oci = {
      source  = "oracle/oci"
      version = ">= 10.1.0, < 11.0.0"
    }
    # time_sleep only, for the Connector Hub wait in streaming.tf. Resource Manager fetches it
    # from the Terraform Registry.
    time = {
      source  = "hashicorp/time"
      version = ">= 0.9.0, < 1.0.0"
    }
  }
}

# Default provider: the region the log groups, stream, connector and scan recipe go in.
# Resource Manager authenticates for you; on the CLI, set config_file_profile (or the usual
# OCI environment variables / ~/.oci/config DEFAULT profile).
provider "oci" {
  region              = var.region
  config_file_profile = var.config_file_profile
  ignore_defined_tags = local.oracle_tags
}

# IAM writes (group, user, policies) must be made in the tenancy's home region.
provider "oci" {
  alias               = "home"
  region              = local.home_region
  config_file_profile = var.config_file_profile
  ignore_defined_tags = local.oracle_tags
}

# Cloud Guard makes every write in its reporting region.
provider "oci" {
  alias               = "cloud_guard"
  region              = local.cloud_guard_region
  config_file_profile = var.config_file_profile
  ignore_defined_tags = local.oracle_tags
}
