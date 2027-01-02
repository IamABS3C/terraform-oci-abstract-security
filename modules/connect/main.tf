# Runs abstract_connect.py once. The script makes an API signing key, adds the public half to the OCI user, creates the
# configuration in Abstract with the private half, and keeps no copy.
#
# Where the two keys are:
#   - the Abstract API key comes from the ABSTRACT_API_KEY environment variable, from a Vault secret, or from the variable
#     abstract_api_key. It is never in state, outputs or triggers. A typed key is in the plan file and, in Resource
#     Manager, in the stack's and its jobs' variables.
#   - the private signing key exists only in the script's memory. It is never a Terraform value.
#
# Destroying this changes nothing in Abstract or OCI: see "Remove it" in the README.
#
# When the script runs. It needs an Abstract API key, and that key is deleted after the first run, so it must not run
# without a reason, and it must not stay quiet when something changed that Abstract has to know.
#   run_update  only with when_configuration_exists = update. Choosing update runs it, and so does any changed answer.
#               Going back to keep removes it, and removing runs nothing.
#   run_keep    runs with keep: the first time, and when the account, name, layout, user, log groups or streams change.
#               The sources are left out: Cloud Guard or Data Safe enabled in OCI can change them without an edit.
#               It waits for run_update, so an update that failed is not forgotten by going back to keep. The exception is an
#               update of the sources alone: keep does not look at those.
#   connect     what release 1.3.4 and earlier ran and recorded. Kept only to be read: when the answers are still those,
#               the two above are made without running the script. The first changed answer clears it.
#   answers     the answers, so that a change can be seen. Making it clears nothing; only a change does.
# All four hold answers, never a key.
resource "terraform_data" "answers" {
  count = var.enabled ? 1 : 0
  input = merge(local.answers, { mode = var.when_configuration_exists, sources = local.sources, home_region = var.home_region })
}

resource "terraform_data" "connect" {
  count = var.enabled ? 1 : 0

  lifecycle {
    ignore_changes       = [triggers_replace]
    replace_triggered_by = [terraform_data.answers]

    precondition {
      condition     = var.abstract_account_id != ""
      error_message = "abstract_account_id is empty. Enter the Abstract account ID."
    }
    precondition {
      condition     = var.abstract_api_key_source != "typed_here" || local.key_typed
      error_message = "abstract_api_key is empty. Enter the Abstract API key, or choose another abstract_api_key_source."
    }
    precondition {
      condition     = local.key_ok
      error_message = "abstract_api_key must be the API key itself, without spaces or line breaks. For a Vault secret, use abstract_api_key_secret_ocid. The value is not shown here."
    }
    precondition {
      condition     = local.secret_ok
      error_message = "Enter the OCID of the Vault secret (ocid1.vaultsecret...) in abstract_api_key_secret_ocid, not the API key. The value is not shown here."
    }
    precondition {
      condition     = length(local.sources) > 0 || var.stream_ocids != ""
      error_message = "Nothing to collect: choose at least one source, or give a stream OCID."
    }
    precondition {
      condition     = var.stream_ocids == "" || var.stream_is_shared || !var.collect_service_logs || (var.service_log_groups != "" && !anytrue([for g in local.groups : startswith(g, "abstract-security-stream")]))
      error_message = "Every streamed event would arrive twice. List the log groups to pull in service_log_groups (for example abstract-security) and leave abstract-security-stream out."
    }
  }
}

resource "terraform_data" "run_update" {
  count            = var.enabled && local.update ? 1 : 0
  triggers_replace = merge(local.answers, { sources = local.sources, home_region = var.home_region })

  provisioner "local-exec" {
    command     = local.settled ? local.nothing_to_do : local.script
    working_dir = path.module
    environment = local.environment
  }
}

resource "terraform_data" "run_keep" {
  count            = var.enabled ? 1 : 0
  triggers_replace = local.answers

  provisioner "local-exec" {
    command     = local.update || local.settled ? local.nothing_to_do : local.script
    working_dir = path.module
    environment = local.environment
  }

  depends_on = [terraform_data.run_update]
}

locals {
  update        = var.when_configuration_exists == "update"
  script        = "python3 abstract_connect.py"
  nothing_to_do = "echo Abstract: nothing to do in this step."

  # Order, spacing and capitals in a list do not count.
  answers = {
    account   = var.abstract_account_id
    api       = var.abstract_api_url
    name      = var.configuration_name
    tenancy   = var.tenancy_ocid
    user      = var.user_ocid
    layout    = var.configuration_layout
    streams   = sort(distinct(compact([for s in split(",", var.stream_ocids) : trimspace(s)])))
    groups    = sort(distinct(compact(local.groups)))
    run_again = var.run_again
  }

  # What release 1.3.4 and earlier recorded: null on a stack made later, or once an answer has changed. Those releases
  # recorded the sources, log groups and home region only with update.
  before        = one(terraform_data.connect[*].triggers_replace)
  before_update = try(jsondecode(local.before.update), null)
  settled = local.before == null ? false : alltrue([
    alltrue([for k in ["account", "api", "name", "tenancy", "user"] : try(local.before[k], "") == local.answers[k]]),
    try(local.before.layout, "single") == local.answers.layout,
    sort(distinct(compact([for s in split(",", try(local.before.streams, "")) : trimspace(s)]))) == local.answers.streams,
    local.before_update == null ? !local.update : sort(distinct(compact(local.before_update[1]))) == local.answers.groups,
    !local.update || try(jsonencode([local.before_update[0], local.before_update[2]]) == jsonencode([local.sources, var.home_region]), false),
    var.run_again == "",
  ])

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
    STREAM_IS_SHARED        = tostring(var.stream_is_shared)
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

locals {
  secret_ocid = var.abstract_api_key_source == "vault_secret" ? var.abstract_api_key_secret_ocid : ""
  key_typed   = var.abstract_api_key_source == "typed_here" && nonsensitive(var.abstract_api_key != "")
  # A yes or no, so that no message can show the value.
  key_ok    = nonsensitive(can(regex("^[!-~]*$", var.abstract_api_key)) && !startswith(var.abstract_api_key, "ocid1."))
  secret_ok = var.abstract_api_key_secret_ocid == "" || startswith(var.abstract_api_key_secret_ocid, "ocid1.vaultsecret.")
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
