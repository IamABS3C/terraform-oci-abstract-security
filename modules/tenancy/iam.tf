# Group, read-only service user and the policies Abstract Security needs.
# All IAM writes go to the home region (provider oci.home).
#
# Identity domains: oci_identity_group / oci_identity_user create the group and user in the
# tenancy's Default domain (or in classic IAM on a tenancy without domains). For another domain,
# create the group and user there yourself and set create_group = false, create_user = false and
# identity_domain_name = "<domain>"; this module then creates only the policies.

locals {
  # Policy subject. A group outside the Default domain must be domain-qualified. A name with a space needs quotes.
  group_ref = var.identity_domain_name != "" && var.identity_domain_name != "Default" ? "'${var.identity_domain_name}'/'${var.group_name}'" : can(regex("^[\\w.-]+$", var.group_name)) ? var.group_name : "'${var.group_name}'"

  # A yes or no, so that a failed check shows this and not the key.
  public_key_ok = var.api_public_key_pem == "" || (strcontains(var.api_public_key_pem, "BEGIN PUBLIC KEY") && !strcontains(var.api_public_key_pem, "PRIVATE KEY"))

  # Every read line the collector uses, grouped by source. Each line is read-only; a source the
  # tenancy does not use simply returns nothing. The order is the order in AbstractSecurityPolicy.
  log_content_scopes = length(var.service_log_read_compartment_ocids) == 0 ? ["tenancy"] : [
    for c in var.service_log_read_compartment_ocids : c == var.tenancy_ocid ? "tenancy" : "compartment id ${c}"
  ]
  policy_audit       = ["Allow group ${local.group_ref} to read audit-events in tenancy"]
  policy_log_content = [for s in local.log_content_scopes : "Allow group ${local.group_ref} to read log-content in ${s}"]
  policy_cloud_guard = ["Allow group ${local.group_ref} to read cloud-guard-family in tenancy"]
  policy_core = [
    "Allow group ${local.group_ref} to read compartments in tenancy",
    "Allow group ${local.group_ref} to inspect tenancies in tenancy",
  ]
  policy_log_groups = var.allow_service_log_discovery ? [for s in local.log_content_scopes : "Allow group ${local.group_ref} to read log-groups in ${s}"] : []
  policy_vss_read   = var.allow_vulnerability_scanning ? ["Allow group ${local.group_ref} to read vss-family in tenancy"] : []
  policy_data_safe  = var.allow_data_safe ? ["Allow group ${local.group_ref} to read data-safe-family in tenancy"] : []
  policy_bastion    = var.allow_bastion ? ["Allow group ${local.group_ref} to read bastion-family in tenancy"] : []

  # policy_layout = "single": everything in AbstractSecurityPolicy.
  policy_statements = concat(local.policy_audit, local.policy_log_content, local.policy_cloud_guard, local.policy_core,
  local.policy_log_groups, local.policy_vss_read, local.policy_data_safe, local.policy_bastion)

  # policy_layout = "by_source": the same statements, one policy per source, so a source can be
  # granted, reviewed or removed on its own. Audit and service logs are both searched, so each policy
  # carries read log-content; removing one must not stop the other.
  policies_by_source = { for name, statements in {
    AbstractSecurityCore                  = local.policy_core
    AbstractSecurityAudit                 = concat(local.policy_audit, local.policy_log_content)
    AbstractSecurityServiceLogs           = concat(local.policy_log_content, local.policy_log_groups)
    AbstractSecurityCloudGuard            = local.policy_cloud_guard
    AbstractSecurityVulnerabilityScanning = local.policy_vss_read
    AbstractSecurityDataSafe              = local.policy_data_safe
    AbstractSecurityBastion               = local.policy_bastion
  } : name => statements if length(statements) > 0 }

  # "in compartment id X" for a compartment, "in tenancy" when X is the root.
  stream_scope = local.stream_compartment_id == var.tenancy_ocid ? "tenancy" : "compartment id ${local.stream_compartment_id}"
  vss_scope    = local.vss_compartment_id == var.tenancy_ocid ? "tenancy" : "compartment id ${local.vss_compartment_id}"
}

# https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/identity_group
resource "oci_identity_group" "abstract" {
  count    = var.create_iam && var.create_group ? 1 : 0
  provider = oci.home

  compartment_id = var.tenancy_ocid
  name           = var.group_name
  description    = "Read-only access for Abstract Security log collection"
  freeform_tags  = local.tags
  defined_tags   = local.defined_tags

  lifecycle {
    precondition {
      condition     = var.identity_domain_name == "" || var.identity_domain_name == "Default"
      error_message = "This resource creates the group in the Default domain. For identity_domain_name = \"${var.identity_domain_name}\", create the group in that domain and set create_group = false."
    }
  }
}

# An existing group in the Default domain (create_group = false), so the new user can join it.
# https://registry.terraform.io/providers/oracle/oci/latest/docs/data-sources/identity_groups
data "oci_identity_groups" "existing" {
  count    = var.create_iam && var.create_user && !var.create_group ? 1 : 0
  provider = oci.home

  compartment_id = var.tenancy_ocid
  name           = var.group_name
}

locals {
  group_id = var.create_group ? try(oci_identity_group.abstract[0].id, null) : try(data.oci_identity_groups.existing[0].groups[0].id, null)
}

# https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/identity_user
resource "oci_identity_user" "abstract" {
  count    = var.create_iam && var.create_user ? 1 : 0
  provider = oci.home

  compartment_id = var.tenancy_ocid
  name           = var.user_name
  description    = "Abstract Security log collector (API key only)"
  email          = var.user_email != "" ? var.user_email : null
  freeform_tags  = local.tags
  defined_tags   = local.defined_tags

  lifecycle {
    precondition {
      condition     = var.identity_domain_name == "" || var.identity_domain_name == "Default"
      error_message = "This resource creates the user in the Default domain, where it could not join a group in \"${var.identity_domain_name}\". Create the user in that domain too and set create_user = false."
    }
    precondition {
      condition     = local.public_key_ok
      error_message = "api_public_key_pem must be a PUBLIC key (-----BEGIN PUBLIC KEY-----). Nothing of what was entered is shown here. If it was a private key, do not use that key: make a new pair, because the stack and its jobs keep what was typed."
    }
    precondition {
      condition     = var.create_group || local.group_id != null
      error_message = "create_group = false but no group named \"${var.group_name}\" was found in the Default domain."
    }
  }
}

# API keys on; Console password, auth tokens, customer secret keys and SMTP credentials off. Two more
# capabilities, database passwords and OAuth 2.0 client credentials, have no argument in this
# resource (provider 10.1.0) and keep OCI's default, on. Turn them off by hand on the user's page
# (Edit user capabilities) if your baseline asks for it; neither grants any access by itself.
# https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/identity_user_capabilities_management
# Note: destroying this resource leaves the capabilities as they are (provider source:
# internal/service/identity/identity_user_capabilities_management_resource.go, Delete returns nil).
resource "oci_identity_user_capabilities_management" "abstract" {
  count    = var.create_iam && var.create_user ? 1 : 0
  provider = oci.home

  user_id                      = oci_identity_user.abstract[0].id
  can_use_api_keys             = true
  can_use_auth_tokens          = false
  can_use_console_password     = false
  can_use_customer_secret_keys = false
  can_use_smtp_credentials     = false
}

# https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/identity_user_group_membership
resource "oci_identity_user_group_membership" "abstract" {
  count    = var.create_iam && var.create_user ? 1 : 0
  provider = oci.home

  group_id = local.group_id
  user_id  = oci_identity_user.abstract[0].id
}

# Optional: upload the PUBLIC half of an API signing key you generated yourself
# (openssl genrsa -out key.pem 2048 && openssl rsa -pubout -in key.pem -out key_public.pem).
# The private key never goes through Terraform. Leave api_public_key_pem empty to add the key in
# the Console instead (user, API keys, Add API key).
# https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/identity_api_key
resource "oci_identity_api_key" "abstract" {
  count    = var.create_iam && var.create_user && var.api_public_key_pem != "" && local.public_key_ok ? 1 : 0
  provider = oci.home

  user_id   = oci_identity_user.abstract[0].id
  key_value = var.api_public_key_pem
}

# The one policy: Audit, identity sign-ins, Cloud Guard, service logs, Scanning, Data Safe, Bastion.
# https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/identity_policy
resource "oci_identity_policy" "required" {
  count    = var.create_iam && var.policy_layout == "single" ? 1 : 0
  provider = oci.home

  compartment_id = var.tenancy_ocid
  name           = local.names.policy_required
  description    = "Abstract Security: read-only access for the OCI Security Logs integration"
  statements     = local.policy_statements
  freeform_tags  = local.tags
  defined_tags   = local.defined_tags

  depends_on = [oci_identity_group.abstract]
}

# The same statements as separate policies (policy_layout = "by_source").
resource "oci_identity_policy" "by_source" {
  for_each = var.create_iam && var.policy_layout == "by_source" ? local.policies_by_source : {}
  provider = oci.home

  compartment_id = var.tenancy_ocid
  name           = each.key
  description    = "Abstract Security: read-only access for the OCI Security Logs integration"
  statements     = each.value
  freeform_tags  = local.tags
  defined_tags   = local.defined_tags

  depends_on = [oci_identity_group.abstract]
}

# Streaming: let the group read the streams. Compartment-wide, so it covers the streams of every
# region kept in that compartment; a second-region run sets create_compartment_policies = false.
resource "oci_identity_policy" "streaming" {
  count    = var.enable_streaming && var.create_compartment_policies ? 1 : 0
  provider = oci.home

  compartment_id = local.stream_compartment_id
  name           = local.names.policy_streaming
  description    = "Abstract Security: read messages from the log streams"
  statements     = ["Allow group ${local.group_ref} to use stream-pull in ${local.stream_scope}"]
  freeform_tags  = local.tags
  defined_tags   = local.defined_tags

  depends_on = [oci_identity_group.abstract]
}

# Connector Hub service policy: lets this region's connector write to this region's stream.
# Statement is Oracle's default policy for a Streaming target, verbatim:
# https://docs.oracle.com/en-us/iaas/Content/connector-hub/overview.htm (Default Policies, Streaming)
# Created in the stream's compartment, as that page directs ("in tenancy" when that is the root).
resource "oci_identity_policy" "connector_hub" {
  count    = var.enable_streaming ? 1 : 0
  provider = oci.home

  compartment_id = local.stream_compartment_id
  name           = local.names.policy_connector
  description    = "Abstract Security: Connector Hub may push logs to the abstract-security stream in ${var.region}"
  statements = [
    "Allow any-user to use stream-push in ${local.stream_scope} where all {request.principal.type='serviceconnector', target.stream.id='${oci_streaming_stream.abstract[0].id}', request.principal.compartment.id='${local.compartment_id}'}",
  ]
  freeform_tags = local.tags
  defined_tags  = local.defined_tags
}

# Vulnerability Scanning service policy, in the compartment whose hosts are scanned.
# Statements from Oracle's VSS docs:
# https://docs.oracle.com/en-us/iaas/scanning/using/iam-policies.htm
resource "oci_identity_policy" "vss_service" {
  count    = var.enable_vss_scanning && var.create_compartment_policies ? 1 : 0
  provider = oci.home

  compartment_id = local.vss_compartment_id
  name           = local.names.policy_vss
  description    = "Abstract Security: let Vulnerability Scanning reach the hosts it scans"
  statements = [
    for verb in ["manage instances", "read compartments", "read vnics", "read vnic-attachments"] :
    "Allow service vulnerability-scanning-service to ${verb} in ${local.vss_scope}"
  ]
  freeform_tags = local.tags
  defined_tags  = local.defined_tags
}
