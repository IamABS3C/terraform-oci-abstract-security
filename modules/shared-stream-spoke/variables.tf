variable "tenancy_ocid" {
  description = "Tenancy OCID of this tenancy (the spoke, whose logs are sent)."
  type        = string
  validation {
    condition     = can(regex("^ocid1\\.tenancy\\.", var.tenancy_ocid))
    error_message = "tenancy_ocid must start with ocid1.tenancy."
  }
}

variable "region" {
  description = "Region of the logs and connector. Must be the hub stream's region."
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
  description = "Log group for the logs sent to the hub. Leave it out of the Service log groups field in Abstract, or the logs arrive twice."
  type        = string
  default     = "abstract-security-shared-stream"
}
