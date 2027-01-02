# Abstract Security - shared stream across tenancies (spoke).
# Provider: oracle/oci, https://registry.terraform.io/providers/oracle/oci/latest/docs
terraform {
  required_version = ">= 1.5.0"
  required_providers {
    oci = {
      source  = "oracle/oci"
      version = ">= 10.1.0, < 11.0.0"
    }
    time = {
      source  = "hashicorp/time"
      version = ">= 0.9.0, < 1.0.0"
    }
  }
}

provider "oci" {
  region              = var.region
  config_file_profile = var.config_file_profile
  ignore_defined_tags = local.oracle_tags
}

# IAM is written in the home region.
provider "oci" {
  alias               = "home"
  region              = local.home_region
  config_file_profile = var.config_file_profile
  ignore_defined_tags = local.oracle_tags
}
