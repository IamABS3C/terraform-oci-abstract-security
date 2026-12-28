# Abstract Security - quick start: the OCI side, the Abstract configurations and the alarms in one run.
# Resource Manager runs Terraform 1.5.x.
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

# Only for the read-only look-ups in discover.tf. The modules configure their own providers.
provider "oci" {
  region              = var.region
  config_file_profile = var.config_file_profile
}
