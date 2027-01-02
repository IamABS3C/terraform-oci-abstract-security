# tenancy_ocid and region are filled in automatically by OCI Resource Manager.

variable "tenancy_ocid" {
  description = "Tenancy OCID."
  type        = string
  validation {
    condition     = can(regex("^ocid1\\.tenancy\\.", var.tenancy_ocid))
    error_message = "tenancy_ocid must start with ocid1.tenancy."
  }
}

variable "region" {
  description = "Region to watch. Run once per region that Abstract collects from."
  type        = string
}

variable "config_file_profile" {
  description = "CLI only: profile in ~/.oci/config. Leave null in Resource Manager."
  type        = string
  default     = null
}

variable "compartment_ocid" {
  description = "Compartment for the topics and alarms. Empty = the root compartment."
  type        = string
  default     = ""
}

variable "metric_compartment_ocid" {
  description = "Compartment whose metrics are watched. Empty = the whole tenancy. Set it only when you cannot read metrics in the root compartment; Audit searches are then not visible, so set alarm_audit_not_read = false."
  type        = string
  default     = ""
}

variable "enabled" {
  description = "Create the topics and alarms. The quick start sets it false when no alarms are wanted."
  type        = bool
  default     = true
}

variable "alert_emails" {
  description = "Addresses that get the alerts. Each must confirm its subscription."
  type        = list(string)
  default     = []
}

variable "alert_emails_csv" {
  description = "Same as alert_emails, comma-separated (used by the Resource Manager form)."
  type        = string
  default     = ""
}

variable "topic_name" {
  description = "Prefix of the Notifications topics. Topic names are unique in a tenancy, so the region is appended."
  type        = string
  default     = "abstract-security-alerts"
}

variable "alarm_audit_not_read" {
  description = "Alarm when nobody has searched Audit in this region for an hour: the sign that pulling has stopped."
  type        = bool
  default     = true
}

variable "alarm_service_logs_silent" {
  description = "Alarm when no service log writes to the pulled log group. Turn off in a region with little traffic."
  type        = bool
  default     = true
}

variable "service_logs_silent_hours" {
  description = "Hours of silence before the service log alarm fires, 1 to 12."
  type        = number
  default     = 6
  validation {
    condition     = var.service_logs_silent_hours >= 1 && var.service_logs_silent_hours <= 12
    error_message = "service_logs_silent_hours must be between 1 and 12."
  }
}

variable "log_group_name" {
  description = "Name of the pulled log group. abstract-security* matches several."
  type        = string
  default     = "abstract-security"
}

variable "watch_streaming" {
  description = "Add the Connector Hub and Streaming alarms. Tick it only in a region where the tenancy template ran with enable_streaming."
  type        = bool
  default     = false
}

variable "stream_ocids" {
  description = "Streams to watch, comma-separated (output stream_ocids of the tenancy template). Empty = every stream in the tenancy, so a stream of another team that nobody reads raises the alarm too."
  type        = string
  default     = ""
  validation {
    condition     = alltrue([for s in split(",", var.stream_ocids) : trimspace(s) == "" || startswith(trimspace(s), "ocid1.stream.")])
    error_message = "stream_ocids holds stream OCIDs (ocid1.stream...), separated by commas."
  }
}

variable "connector_name_pattern" {
  description = "Connectors to watch, by name; * matches anything."
  type        = string
  default     = "abstract-security*"
}

variable "connector_lag_minutes" {
  description = "Age in minutes of the newest delivered record before the connector counts as behind."
  type        = number
  default     = 30
}

variable "stream_retention_hours" {
  description = "Retention of the stream, quoted in the alert text."
  type        = number
  default     = 24
}

variable "watch_identity_changes" {
  description = "Mail changes to users, API keys, groups, policies and identity providers in the tenancy. Turn on in one region's run only."
  type        = bool
  default     = false
}

variable "watch_network_changes" {
  description = "Mail changes to networks, route tables, security lists, security groups and gateways in this region. Covers what CIS OCI Foundations asks to be told about. Can be frequent where networks are built by automation."
  type        = bool
  default     = false
}

variable "watch_cloud_guard_problems" {
  description = "Mail every Cloud Guard problem that is detected, dismissed or remediated. Needs Cloud Guard, reporting to the home region. Turn on in one region's run only."
  type        = bool
  default     = false
}

variable "repeat_notification" {
  description = "How often a firing alarm repeats its message, ISO 8601."
  type        = string
  default     = "PT4H"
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
