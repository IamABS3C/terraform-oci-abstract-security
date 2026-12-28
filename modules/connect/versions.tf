# Abstract Security - create the Abstract configuration for an OCI tenancy.
# No provider is configured: OCI is called by the OCI CLI inside abstract_connect.py, so that the
# private key never becomes a Terraform value and never reaches state.
terraform {
  required_version = ">= 1.5.0"
}
