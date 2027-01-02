variable "tenancy_ocid" {
  description = "Tenancy OCID of this tenancy (the spoke, whose logs are sent)."
  type        = string
  validation {
    condition     = can(regex("^ocid1\\.tenancy\\.", var.tenancy_ocid))
    error_message = "tenancy_ocid must start with ocid1.tenancy."
  }
}

variable "region" {
  description = "Region of the logs and connector. Must be the hub stream's region: the plan stops when it is not."
  type        = string
}

variable "config_file_profile" {
  description = "CLI only: profile in ~/.oci/config. Leave null in Resource Manager."
  type        = string
  default     = null
}

variable "compartment_ocid" {
  description = "Compartment for the log group and connector. Empty = the root compartment."
  type        = string
  default     = ""
}

variable "freeform_tags" {
  description = "Extra freeform tags for every resource."
  type        = map(string)
  default     = {}
}

variable "defined_tags" {
  description = "Defined tags for everything this stack makes that can carry one, as \"namespace.key\" = \"value\". The tag namespace and key must exist. Needed when your tenancy demands a tag. Taking a tag out here later leaves it on what was made."
  type        = map(string)
  default     = {}
  nullable    = false
  validation {
    condition     = alltrue([for k in keys(var.defined_tags) : can(regex("^[^ .=]+\\.[^ .=]+$", k))])
    error_message = "Each key of defined_tags is a tag namespace, a dot and a tag key, for example \"Finance.CostCenter\"."
  }
}

variable "defined_tags_text" {
  description = "Same as defined_tags, as text for the Resource Manager form: namespace.key=value, separated by commas. Both are used together. A value that holds a comma goes in defined_tags."
  type        = string
  default     = ""
  nullable    = false
  validation {
    condition     = alltrue([for p in compact([for x in split(",", var.defined_tags_text) : trimspace(x)]) : can(regex("^[^ .=]+\\.[^ .=]+ *= *[^ ]", p))])
    error_message = "Write each defined tag as namespace.key=value and separate them with commas, for example Finance.CostCenter=42,Operations.Team=security."
  }
  validation {
    condition     = length(distinct([for p in compact([for x in split(",", var.defined_tags_text) : trimspace(x)]) : lower(trimspace(split("=", p)[0]))])) == length(compact([for x in split(",", var.defined_tags_text) : trimspace(x)]))
    error_message = "defined_tags_text names the same tag twice."
  }
}

variable "hub_tenancy_ocid" {
  description = "Tenancy that holds the shared stream (hub output hub_tenancy_ocid)."
  type        = string
  validation {
    condition     = can(regex("^ocid1\\.tenancy\\.", var.hub_tenancy_ocid))
    error_message = "hub_tenancy_ocid must start with ocid1.tenancy."
  }
}

variable "hub_stream_ocid" {
  description = "The shared stream (hub output stream_ocid)."
  type        = string
  validation {
    condition     = can(regex("^ocid1\\.stream\\.", var.hub_stream_ocid))
    error_message = "hub_stream_ocid must start with ocid1.stream."
  }
}

variable "service_logs" {
  description = "Busy service logs to send, keyed by log name: service, resource, category, and optionally compartment_id and parameters. Same ids as oci-source-security-logs-tenancy."
  type = map(object({
    service        = string
    resource       = string
    category       = string
    compartment_id = optional(string)
    parameters     = optional(map(string))
  }))
  default = {}
}

variable "service_logs_json" {
  description = "Same as service_logs, as a JSON object (used by the Resource Manager form). Merged with service_logs."
  type        = string
  default     = ""
}

variable "log_retention_days" {
  description = "Retention of each log in this tenancy's OCI Logging, in days (30-180, a multiple of 30)."
  type        = number
  default     = 30
  validation {
    condition     = contains([30, 60, 90, 120, 150, 180], var.log_retention_days)
    error_message = "log_retention_days must be 30, 60, 90, 120, 150 or 180."
  }
}

variable "connector_filter" {
  description = "Optional Connector Hub log filter, for example data.action = 'REJECT'. Empty = every record. A record that is filtered out never reaches Abstract."
  type        = string
  default     = ""
}

variable "log_group_name" {
  description = "Log group for the logs sent to the hub. In this tenancy's configuration in Abstract, fill in Service log groups with the groups to read, without this one. Empty reads every group, this one too, and then every event arrives twice."
  type        = string
  default     = "abstract-security-shared-stream"
}
