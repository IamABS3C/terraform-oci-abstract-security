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
  description = "Name of the shared stream."
  type        = string
  default     = "abstract-security-shared"
}

variable "stream_partitions" {
  description = "Partitions: about 1 MB/s written each. Cannot change after creation."
  type        = number
  default     = 1
}

variable "stream_retention_hours" {
  description = "Retention, 24 to 168 hours. Cannot change after creation."
  type        = number
  default     = 24
  validation {
    condition     = var.stream_retention_hours >= 24 && var.stream_retention_hours <= 168
    error_message = "stream_retention_hours must be between 24 and 168."
  }
}

variable "group_name" {
  description = "The group in this tenancy that holds the Abstract Security user (created by oci-source-security-logs-tenancy). Outside the Default domain write 'Domain'/'Group'."
  type        = string
  default     = "AbstractSecurity"
}

variable "create_reader_policy" {
  description = "Let that group read the stream. Set false if AbstractSecurityStreaming already covers this compartment."
  type        = bool
  default     = true
}
