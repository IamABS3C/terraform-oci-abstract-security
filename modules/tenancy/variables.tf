# ---------------------------------------------------------------- tenancy and provider
# tenancy_ocid, region and compartment_ocid are filled in automatically by OCI Resource Manager.

variable "tenancy_ocid" {
  description = "Tenancy OCID (ocid1.tenancy.oc1..)."
  type        = string
  validation {
    condition     = can(regex("^ocid1\\.tenancy\\.", var.tenancy_ocid))
    error_message = "tenancy_ocid must start with ocid1.tenancy."
  }
}

variable "region" {
  description = "Region for the log groups, stream, connector and scan recipe, for example us-ashburn-1. Run once per region."
  type        = string
}

variable "home_region" {
  description = "Tenancy home region. Empty = detected from the region subscriptions. IAM is always written here."
  type        = string
  default     = ""
}

variable "config_file_profile" {
  description = "CLI only: profile in ~/.oci/config. Leave null in Resource Manager."
  type        = string
  default     = null
}

variable "compartment_ocid" {
  description = "Compartment for the log groups and the connector. Empty = the root compartment."
  type        = string
  default     = ""
}

variable "freeform_tags" {
  description = "Extra freeform tags for every resource. abstract-security = collector is always added."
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

# ---------------------------------------------------------------- IAM

variable "create_iam" {
  description = "Create the group, user and the root policy, or policies. Set false on second and later regions."
  type        = bool
  default     = true
}

variable "create_compartment_policies" {
  description = "Create the compartment-wide policies (AbstractSecurityStreaming, the Vulnerability Scanning service policy). Set false on a later region that shares the same compartments."
  type        = bool
  default     = true
}

variable "create_group" {
  description = "Create the group (Default identity domain). False = use an existing group of that name; the new user still joins it."
  type        = bool
  default     = true
}

variable "group_name" {
  description = "Group that holds the read-only user."
  type        = string
  default     = "AbstractSecurity"
}

variable "identity_domain_name" {
  description = "Identity domain of the group when it is not Default; policies then name it '<domain>'/'<group>'. Needs create_group = false and create_user = false."
  type        = string
  default     = ""
}

variable "create_user" {
  description = "Create the read-only service user (signs in with an API key, no Console password; Default domain) and add it to the group."
  type        = bool
  default     = true
}

variable "user_name" {
  description = "Name of the read-only service user."
  type        = string
  default     = "abstract-security"
}

variable "user_email" {
  description = "Shared mailbox for the user (OCI sends API key and account notices to it). Optional; must be unique in the tenancy."
  type        = string
  default     = ""
}

variable "api_public_key_pem" {
  # Checked on the user in iam.tf, not here: on Terraform 1.5 a failed validation prints the value, and the usual mistake is the private key.
  description = "Optional PUBLIC key (PEM) to upload as the user's API signing key. Never put the private key here."
  type        = string
  default     = ""
}

variable "policy_layout" {
  description = "How the read statements are grouped: single (one policy, AbstractSecurityPolicy) or by_source (one policy per source, so each can be reviewed or removed on its own). The access is identical. Changing it on a live stack replaces the policies: expect a short gap in collection."
  type        = string
  default     = "single"
  validation {
    condition     = contains(["single", "by_source"], var.policy_layout)
    error_message = "policy_layout must be single or by_source."
  }
}

variable "service_log_read_compartment_ocids" {
  description = "Limit the service log lines (read log-content, read log-groups) to these compartments and everything below them. Empty = the whole tenancy. Whether Audit still validates with this limit has not been tested."
  type        = list(string)
  default     = []
}

variable "allow_service_log_discovery" {
  description = "AbstractSecurityPolicy: read log-groups (service logs source)."
  type        = bool
  default     = true
}

variable "allow_vulnerability_scanning" {
  description = "AbstractSecurityPolicy: read vss-family (Vulnerability Scanning source)."
  type        = bool
  default     = true
}

variable "allow_data_safe" {
  description = "AbstractSecurityPolicy: read data-safe-family (Data Safe source)."
  type        = bool
  default     = true
}

variable "allow_bastion" {
  description = "AbstractSecurityPolicy: read bastion-family (Bastion sessions source)."
  type        = bool
  default     = true
}

# ---------------------------------------------------------------- logging

variable "log_retention_days" {
  description = "Retention of each service log in OCI Logging, in days (30-180, a multiple of 30)."
  type        = number
  default     = 30
  validation {
    condition     = contains([30, 60, 90, 120, 150, 180], var.log_retention_days)
    error_message = "log_retention_days must be 30, 60, 90, 120, 150 or 180."
  }
}

variable "log_group_layout" {
  description = "Where pulled service logs go: single (one log group, abstract-security) or by_service (one group per kind, for example abstract-security-vault, so access and retention can be managed separately). Abstract reads them all either way."
  type        = string
  default     = "single"
  validation {
    condition     = contains(["single", "by_service"], var.log_group_layout)
    error_message = "log_group_layout must be single or by_service."
  }
}

variable "service_logs" {
  description = <<-EOT
    Service logs to enable, keyed by log name. Each entry:
      service        Logging service id, e.g. objectstorage, keymanagementservice, flowlogs, waf, loadbalancer, ocinetworkfirewall, apigateway, functions
      resource       the resource: bucket NAME for objectstorage, otherwise the resource OCID
      category       e.g. write / read, cryptooperations, all / subnet / vcn / vnic, access / error, threatlog / trafficlog / url_log / tunnellog, access / execution, invoke
      log_group      "pull" (default), "stream", or a key of extra_streams
      compartment_id the resource's compartment (default: compartment_ocid)
      parameters     optional source parameters, e.g. { capture_filter = "<capture filter OCID>" } for VCN flow logs
      retention_days optional override of log_retention_days
  EOT
  type = map(object({
    service        = string
    resource       = string
    category       = string
    log_group      = optional(string, "pull")
    compartment_id = optional(string)
    parameters     = optional(map(string))
    retention_days = optional(number)
  }))
  default = {}
}

variable "service_logs_json" {
  description = "Same as service_logs, as a JSON object (used by the Resource Manager form). Merged with service_logs."
  type        = string
  default     = ""
  validation {
    condition     = var.service_logs_json == "" || can([for v in values(jsondecode(var.service_logs_json)) : "${v.service} ${v.resource} ${v.category}"])
    error_message = "service_logs_json must be a JSON object of logs, each with service, resource and category: {\"name\": {\"service\": \"filestorage\", \"resource\": \"OCID\", \"category\": \"nfslogs\"}}."
  }
}

variable "bulk_log_compartment_ocids" {
  description = "Compartments to switch service logs on in bulk: every VCN gets a flow log and every bucket an Object Storage write log, into abstract-security. Resources created later are covered when the stack is applied again."
  type        = list(string)
  default     = []
}

variable "bulk_log_compartments_csv" {
  description = "Same as bulk_log_compartment_ocids, comma-separated (used by the Resource Manager form)."
  type        = string
  default     = ""
}

variable "bulk_skip_compartments_csv" {
  description = "Compartments to leave out of the bulk switches, comma-separated OCIDs. Everything below them is left out too."
  type        = string
  default     = ""
}

variable "bulk_vcn_flow_logs" {
  description = "Bulk: one flow log per VCN (category vcn: every subnet and VNIC in it)."
  type        = bool
  default     = true
}

variable "bulk_flow_capture_filter_ocid" {
  description = "Bulk: capture filter (type flow log) applied to every bulk VCN flow log, to sample or drop traffic before it is written. Empty = no filter: every flow is logged."
  type        = string
  default     = ""
}

variable "bulk_bucket_write_logs" {
  description = "Bulk: an Object Storage write log on every bucket."
  type        = bool
  default     = true
}

variable "bulk_bucket_read_logs" {
  description = "Bulk: an Object Storage read log on every bucket. Busy buckets make this large; leave off unless the buckets hold sensitive data."
  type        = bool
  default     = false
}

variable "bulk_flow_logs_to_stream" {
  description = "Bulk: put the VCN flow logs in abstract-security-stream instead of abstract-security (needs enable_streaming)."
  type        = bool
  default     = false
}

variable "bulk_include_child_compartments" {
  description = "Bulk: also cover every active compartment below the listed ones, at any depth. List the root compartment to cover the whole tenancy."
  type        = bool
  default     = false
}

variable "bulk_skip_logged_resources" {
  description = "Bulk: leave out a resource whose log already exists in another log group, because OCI allows one log per resource and category. Abstract still reads that log. Turn off only if listing the tenancy's log groups or subnets is refused."
  type        = bool
  default     = true
}

variable "bulk_vault_logs" {
  description = "Bulk: cryptographic operations log on every Vault."
  type        = bool
  default     = false
}

variable "bulk_load_balancer_logs" {
  description = "Bulk: access and error logs on every load balancer."
  type        = bool
  default     = false
}

variable "bulk_waf_logs" {
  description = "Bulk: the WAF log on every web application firewall."
  type        = bool
  default     = false
}

variable "bulk_network_firewall_logs" {
  description = "Bulk: threat and URL logs on every Network Firewall, pulled. The traffic log is added only with enable_streaming, and goes to the stream."
  type        = bool
  default     = false
}

variable "bulk_api_gateway_logs" {
  description = "Bulk: access and execution logs on every API Gateway deployment."
  type        = bool
  default     = false
}

variable "bulk_functions_logs" {
  description = "Bulk: the invocation log on every Functions application."
  type        = bool
  default     = false
}

variable "bulk_dns_resolver_logs" {
  description = "Bulk: query log on every private DNS resolver. Busy VCNs make this large."
  type        = bool
  default     = false
}

variable "bulk_oke_api_logs" {
  description = "Bulk: Kubernetes API server log on every OKE cluster."
  type        = bool
  default     = false
}

variable "bulk_vpn_logs" {
  description = "Bulk: the Site-to-Site VPN log on every IPSec connection."
  type        = bool
  default     = false
}

# ---------------------------------------------------------------- streaming

variable "enable_streaming" {
  description = "Create the stream, the Connector Hub connector and their policies. Streaming is billed; see README."
  type        = bool
  default     = false
}

variable "stream_compartment_ocid" {
  description = "Compartment for the stream and the streaming policies. Empty = compartment_ocid."
  type        = string
  default     = ""
}

variable "stream_partitions" {
  description = "Stream partitions. One partition takes about 1 MB/s written. Cannot change after creation."
  type        = number
  default     = 1
  validation {
    condition     = var.stream_partitions >= 1 && floor(var.stream_partitions) == var.stream_partitions
    error_message = "stream_partitions must be a whole number of at least 1."
  }
}

variable "stream_retention_hours" {
  description = "Stream retention, 24 to 168 hours. Cannot change after creation."
  type        = number
  default     = 24
  validation {
    condition     = var.stream_retention_hours >= 24 && var.stream_retention_hours <= 168
    error_message = "stream_retention_hours must be between 24 and 168."
  }
}

variable "connector_filter" {
  description = "Optional Connector Hub log filter for the main stream: only records that match are sent, for example data.action = 'REJECT'. Empty = every record. A record that is filtered out never reaches Abstract."
  type        = string
  default     = ""
}

variable "extra_streams" {
  description = <<-EOT
    More streams, each with its own log group, connector and Connector Hub policy, keyed by a short name (lower case, digits, hyphens).
    Point a service log at one with log_group = "<key>". Each entry:
      partitions      1 by default; cannot change after creation
      retention_hours 24 to 168, 24 by default; cannot change after creation
      filter          optional Connector Hub log filter for this stream only
    Needs enable_streaming.
  EOT
  type = map(object({
    partitions      = optional(number, 1)
    retention_hours = optional(number, 24)
    filter          = optional(string, "")
  }))
  default = {}
  validation {
    condition     = alltrue([for k, v in var.extra_streams : can(regex("^[a-z0-9][a-z0-9-]*$", k)) && !contains(["pull", "stream"], k)])
    error_message = "extra_streams keys must be lower case letters, digits and hyphens, and not pull or stream."
  }
  validation {
    condition     = alltrue([for k, v in var.extra_streams : v.partitions >= 1 && v.retention_hours >= 24 && v.retention_hours <= 168])
    error_message = "Each extra stream needs at least 1 partition and a retention of 24 to 168 hours."
  }
}

# ---------------------------------------------------------------- Cloud Guard (tenancy-wide, default off)

variable "enable_cloud_guard" {
  description = "Enable Cloud Guard for the tenancy. A tenancy-wide decision; leave false if it is already enabled, and in a free tenancy, where Oracle does not offer it. Once this stack has enabled it, leave it on: switching it off here deletes the root target, and Cloud Guard stops detecting."
  type        = bool
  default     = false
}

variable "cloud_guard_reporting_region" {
  description = "Cloud Guard reporting region. Empty = the home region. Cannot be changed later without disabling Cloud Guard."
  type        = string
  default     = ""
}

variable "cloud_guard_create_root_target" {
  description = "With enable_cloud_guard: create the root compartment target with the three Oracle-managed detector recipes."
  type        = bool
  default     = true
}

# ---------------------------------------------------------------- Vulnerability Scanning (default off)

variable "enable_vss_scanning" {
  description = "Create a host scan recipe and a target for one compartment in this region, plus the scanning service policy."
  type        = bool
  default     = false
}

variable "vss_scanned_compartment_ocid" {
  description = "Compartment whose hosts are scanned. Empty = compartment_ocid."
  type        = string
  default     = ""
}

variable "vss_agent_scan_level" {
  description = "Agent-based scan level: NONE or STANDARD."
  type        = string
  default     = "STANDARD"
  validation {
    condition     = contains(["NONE", "STANDARD"], var.vss_agent_scan_level)
    error_message = "vss_agent_scan_level must be NONE or STANDARD."
  }
}

variable "vss_port_scan_level" {
  description = "Port scan level: NONE, LIGHT or STANDARD."
  type        = string
  default     = "STANDARD"
  validation {
    condition     = contains(["NONE", "LIGHT", "STANDARD"], var.vss_port_scan_level)
    error_message = "vss_port_scan_level must be NONE, LIGHT or STANDARD."
  }
}

variable "vss_schedule" {
  description = "Scan schedule: DAILY or WEEKLY."
  type        = string
  default     = "DAILY"
  validation {
    condition     = contains(["DAILY", "WEEKLY"], var.vss_schedule)
    error_message = "vss_schedule must be DAILY or WEEKLY."
  }
}

variable "vss_day_of_week" {
  description = "With vss_schedule = WEEKLY: MONDAY ... SUNDAY."
  type        = string
  default     = "SUNDAY"
  validation {
    condition     = contains(["MONDAY", "TUESDAY", "WEDNESDAY", "THURSDAY", "FRIDAY", "SATURDAY", "SUNDAY"], var.vss_day_of_week)
    error_message = "vss_day_of_week must be a day name in capitals, for example SUNDAY."
  }
}
