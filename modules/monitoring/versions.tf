# Abstract Security - OCI collection monitoring.
# Provider: oracle/oci, https://registry.terraform.io/providers/oracle/oci/latest/docs
terraform {
  required_version = ">= 1.5.0"
  required_providers {
    oci = {
      source  = "oracle/oci"
      version = ">= 10.1.0, < 11.0.0"
    }
  }
}

provider "oci" {
  region              = var.region
  config_file_profile = var.config_file_profile
  ignore_defined_tags = local.oracle_tags
}

# Identity events are only emitted in the tenancy's home region, so the rule and its topic go there.
provider "oci" {
  alias               = "home"
  region              = local.home_region
  config_file_profile = var.config_file_profile
  ignore_defined_tags = local.oracle_tags
}
