# Runs abstract_connect.py once. The script makes an API signing key, adds the public half to the OCI user, creates the
# configuration in Abstract with the private half, and keeps no copy.
#
# Where the two keys are:
#   - the Abstract API key comes from the ABSTRACT_API_KEY environment variable, from a Vault secret, or from the variable
#     abstract_api_key. It is never in state, outputs or triggers. A typed key is in the plan file and, in Resource
#     Manager, in the stack's and its jobs' variables.
#   - the private signing key exists only in the script's memory. It is never a Terraform value.
#
# terraform_data keeps only the values in triggers_replace in state. Destroying it changes nothing in Abstract or OCI:
# see "Remove it" in the README.
resource "terraform_data" "connect" {
  count = var.enabled ? 1 : 0

  # Only what makes it a different configuration. With when_configuration_exists = keep, a second run finds the
  # configuration by name and leaves it alone. With update, every setting counts, so changing one runs the script again.
  # The last three are added only when used, so a stack made before they existed is not touched.
  triggers_replace = merge({
    account = var.abstract_account_id
    api     = var.abstract_api_url
    name    = var.configuration_name
    tenancy = var.tenancy_ocid
    user    = var.user_ocid
    },
    var.configuration_layout == "single" ? null : { layout = var.configuration_layout },
    var.stream_ocids == "" ? null : { streams = var.stream_ocids },
    var.when_configuration_exists == "keep" ? null : { update = jsonencode([local.sources, local.groups, var.home_region]) },
  )

  provisioner "local-exec" {
    command     = "python3 abstract_connect.py"
    working_dir = path.module

    environment = merge({
      ABSTRACT_API_URL        = var.abstract_api_url
      ABSTRACT_ACCOUNT_ID     = var.abstract_account_id
      ABSTRACT_INTEGRATION_ID = var.integration_id
      CONFIGURATION_NAME      = var.configuration_name
      TENANCY_OCID            = var.tenancy_ocid
      USER_OCID               = var.user_ocid
      HOME_REGION             = var.home_region
      SOURCES                 = join(",", local.sources)
      CONFIGURATION_LAYOUT    = var.configuration_layout
      WHEN_EXISTS             = var.when_configuration_exists
      SERVICE_LOG_GROUPS      = var.service_log_groups
      STREAM_OCIDS            = var.stream_ocids
      BACKFILL_HOURS          = tostring(var.backfill_hours)
      OCI_PROFILE_NAME        = var.config_file_profile == null ? "" : var.config_file_profile
      OCI_AUTH_TYPE           = var.oci_cli_auth
      },
      # Each only for its own source. Left out when empty, so that ABSTRACT_API_KEY set in the shell still counts.
      local.secret_ocid == "" ? {} : { ABSTRACT_API_KEY_SECRET_OCID = local.secret_ocid },
      # nonsensitive, or Terraform hides everything the script prints. The script masks the key in its own output.
      local.key_typed ? { ABSTRACT_API_KEY = nonsensitive(var.abstract_api_key) } : {},
    )
  }

  lifecycle {
    precondition {
      condition     = var.abstract_account_id != ""
      error_message = "abstract_account_id is empty. Enter the Abstract account ID."
    }
    precondition {
      condition     = var.abstract_api_key_source != "typed_here" || local.key_typed
      error_message = "abstract_api_key is empty. Enter the Abstract API key, or choose another abstract_api_key_source."
    }
    precondition {
      condition     = length(local.sources) > 0 || var.stream_ocids != ""
      error_message = "Nothing to collect: choose at least one source, or give a stream OCID."
    }
    precondition {
      condition     = var.stream_ocids == "" || !var.collect_service_logs || (var.service_log_groups != "" && !anytrue([for g in local.groups : startswith(g, "abstract-security-stream")]))
      error_message = "Every streamed event would arrive twice. List the log groups to pull in service_log_groups (for example abstract-security) and leave abstract-security-stream out."
    }
  }
}

locals {
  secret_ocid = var.abstract_api_key_source == "vault_secret" ? var.abstract_api_key_secret_ocid : ""
  key_typed   = var.abstract_api_key_source == "typed_here" && nonsensitive(var.abstract_api_key != "")
  sources = compact([
    var.collect_audit ? "audit" : "",
    var.collect_cloud_guard ? "cloud_guard" : "",
    var.collect_service_logs ? "service_logs" : "",
    var.collect_vulnerability_scanning ? "vss" : "",
    var.collect_data_safe ? "data_safe" : "",
    var.collect_bastion ? "bastion" : "",
  ])
  labels = { audit = "Audit", cloud_guard = "Cloud Guard", service_logs = "Service logs", vss = "Vulnerability Scanning",
  data_safe = "Data Safe", bastion = "Bastion" }
  # The names abstract_connect.py gives them.
  configuration_names = (
    length(local.sources) == 0 ? [] :
    var.configuration_layout == "by_source" && length(local.sources) > 1 ? [for s in local.sources : "${var.configuration_name} - ${local.labels[s]}"] :
    var.configuration_layout == "service_logs_apart" && var.collect_service_logs && length(local.sources) > 1 ? [var.configuration_name, "${var.configuration_name} - Service logs"] :
    [var.configuration_name]
  )
  groups = [for g in split(",", var.service_log_groups) : lower(trimspace(g))]
}
