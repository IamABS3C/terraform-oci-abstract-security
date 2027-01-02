variable "tenancy_ocid" {
  description = "Tenancy OCID of this tenancy (the hub, which holds the stream)."
  type        = string
  validation {
    condition     = can(regex("^ocid1\\.tenancy\\.", var.tenancy_ocid))
    error_message = "tenancy_ocid must start with ocid1.tenancy."
  }
}

variable "region" {
  description = "Region of the shared stream. Every spoke must use the same region."
  type        = string
}

variable "config_file_profile" {
  description = "CLI only: profile in ~/.oci/config. Leave null in Resource Manager."
  type        = string
  default     = null
}

variable "compartment_ocid" {
  description = "Compartment for the stream. Empty = the root compartment."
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

variable "source_tenancies" {
  description = <<-EOT
    Tenancies allowed to write to the stream, keyed by a short name (letters and digits, starts with a letter).
      tenancy_ocid               the spoke's tenancy OCID
      connector_compartment_ocid the spoke compartment that holds its connector; empty = any compartment of that tenancy
  EOT
  type = map(object({
    tenancy_ocid               = string
    connector_compartment_ocid = optional(string, "")
  }))
  default = {}
  validation {
    condition     = alltrue([for k, v in var.source_tenancies : can(regex("^[A-Za-z][A-Za-z0-9]*$", k)) && can(regex("^ocid1\\.tenancy\\.", v.tenancy_ocid))])
    error_message = "Each source_tenancies key is letters and digits, and each tenancy_ocid starts with ocid1.tenancy."
  }
}

variable "source_tenancies_json" {
  description = "Same as source_tenancies, as a JSON object (used by the Resource Manager form). Merged with source_tenancies."
  type        = string
  default     = ""
}

variable "stream_name" {
  description = "Name of the shared stream. Changing it replaces the stream: then run every spoke again with the new stream OCID, and change it in Abstract."
  type        = string
  default     = "abstract-security-shared"
}

variable "stream_partitions" {
  description = "Partitions: about 1 MB/s written each. Changing it replaces the stream: then run every spoke again with the new stream OCID, and change it in Abstract."
  type        = number
  default     = 1
}

variable "stream_retention_hours" {
  description = "Retention, 24 to 168 hours. Changing it replaces the stream: then run every spoke again with the new stream OCID, and change it in Abstract."
  type        = number
  default     = 24
  validation {
    condition     = var.stream_retention_hours >= 24 && var.stream_retention_hours <= 168
    error_message = "stream_retention_hours must be between 24 and 168."
  }
}

variable "group_name" {
  description = "The group in this tenancy that holds the Abstract Security user (created by oci-source-security-logs-tenancy). For a group outside the Default domain give identity_domain_name too, or write 'Domain'/'Group' here."
  type        = string
  default     = "AbstractSecurity"
}

variable "identity_domain_name" {
  description = "Identity domain of that group when it is not Default. The policy then names '<domain>'/'<group>'."
  type        = string
  default     = ""
}

variable "create_reader_policy" {
  description = "Let that group read the stream. Set false if AbstractSecurityStreaming already covers this compartment."
  type        = bool
  default     = true
}
