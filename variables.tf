# ---------------------------------------------------------------- 1. Abstract

variable "abstract_setup" {
  description = "Who does the Abstract side. automatic = this run makes the signing key and creates the configurations through the Abstract API; needs an Abstract API key. manual = nothing is sent to Abstract and no API key is needed: the output handover lists every value to copy into the Abstract form, field by field. connected = the tenancy is already in Abstract and this run only adds to OCI, for example another region or more service logs."
  type        = string
  default     = "automatic"
  validation {
    condition     = contains(["automatic", "manual", "connected"], var.abstract_setup)
    error_message = "abstract_setup must be automatic, manual or connected."
  }
}

variable "abstract_account_id" {
  description = "Abstract account ID the configurations are created in. Needed with abstract_setup = automatic."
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

# Checked in outputs.tf: on Terraform 1.5 a failed validation here prints the value.
variable "abstract_api_key" {
  description = "The Abstract API key itself, used only with abstract_api_key_source = typed_here. It is not in Terraform's state or outputs, but it is in the plan file, and Resource Manager keeps it in the stack and in each of its jobs, where whoever may read them can read it. Use a key that expires in a day and delete it in Abstract after the run. On the command line, use the ABSTRACT_API_KEY environment variable instead."
  type        = string
  default     = ""
  sensitive   = true
}

# Checked in outputs.tf: on Terraform 1.5 a failed validation here prints the value.
variable "abstract_api_key_secret_ocid" {
  description = "OCID of an OCI Vault secret that holds the Abstract API key. Used with abstract_api_key_source = vault_secret. On the command line you can set the ABSTRACT_API_KEY environment variable instead."
  type        = string
  default     = ""
}

variable "secret_compartment_ocid" {
  description = "Resource Manager form only: the compartment whose secrets are listed. Not used by the stack."
  type        = string
  default     = ""
}

variable "configuration_name" {
  description = "Name of the configuration in Abstract. With several tenancies, add the tenancy's name. See when_configuration_exists for a name that is already used."
  type        = string
  default     = "OCI - Pull"
  validation {
    condition     = var.configuration_name != "" && var.configuration_name == trimspace(var.configuration_name)
    error_message = "configuration_name must not be empty, or start or end with a space: Abstract finds the configuration by its exact name."
  }
}

variable "when_configuration_exists" {
  description = "When a configuration with this name is already in Abstract. keep = leave it as it is and print what differs. update = overwrite its sources, log groups, stream OCIDs and user with the choices here, with a new signing key; its name, route, tags, parsers and paused or running state stay. The user needs a free API key slot. A configuration of another tenancy is never touched."
  type        = string
  default     = "keep"
  validation {
    condition     = contains(["keep", "update"], var.when_configuration_exists)
    error_message = "when_configuration_exists must be keep or update."
  }
}

variable "configuration_layout" {
  description = "Configurations to create in Abstract: single (one), service_logs_apart (service logs in their own) or by_source (one per source). A stream always gets its own. All share one signing key."
  type        = string
  default     = "single"
  validation {
    condition     = contains(["single", "service_logs_apart", "by_source"], var.configuration_layout)
    error_message = "configuration_layout must be single, service_logs_apart or by_source."
  }
}

variable "backfill_hours" {
  description = "How far back the first run reads, 1 to 48 hours. Later runs continue where the last one stopped."
  type        = number
  default     = 24
}

variable "abstract_api_url" {
  description = "Abstract API address."
  type        = string
  default     = "https://api.abstractsecurity.app"
}

variable "integration_id" {
  description = "Integration and version to configure."
  type        = string
  default     = "default.oci_security_logs.0_0_1"
}

# ---------------------------------------------------------------- 2. Where in OCI

variable "tenancy_ocid" {
  description = "Tenancy OCID. Resource Manager fills it in."
  type        = string
}

variable "region" {
  description = "Region for the log groups, service logs, stream and alarms, for example us-ashburn-1. Audit is collected from every region whatever you choose here."
  type        = string
}

variable "compartment_ocid" {
  description = "Compartment for the log groups, stream and alarms. Never change it on a stack that was applied: the plan stops."
  type        = string
}

# ---------------------------------------------------------------- 3. Service logs

variable "log_coverage" {
  description = "Where to look for resources to log: none, compartment (log_compartment_ocid only), compartment_tree (that one and everything below it) or tenancy (every compartment)."
  type        = string
  default     = "compartment_tree"
  validation {
    condition     = contains(["none", "compartment", "compartment_tree", "tenancy"], var.log_coverage)
    error_message = "log_coverage must be none, compartment, compartment_tree or tenancy."
  }
}

variable "log_compartment_ocid" {
  description = "With log_coverage = compartment or compartment_tree: the compartment. Empty = compartment_ocid."
  type        = string
  default     = ""
}

variable "more_log_compartments_csv" {
  description = "More compartment OCIDs, comma-separated, covered the same way."
  type        = string
  default     = ""
  validation {
    condition     = alltrue([for c in compact([for x in split(",", var.more_log_compartments_csv) : trimspace(x)]) : can(regex("^ocid1\\.(compartment|tenancy)\\.", c))])
    error_message = "more_log_compartments_csv takes compartment OCIDs (ocid1.compartment...), separated by commas."
  }
}

variable "skip_compartments_csv" {
  description = "Compartments to leave out, comma-separated OCIDs. Everything below them is left out too."
  type        = string
  default     = ""
  validation {
    condition     = alltrue([for c in compact([for x in split(",", var.skip_compartments_csv) : trimspace(x)]) : startswith(c, "ocid1.compartment.")])
    error_message = "skip_compartments_csv takes compartment OCIDs (ocid1.compartment...), separated by commas. To skip everything, use log_coverage = none."
  }
}

variable "log_types" {
  description = "Kinds of service log to switch on: recommended (network flows, bucket writes, Vault, WAF, Network Firewall, load balancers, API Gateway, Kubernetes API, VPN), everything (adds bucket reads, Functions and DNS queries) or choose (the log_... switches)."
  type        = string
  default     = "recommended"
  validation {
    condition     = contains(["recommended", "everything", "choose"], var.log_types)
    error_message = "log_types must be recommended, everything or choose."
  }
}

variable "log_network_flows" {
  description = "With log_types = choose: a flow log on every VCN."
  type        = bool
  default     = true
}

variable "log_bucket_writes" {
  description = "With log_types = choose: writes on every bucket."
  type        = bool
  default     = true
}

variable "log_bucket_reads" {
  description = "With log_types = choose: reads on every bucket. Large on busy buckets."
  type        = bool
  default     = false
}

variable "log_vault" {
  description = "With log_types = choose: key use on every vault."
  type        = bool
  default     = true
}

variable "log_waf" {
  description = "With log_types = choose: every web application firewall."
  type        = bool
  default     = true
}

variable "log_network_firewall" {
  description = "With log_types = choose: threat and URL logs on every Network Firewall. The traffic log is added when stream_busy_logs is on."
  type        = bool
  default     = true
}

variable "log_load_balancer" {
  description = "With log_types = choose: access and error logs on every load balancer."
  type        = bool
  default     = true
}

variable "log_api_gateway" {
  description = "With log_types = choose: access and execution logs on every API Gateway deployment."
  type        = bool
  default     = true
}

variable "log_functions" {
  description = "With log_types = choose: the invocation log on every Functions application."
  type        = bool
  default     = false
}

variable "log_dns_queries" {
  description = "With log_types = choose: queries on every private DNS resolver. Large on busy networks."
  type        = bool
  default     = false
}

variable "log_kubernetes_api" {
  description = "With log_types = choose: the API server log on every OKE cluster."
  type        = bool
  default     = true
}

variable "log_vpn" {
  description = "With log_types = choose: every Site-to-Site VPN connection."
  type        = bool
  default     = true
}

variable "flow_capture_filter_ocid" {
  description = "Capture filter applied to every flow log this stack makes, to sample or drop traffic before it is written. Empty = every flow."
  type        = string
  default     = ""
  validation {
    condition     = var.flow_capture_filter_ocid == "" || startswith(var.flow_capture_filter_ocid, "ocid1.capturefilter.")
    error_message = "flow_capture_filter_ocid must be the OCID of a capture filter (ocid1.capturefilter...)."
  }
}

variable "log_retention_days" {
  description = "Days OCI keeps each service log: 30, 60, 90, 120, 150 or 180. Choose 90 if your auditors use Oracle's compliance script or ask for 90 days."
  type        = number
  default     = 30
}

variable "more_service_logs_json" {
  description = "Service logs of other kinds, as a JSON object: {\"name\": {\"service\": \"filestorage\", \"resource\": \"<OCID>\", \"category\": \"nfslogs\"}}."
  type        = string
  default     = ""
  validation {
    condition     = var.more_service_logs_json == "" || can([for v in values(jsondecode(var.more_service_logs_json)) : "${v.service} ${v.resource} ${v.category}"])
    error_message = "more_service_logs_json must be a JSON object of logs, each with service, resource and category: {\"name\": {\"service\": \"filestorage\", \"resource\": \"OCID\", \"category\": \"nfslogs\"}}."
  }
}

# ---------------------------------------------------------------- 4. More sources

variable "cloud_guard" {
  description = "auto = collect it when it is already enabled. enable = switch it on for the whole tenancy, then collect it; only when it was never enabled, and not in a free tenancy, where Oracle does not offer it. off = leave it out. Once this stack has enabled it, leave it on enable: auto or off then deletes the root target, and Cloud Guard stops detecting."
  type        = string
  default     = "auto"
  validation {
    condition     = contains(["auto", "enable", "off"], var.cloud_guard)
    error_message = "cloud_guard must be auto, enable or off."
  }
}

variable "data_safe" {
  description = "auto = collect it when Data Safe is enabled in this region. on = collect it anyway. off = leave it out."
  type        = string
  default     = "auto"
  validation {
    condition     = contains(["auto", "on", "off"], var.data_safe)
    error_message = "data_safe must be auto, on or off."
  }
}

variable "collect_vulnerability_scanning" {
  description = "Vulnerability Scanning results. Returns nothing until a scan recipe and target exist."
  type        = bool
  default     = true
}

variable "scan_hosts" {
  description = "Also create a daily host scan recipe and target, with the policy the scanning service needs."
  type        = bool
  default     = false
}

variable "scan_compartment_ocid" {
  description = "With scan_hosts: compartment whose hosts are scanned. Empty = compartment_ocid."
  type        = string
  default     = ""
}

variable "collect_bastion" {
  description = "Bastion sessions. Returns nothing until a bastion exists."
  type        = bool
  default     = true
}

# ---------------------------------------------------------------- 5. Streaming

variable "stream_busy_logs" {
  description = "Send flow logs and Network Firewall traffic through OCI Streaming instead of pulling them, with a second configuration in Abstract. Billed by OCI. Needs at least one such log."
  type        = bool
  default     = false
}

variable "stream_partitions" {
  description = "Stream partitions, about 1 MB/s each. Cannot change after creation."
  type        = number
  default     = 1
}

variable "stream_retention_hours" {
  description = "Hours the stream keeps a record, 24 to 168. Cannot change after creation."
  type        = number
  default     = 24
}

variable "stream_filter" {
  description = "Connector Hub condition for the stream: only records that match are sent, for example data.action = 'REJECT'. Empty sends every record."
  type        = string
  default     = ""
}

variable "other_log_groups_csv" {
  description = "With stream_busy_logs: names of your other log groups Abstract should keep reading, comma-separated. Without a stream every group is read."
  type        = string
  default     = ""

  # Said here, because the OCID of a new stream is known only after OCI has made it: a later check would stop half way.
  validation {
    condition     = !anytrue([for g in split(",", var.other_log_groups_csv) : startswith(lower(trimspace(g)), "abstract-security-stream")])
    error_message = "Take abstract-security-stream out of other_log_groups_csv. Its logs arrive through the stream, so pulling the group too would bring every event twice."
  }
}

# ---------------------------------------------------------------- 6. Alarms

variable "create_alarms" {
  description = "Create alarms and a Notifications topic that mail you when collection stops."
  type        = bool
  default     = false
}

variable "alert_emails_csv" {
  description = "Addresses that get the alarms, comma-separated. Each must confirm the mail it receives."
  type        = string
  default     = ""
  validation {
    condition     = alltrue([for e in compact([for x in split(",", var.alert_emails_csv) : trimspace(x)]) : can(regex("^[^@ ]+@[^@ ]+\\.[^@ ]+$", e))])
    error_message = "alert_emails_csv takes email addresses, separated by commas."
  }
}

variable "watch_identity_changes" {
  description = "With create_alarms: also mail changes to users, API keys, groups and policies."
  type        = bool
  default     = false
}

variable "watch_network_changes" {
  description = "With create_alarms: also mail changes to networks, route tables, security lists, security groups and gateways in this region."
  type        = bool
  default     = false
}

variable "watch_cloud_guard_problems" {
  description = "With create_alarms: also mail every Cloud Guard problem that is detected, dismissed or remediated. Needs Cloud Guard."
  type        = bool
  default     = false
}

# ---------------------------------------------------------------- 7. Access

variable "identity" {
  description = "create = make the group and the read-only user. existing = use a group and user you made, for example in another identity domain."
  type        = string
  default     = "create"
  validation {
    condition     = contains(["create", "existing"], var.identity)
    error_message = "identity must be create or existing."
  }
}

variable "user_email" {
  description = "Shared mailbox for the new user (OCI sends API key notices to it). Must be unique in the tenancy."
  type        = string
  default     = ""
}

variable "existing_user_ocid" {
  description = "With identity = existing: the user, by OCID, or by name when it is in the Default domain. It must be in the group and have a free API key slot."
  type        = string
  default     = ""
}

variable "existing_group_ocid" {
  description = "With identity = existing: the group, by OCID, when it is in the Default domain. It replaces group_name."
  type        = string
  default     = ""
  validation {
    condition     = var.existing_group_ocid == "" || startswith(var.existing_group_ocid, "ocid1.group.")
    error_message = "existing_group_ocid must be a group OCID (ocid1.group...). To give a name, use group_name."
  }
}

variable "identity_domain_ocid" {
  description = "With identity = existing: the group's identity domain, by OCID. It replaces identity_domain_name."
  type        = string
  default     = ""
  validation {
    condition     = var.identity_domain_ocid == "" || startswith(var.identity_domain_ocid, "ocid1.domain.")
    error_message = "identity_domain_ocid must be a domain OCID (ocid1.domain...). To give a name, use identity_domain_name."
  }
}

variable "identity_domain_name" {
  description = "With identity = existing: the group's identity domain, when it is not Default."
  type        = string
  default     = ""
}

variable "group_name" {
  description = "Name of the group. With identity = create it must not exist yet."
  type        = string
  default     = "AbstractSecurity"
}

variable "user_name" {
  description = "Name of the new user. It must not exist yet. Never change it on a stack that was applied: OCI then deletes the user with its key, and collection stops."
  type        = string
  default     = "abstract-security"
}

variable "create_policies" {
  description = "Create the read-only policies. Set false only with identity = existing, when the group already has them, for example in the stack of a second region."
  type        = bool
  default     = true
}

variable "create_compartment_policies" {
  description = "Create the policies for streaming and for the host scan (AbstractSecurityStreaming and AbstractSecurityScanning) when those are on. Set false in the stack of a second region that uses the same compartments: the first stack made them, and a policy name is unique in its compartment."
  type        = bool
  default     = true
}

# Checked in outputs.tf: on Terraform 1.5 a failed validation here prints the value.
variable "api_public_key_pem" {
  description = "With identity = create, for abstract_setup = manual: the PUBLIC half of a signing key you made (BEGIN PUBLIC KEY), added to the new user so the handover sheet shows its fingerprint. Empty = add a key in the OCI Console later. Once Abstract uses the key, leave it here: emptying this deletes the key in OCI. Never put the private key here."
  type        = string
  default     = ""
}

variable "policy_layout" {
  description = "single = one policy, AbstractSecurityPolicy. by_source = one policy per source, with the same access."
  type        = string
  default     = "single"
}

variable "log_group_layout" {
  description = "single = one log group, abstract-security. by_service = one per kind of log, so access and retention can be managed separately."
  type        = string
  default     = "single"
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

# ---------------------------------------------------------------- command line only

variable "config_file_profile" {
  description = "CLI only: profile in ~/.oci/config. Leave null in Resource Manager and Cloud Shell."
  type        = string
  default     = null
}

variable "oci_cli_auth" {
  description = "CLI only: sign-in method for the OCI CLI when it is not an API key profile."
  type        = string
  default     = ""
}

variable "run_again" {
  description = "Runs the Abstract step once more although nothing else changed, for example after the configuration was deleted in Abstract. Type any word or date, and leave it there: each change of this text, clearing it too, runs the step once and needs an Abstract API key."
  type        = string
  default     = ""
}

variable "stream_is_shared" {
  description = "Only for a hub tenancy: another configuration in Abstract reads the stream of oci-source-shared-stream-hub, which carries only the logs of other tenancies. Without this the run stops, because it takes that stream for this tenancy's own. Ignored with stream_busy_logs."
  type        = bool
  default     = false
}
