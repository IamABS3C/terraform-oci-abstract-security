# ---------------------------------------------------------------- OCI

variable "tenancy_ocid" {
  description = "Tenancy OCID. Resource Manager fills it in."
  type        = string
}

variable "user_ocid" {
  description = "OCID of the read-only user abstract-security (output user_ocid of the tenancy template). It needs a free API key slot: OCI allows three."
  type        = string
  validation {
    condition     = startswith(var.user_ocid, "ocid1.user.")
    error_message = "user_ocid must be a user OCID (ocid1.user...)."
  }
}

variable "home_region" {
  description = "The tenancy's home region, for example us-ashburn-1 (output home_region of the tenancy template)."
  type        = string
}

variable "config_file_profile" {
  description = "CLI only: profile in ~/.oci/config of an administrator who can add an API key to the user. Leave null in Resource Manager and Cloud Shell."
  type        = string
  default     = null
}

variable "oci_cli_auth" {
  description = "Sign-in method for the OCI CLI, when it is not an API key profile. Leave empty in Cloud Shell."
  type        = string
  default     = ""
  validation {
    condition     = contains(["", "api_key", "security_token", "instance_principal", "resource_principal", "instance_obo_user"], var.oci_cli_auth)
    error_message = "oci_cli_auth must be empty or a method the OCI CLI knows."
  }
}

# ---------------------------------------------------------------- Abstract

variable "abstract_account_id" {
  description = "Abstract account ID the configuration is created in."
  type        = string
  default     = ""
}

variable "secret_compartment_ocid" {
  description = "Resource Manager form only: the compartment whose secrets the next field lists."
  type        = string
  default     = ""
}

variable "abstract_api_key_source" {
  description = "Where the Abstract API key comes from. vault_secret = the OCI Vault secret in abstract_api_key_secret_ocid or, on the command line, the ABSTRACT_API_KEY environment variable. typed_here = the value of abstract_api_key. none = no key, for a later change that touches only OCI."
  type        = string
  default     = "vault_secret"
  validation {
    condition     = contains(["vault_secret", "typed_here", "none"], var.abstract_api_key_source)
    error_message = "abstract_api_key_source must be vault_secret, typed_here or none."
  }
}

variable "abstract_api_key" {
  description = "The Abstract API key itself, used only with abstract_api_key_source = typed_here. It is not in Terraform's state or outputs, but it is in the plan file, and Resource Manager keeps it in the stack and in each of its jobs, where whoever may read them can read it. Use a key that expires in a day and delete it in Abstract after the run. On the command line, use the ABSTRACT_API_KEY environment variable instead."
  type        = string
  default     = ""
  sensitive   = true
  # No validation block: Terraform 1.5, which Resource Manager runs, prints the value when it fails. main.tf checks it.
}

variable "abstract_api_key_secret_ocid" {
  description = "OCID of an OCI Vault secret that holds the Abstract API key. Used with abstract_api_key_source = vault_secret. On the command line you can set the ABSTRACT_API_KEY environment variable instead."
  type        = string
  default     = ""
  # No validation block, as above: somebody may paste the key itself here.
}

variable "abstract_api_url" {
  description = "Abstract API address."
  type        = string
  default     = "https://api.abstractsecurity.app"
  validation {
    condition     = startswith(var.abstract_api_url, "https://")
    error_message = "abstract_api_url must start with https://."
  }
}

variable "integration_id" {
  description = "Integration and version to configure. Used only when a configuration is created: an update never changes the version."
  type        = string
  default     = "default.oci_security_logs.0_0_1"
}

variable "configuration_name" {
  description = "Name of the configuration in Abstract. With several tenancies, use the tenancy's name. See when_configuration_exists for a name that is already used."
  type        = string
  default     = "Oracle Cloud Infrastructure"
  validation {
    condition     = length(var.configuration_name) > 0 && length(var.configuration_name) <= 90
    error_message = "configuration_name must be 1 to 90 characters."
  }
}

variable "when_configuration_exists" {
  description = "What to do when a configuration with this name is already in Abstract. keep = leave it exactly as it is and print what differs; the run stops when that configuration would miss a stream or log group given here, or when its user no longer exists. update = overwrite its sources, log groups, stream OCIDs and user with the values here; its name, route, tags, parsers and paused or running state stay. An update needs a new signing key, because Abstract never gives a stored key back, so the user needs a free API key slot. A configuration of another tenancy is never touched."
  type        = string
  default     = "keep"
  validation {
    condition     = contains(["keep", "update"], var.when_configuration_exists)
    error_message = "when_configuration_exists must be keep or update."
  }
}

variable "run_again" {
  description = "Runs the Abstract step once more although nothing else changed, for example after the configuration was deleted in Abstract. Type any word or date, and leave it there: each change of this text, clearing it too, runs the step once and needs an Abstract API key."
  type        = string
  default     = ""
}

variable "enabled" {
  description = "Run the script. The quick start sets it false when the Abstract side is done by hand."
  type        = bool
  default     = true
}

variable "configuration_layout" {
  description = "How the sources are split over configurations: single (one), service_logs_apart (service logs in a second one) or by_source (one each, named '<name> - <source>'). All of them share one signing key. Each can have its own route, status and pause switch in Abstract. Changing it later adds configurations and removes none."
  type        = string
  default     = "single"
  validation {
    condition     = contains(["single", "service_logs_apart", "by_source"], var.configuration_layout)
    error_message = "configuration_layout must be single, service_logs_apart or by_source."
  }
}

# ---------------------------------------------------------------- what to collect

variable "collect_audit" {
  description = "Audit, with identity sign-ins. Used when the configuration is created, or updated with when_configuration_exists = update."
  type        = bool
  default     = true
}

variable "collect_cloud_guard" {
  description = "Cloud Guard problems and sightings. Turn it off while Cloud Guard is not enabled: validation fails. Used when the configuration is created, or updated with when_configuration_exists = update."
  type        = bool
  default     = true
}

variable "collect_service_logs" {
  description = "Service logs through Logging Search. Used when the configuration is created, or updated with when_configuration_exists = update."
  type        = bool
  default     = true
}

variable "collect_vulnerability_scanning" {
  description = "Vulnerability Scanning results. Used when the configuration is created, or updated with when_configuration_exists = update."
  type        = bool
  default     = false
}

variable "collect_data_safe" {
  description = "Data Safe audit events and alerts. Used when the configuration is created, or updated with when_configuration_exists = update."
  type        = bool
  default     = false
}

variable "collect_bastion" {
  description = "Bastion sessions. Used when the configuration is created, or updated with when_configuration_exists = update."
  type        = bool
  default     = false
}

variable "service_log_groups" {
  description = "Log group names to pull, comma-separated. Empty reads every log group. Required with stream_ocids, without the group that is streamed, unless stream_is_shared is true. Used when the configuration is created, or updated with when_configuration_exists = update."
  type        = string
  default     = ""
}

variable "stream_ocids" {
  description = "Stream OCIDs, comma-separated (output stream_ocids of the tenancy template). Creates a second configuration that reads only the streams. Used when the configuration is created, or updated with when_configuration_exists = update."
  type        = string
  default     = ""
}

variable "stream_is_shared" {
  description = "The streams in stream_ocids carry only the logs of other tenancies: the stream of oci-source-shared-stream-hub. This tenancy's own log groups may then be pulled beside them, all of them too. Leave it false for a stream that this tenancy writes to."
  type        = bool
  default     = false
}

variable "backfill_hours" {
  description = "How far back the first run reads, 1 to 48 hours. Later runs continue where the last one stopped."
  type        = number
  default     = 24
  validation {
    condition     = var.backfill_hours >= 1 && var.backfill_hours <= 48
    error_message = "backfill_hours must be 1 to 48."
  }
}
