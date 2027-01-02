# Configuration reference

## The Abstract Security form

Oracle Cloud Infrastructure Security Logs, the released Global integration.

| Field | Required | Default | Notes |
|---|---|---|---|
| Connect: Tenancy OCID | yes |  | ocid1.tenancy.oc1... |
| Connect: User OCID | yes |  | The read-only user that owns the API key (ocid1.user.oc1...). |
| Connect: Key fingerprint | yes |  | aa:bb:...:ff as shown next to the API key. Checked against the uploaded key. |
| Connect: API signing private key (PEM) | yes |  | The private key downloaded with the API key, as-is. |
| Connect: Home region | yes |  | From the configuration file preview, for example us-ashburn-1. |
| Collect: Sources | no | Audit and identity sign-ins; Cloud Guard problems and sightings; Service logs (Object Storage, Vault, WAF, firewall, load balancer...) | Each source needs its policy statement; validation names any that is missing. Choices: Audit and identity sign-ins; Cloud Guard problems and sightings; Service logs (Object Storage, Vault, WAF, firewall, load balancer...); Vulnerability Scanning; Data Safe; Bastion sessions. |
| Collect: Service log groups | no |  | Optional. Log group names to collect, comma-separated. Empty collects every group that holds logs. |
| Collect: Stream OCIDs | no |  | Optional. OCI Streaming stream OCIDs, comma-separated, for VCN flow logs and other high-volume logs. Filled in, the streams are read. |
| Collect: Backfill (hours) | no | 24 | First run reads this far back (1-48). |

## oci-connect-abstract-tenancy

[Template page](../modules/connect/README.md). 27 options.

| Option | Default | Form section | What it does |
|---|---|---|---|
| `tenancy_ocid` | required | CLI only, or filled in for you | Tenancy OCID. Resource Manager fills it in. |
| `user_ocid` | required | Step 2 of 4. The read-only OCI user | OCID of the read-only user abstract-security (output user_ocid of the tenancy template). It needs a free API key slot: OCI allows three. |
| `home_region` | required | Step 2 of 4. The read-only OCI user | The tenancy's home region, for example us-ashburn-1 (output home_region of the tenancy template). |
| `config_file_profile` | `null` | CLI only, or filled in for you | CLI only: profile in ~/.oci/config of an administrator who can add an API key to the user. Leave null in Resource Manager and Cloud Shell. |
| `oci_cli_auth` | `""` | CLI only, or filled in for you | Sign-in method for the OCI CLI, when it is not an API key profile. Leave empty in Cloud Shell. |
| `abstract_account_id` | `""` | Step 1 of 4. Abstract: your account, your API key and the configuration name | Abstract account ID the configuration is created in. |
| `secret_compartment_ocid` | `""` | Step 1 of 4. Abstract: your account, your API key and the configuration name | Resource Manager form only: the compartment whose secrets the next field lists. |
| `abstract_api_key_source` | `"vault_secret"` | Step 1 of 4. Abstract: your account, your API key and the configuration name | Where the Abstract API key comes from. vault_secret = the OCI Vault secret in abstract_api_key_secret_ocid or, on the command line, the ABSTRACT_API_KEY environment variable. typed_here = the value of abstract_api_key. none = no key, for a later change that touches only OCI. |
| `abstract_api_key` | `""` | Step 1 of 4. Abstract: your account, your API key and the configuration name | The Abstract API key itself, used only with abstract_api_key_source = typed_here. It is not in Terraform's state or outputs, but it is in the plan file, and Resource Manager keeps it in the stack and in each of its jobs, where whoever may read them can read it. Use a key that expires in a day and delete it in Abstract after the run. On the command line, use the ABSTRACT_API_KEY environment variable instead. |
| `abstract_api_key_secret_ocid` | `""` | Step 1 of 4. Abstract: your account, your API key and the configuration name | OCID of an OCI Vault secret that holds the Abstract API key. Used with abstract_api_key_source = vault_secret. On the command line you can set the ABSTRACT_API_KEY environment variable instead. |
| `abstract_api_url` | `"https://api.abstractsecurity.app"` | Step 1 of 4. Abstract: your account, your API key and the configuration name | Abstract API address. |
| `integration_id` | `"default.oci_security_logs.0_0_1"` | CLI only, or filled in for you | Integration and version to configure. Used only when a configuration is created: an update never changes the version. |
| `configuration_name` | `"Oracle Cloud Infrastructure"` | Step 1 of 4. Abstract: your account, your API key and the configuration name | Name of the configuration in Abstract. With several tenancies, use the tenancy's name. See when_configuration_exists for a name that is already used. |
| `when_configuration_exists` | `"keep"` | Step 1 of 4. Abstract: your account, your API key and the configuration name | What to do when a configuration with this name is already in Abstract. keep = leave it exactly as it is and print what differs; the run stops when that configuration would miss a stream or log group given here, or when its user no longer exists. update = overwrite its sources, log groups, stream OCIDs and user with the values here; its name, route, tags, parsers and paused or running state stay. An update needs a new signing key, because Abstract never gives a stored key back, so the user needs a free API key slot. A configuration of another tenancy is never touched. |
| `run_again` | `""` | Step 1 of 4. Abstract: your account, your API key and the configuration name | Runs the Abstract step once more although nothing else changed, for example after the configuration was deleted in Abstract. Type any word or date, and leave it there: each change of this text, clearing it too, runs the step once and needs an Abstract API key. |
| `enabled` | `true` | CLI only, or filled in for you | Run the script. The quick start sets it false when the Abstract side is done by hand. |
| `configuration_layout` | `"single"` | Step 1 of 4. Abstract: your account, your API key and the configuration name | How the sources are split over configurations: single (one), service_logs_apart (service logs in a second one) or by_source (one each, named '<name> - <source>'). All of them share one signing key. Each can have its own route, status and pause switch in Abstract. Changing it later adds configurations and removes none. |
| `collect_audit` | `true` | Step 3 of 4. What to collect (used when a configuration is created, or updated with update) | Audit, with identity sign-ins. Used when the configuration is created, or updated with when_configuration_exists = update. |
| `collect_cloud_guard` | `true` | Step 3 of 4. What to collect (used when a configuration is created, or updated with update) | Cloud Guard problems and sightings. Turn it off while Cloud Guard is not enabled: validation fails. Used when the configuration is created, or updated with when_configuration_exists = update. |
| `collect_service_logs` | `true` | Step 3 of 4. What to collect (used when a configuration is created, or updated with update) | Service logs through Logging Search. Used when the configuration is created, or updated with when_configuration_exists = update. |
| `collect_vulnerability_scanning` | `false` | Step 3 of 4. What to collect (used when a configuration is created, or updated with update) | Vulnerability Scanning results. Used when the configuration is created, or updated with when_configuration_exists = update. |
| `collect_data_safe` | `false` | Step 3 of 4. What to collect (used when a configuration is created, or updated with update) | Data Safe audit events and alerts. Used when the configuration is created, or updated with when_configuration_exists = update. |
| `collect_bastion` | `false` | Step 3 of 4. What to collect (used when a configuration is created, or updated with update) | Bastion sessions. Used when the configuration is created, or updated with when_configuration_exists = update. |
| `service_log_groups` | `""` | Step 3 of 4. What to collect (used when a configuration is created, or updated with update) | Log group names to pull, comma-separated. Empty reads every log group. Required with stream_ocids, without the group that is streamed, unless stream_is_shared is true. Used when the configuration is created, or updated with when_configuration_exists = update. |
| `stream_ocids` | `""` | Step 4 of 4. Streams (only for logs too busy to pull) | Stream OCIDs, comma-separated (output stream_ocids of the tenancy template). Creates a second configuration that reads only the streams. Used when the configuration is created, or updated with when_configuration_exists = update. |
| `stream_is_shared` | `false` | Step 4 of 4. Streams (only for logs too busy to pull) | The streams in stream_ocids carry only the logs of other tenancies: the stream of oci-source-shared-stream-hub. This tenancy's own log groups may then be pulled beside them, all of them too. Leave it false for a stream that this tenancy writes to. |
| `backfill_hours` | `24` | Step 3 of 4. What to collect (used when a configuration is created, or updated with update) | How far back the first run reads, 1 to 48 hours. Later runs continue where the last one stopped. |

| Output | What it is |
|---|---|
| `configurations` | Names of the configurations in Abstract. Their status and the key fingerprint are in the apply log and in Abstract. |
| `sources` | Sources this stack asks for. A configuration that was already there keeps its own unless when_configuration_exists = update. |

## oci-monitor-collection-region

[Template page](../modules/monitoring/README.md). 25 options.

| Option | Default | Form section | What it does |
|---|---|---|---|
| `tenancy_ocid` | required | CLI only, or filled in for you | Tenancy OCID. |
| `region` | required | Where | Region to watch. Run once per region that Abstract collects from. |
| `config_file_profile` | `null` | CLI only, or filled in for you | CLI only: profile in ~/.oci/config. Leave null in Resource Manager. |
| `compartment_ocid` | `""` | Where | Compartment for the topics and alarms. Empty = the root compartment. |
| `metric_compartment_ocid` | `""` | Where | Compartment whose metrics are watched. Empty = the whole tenancy. Set it only when you cannot read metrics in the root compartment; Audit searches are then not visible, so set alarm_audit_not_read = false. |
| `enabled` | `true` | CLI only, or filled in for you | Create the topics and alarms. The quick start sets it false when no alarms are wanted. |
| `alert_emails` | `[]` | CLI only, or filled in for you | Addresses that get the alerts. Each must confirm its subscription. |
| `alert_emails_csv` | `""` | Who is told | Same as alert_emails, comma-separated (used by the Resource Manager form). |
| `topic_name` | `"abstract-security-alerts"` | Who is told | Prefix of the Notifications topics. Topic names are unique in a tenancy, so the region is appended. |
| `alarm_audit_not_read` | `true` | Pulled sources | Alarm when nobody has searched Audit in this region for an hour: the sign that pulling has stopped. |
| `alarm_service_logs_silent` | `true` | Pulled sources | Alarm when no service log writes to the pulled log group. Turn off in a region with little traffic. |
| `service_logs_silent_hours` | `6` | Pulled sources | Hours of silence before the service log alarm fires, 1 to 12. |
| `log_group_name` | `"abstract-security"` | Pulled sources | Name of the pulled log group. abstract-security* matches several. |
| `watch_streaming` | `false` | Streaming | Add the Connector Hub and Streaming alarms. Tick it only in a region where the tenancy template ran with enable_streaming. |
| `stream_ocids` | `""` | Streaming | Streams to watch, comma-separated (output stream_ocids of the tenancy template). Empty = every stream in the tenancy, so a stream of another team that nobody reads raises the alarm too. |
| `connector_name_pattern` | `"abstract-security*"` | Streaming | Connectors to watch, by name; * matches anything. |
| `connector_lag_minutes` | `30` | Streaming | Age in minutes of the newest delivered record before the connector counts as behind. |
| `stream_retention_hours` | `24` | Streaming | Retention of the stream, quoted in the alert text. |
| `watch_identity_changes` | `false` | Change notices | Mail changes to users, API keys, groups, policies and identity providers in the tenancy. Turn on in one region's run only. |
| `watch_network_changes` | `false` | Change notices | Mail changes to networks, route tables, security lists, security groups and gateways in this region. Covers what CIS OCI Foundations asks to be told about. Can be frequent where networks are built by automation. |
| `watch_cloud_guard_problems` | `false` | Change notices | Mail every Cloud Guard problem that is detected, dismissed or remediated. Needs Cloud Guard, reporting to the home region. Turn on in one region's run only. |
| `repeat_notification` | `"PT4H"` | CLI only, or filled in for you | How often a firing alarm repeats its message, ISO 8601. |
| `freeform_tags` | `{}` | CLI only, or filled in for you | Extra freeform tags for every resource. |
| `defined_tags` | `{}` | CLI only, or filled in for you | Defined tags for everything this stack makes that can carry one, as "namespace.key" = "value". The tag namespace and key must exist. Needed when your tenancy demands a tag. Taking a tag out here later leaves it on what was made. |
| `defined_tags_text` | `""` | Where | Same as defined_tags, as text for the Resource Manager form: namespace.key=value, separated by commas. Both are used together. A value that holds a comma goes in defined_tags. |

| Output | What it is |
|---|---|
| `alarms` | Alarms created, by name. |
| `topic_ocid` | Notifications topic for the alarms. Add a Slack, PagerDuty or HTTPS subscription to it if email is not enough. |
| `identity_topic_ocid` | Notifications topic for identity changes, in the home region. |
| `cloud_guard_topic_ocid` | Notifications topic for Cloud Guard problems, in the home region. |
| `rules` | Event rules created, by name. |
| `next_steps` | What is left to do by hand. |

## oci-quickstart-security-logs-tenancy

[Template page](../README.md). 71 options.

| Option | Default | Form section | What it does |
|---|---|---|---|
| `abstract_setup` | `"automatic"` | Step 1 of 7. Abstract: your account, your API key and the configuration name | Who does the Abstract side. automatic = this run makes the signing key and creates the configurations through the Abstract API; needs an Abstract API key. manual = nothing is sent to Abstract and no API key is needed: the output handover lists every value to copy into the Abstract form, field by field. connected = the tenancy is already in Abstract and this run only adds to OCI, for example another region or more service logs. |
| `abstract_account_id` | `""` | Step 1 of 7. Abstract: your account, your API key and the configuration name | Abstract account ID the configurations are created in. Needed with abstract_setup = automatic. |
| `abstract_api_key_source` | `"vault_secret"` | Step 1 of 7. Abstract: your account, your API key and the configuration name | Where the Abstract API key comes from. vault_secret = the OCI Vault secret in abstract_api_key_secret_ocid or, on the command line, the ABSTRACT_API_KEY environment variable. typed_here = the value of abstract_api_key. none = no key, for a later change that touches only OCI. |
| `abstract_api_key` | `""` | Step 1 of 7. Abstract: your account, your API key and the configuration name | The Abstract API key itself, used only with abstract_api_key_source = typed_here. It is not in Terraform's state or outputs, but it is in the plan file, and Resource Manager keeps it in the stack and in each of its jobs, where whoever may read them can read it. Use a key that expires in a day and delete it in Abstract after the run. On the command line, use the ABSTRACT_API_KEY environment variable instead. |
| `abstract_api_key_secret_ocid` | `""` | Step 1 of 7. Abstract: your account, your API key and the configuration name | OCID of an OCI Vault secret that holds the Abstract API key. Used with abstract_api_key_source = vault_secret. On the command line you can set the ABSTRACT_API_KEY environment variable instead. |
| `secret_compartment_ocid` | `""` | Step 1 of 7. Abstract: your account, your API key and the configuration name | Resource Manager form only: the compartment whose secrets are listed. Not used by the stack. |
| `configuration_name` | `"OCI - Pull"` | Step 1 of 7. Abstract: your account, your API key and the configuration name | Name of the configuration in Abstract. With several tenancies, add the tenancy's name. See when_configuration_exists for a name that is already used. |
| `when_configuration_exists` | `"keep"` | Step 1 of 7. Abstract: your account, your API key and the configuration name | When a configuration with this name is already in Abstract. keep = leave it as it is and print what differs. update = overwrite its sources, log groups, stream OCIDs and user with the choices here, with a new signing key; its name, route, tags, parsers and paused or running state stay. The user needs a free API key slot. A configuration of another tenancy is never touched. |
| `configuration_layout` | `"single"` | Step 1 of 7. Abstract: your account, your API key and the configuration name | Configurations to create in Abstract: single (one), service_logs_apart (service logs in their own) or by_source (one per source). A stream always gets its own. All share one signing key. |
| `backfill_hours` | `24` | Step 1 of 7. Abstract: your account, your API key and the configuration name | How far back the first run reads, 1 to 48 hours. Later runs continue where the last one stopped. |
| `abstract_api_url` | `"https://api.abstractsecurity.app"` | Step 1 of 7. Abstract: your account, your API key and the configuration name | Abstract API address. |
| `integration_id` | `"default.oci_security_logs.0_0_1"` | CLI only, or filled in for you | Integration and version to configure. |
| `tenancy_ocid` | required | CLI only, or filled in for you | Tenancy OCID. Resource Manager fills it in. |
| `region` | required | Step 2 of 7. Region and compartment (choose once: hard to change later) | Region for the log groups, service logs, stream and alarms, for example us-ashburn-1. Audit is collected from every region whatever you choose here. |
| `compartment_ocid` | required | Step 2 of 7. Region and compartment (choose once: hard to change later) | Compartment for the log groups, stream and alarms. Never change it on a stack that was applied: the plan stops. |
| `log_coverage` | `"compartment_tree"` | Step 3 of 7. Service logs (OCI writes none of these until somebody enables them) | Where to look for resources to log: none, compartment (log_compartment_ocid only), compartment_tree (that one and everything below it) or tenancy (every compartment). |
| `log_compartment_ocid` | `""` | Step 3 of 7. Service logs (OCI writes none of these until somebody enables them) | With log_coverage = compartment or compartment_tree: the compartment. Empty = compartment_ocid. |
| `more_log_compartments_csv` | `""` | Step 3 of 7. Service logs (OCI writes none of these until somebody enables them) | More compartment OCIDs, comma-separated, covered the same way. |
| `skip_compartments_csv` | `""` | Step 3 of 7. Service logs (OCI writes none of these until somebody enables them) | Compartments to leave out, comma-separated OCIDs. Everything below them is left out too. |
| `log_types` | `"recommended"` | Step 3 of 7. Service logs (OCI writes none of these until somebody enables them) | Kinds of service log to switch on: recommended (network flows, bucket writes, Vault, WAF, Network Firewall, load balancers, API Gateway, Kubernetes API, VPN), everything (adds bucket reads, Functions and DNS queries) or choose (the log_... switches). |
| `log_network_flows` | `true` | Step 3 of 7. Service logs (OCI writes none of these until somebody enables them) | With log_types = choose: a flow log on every VCN. |
| `log_bucket_writes` | `true` | Step 3 of 7. Service logs (OCI writes none of these until somebody enables them) | With log_types = choose: writes on every bucket. |
| `log_bucket_reads` | `false` | Step 3 of 7. Service logs (OCI writes none of these until somebody enables them) | With log_types = choose: reads on every bucket. Large on busy buckets. |
| `log_vault` | `true` | Step 3 of 7. Service logs (OCI writes none of these until somebody enables them) | With log_types = choose: key use on every vault. |
| `log_waf` | `true` | Step 3 of 7. Service logs (OCI writes none of these until somebody enables them) | With log_types = choose: every web application firewall. |
| `log_network_firewall` | `true` | Step 3 of 7. Service logs (OCI writes none of these until somebody enables them) | With log_types = choose: threat and URL logs on every Network Firewall. The traffic log is added when stream_busy_logs is on. |
| `log_load_balancer` | `true` | Step 3 of 7. Service logs (OCI writes none of these until somebody enables them) | With log_types = choose: access and error logs on every load balancer. |
| `log_api_gateway` | `true` | Step 3 of 7. Service logs (OCI writes none of these until somebody enables them) | With log_types = choose: access and execution logs on every API Gateway deployment. |
| `log_functions` | `false` | Step 3 of 7. Service logs (OCI writes none of these until somebody enables them) | With log_types = choose: the invocation log on every Functions application. |
| `log_dns_queries` | `false` | Step 3 of 7. Service logs (OCI writes none of these until somebody enables them) | With log_types = choose: queries on every private DNS resolver. Large on busy networks. |
| `log_kubernetes_api` | `true` | Step 3 of 7. Service logs (OCI writes none of these until somebody enables them) | With log_types = choose: the API server log on every OKE cluster. |
| `log_vpn` | `true` | Step 3 of 7. Service logs (OCI writes none of these until somebody enables them) | With log_types = choose: every Site-to-Site VPN connection. |
| `flow_capture_filter_ocid` | `""` | Step 3 of 7. Service logs (OCI writes none of these until somebody enables them) | Capture filter applied to every flow log this stack makes, to sample or drop traffic before it is written. Empty = every flow. |
| `log_retention_days` | `30` | Step 3 of 7. Service logs (OCI writes none of these until somebody enables them) | Days OCI keeps each service log: 30, 60, 90, 120, 150 or 180. Choose 90 if your auditors use Oracle's compliance script or ask for 90 days. |
| `more_service_logs_json` | `""` | Step 3 of 7. Service logs (OCI writes none of these until somebody enables them) | Service logs of other kinds, as a JSON object: {"name": {"service": "filestorage", "resource": "<OCID>", "category": "nfslogs"}}. |
| `cloud_guard` | `"auto"` | Step 4 of 7. More sources (Audit and sign-ins are always collected, from every region) | auto = collect it when it is already enabled. enable = switch it on for the whole tenancy, then collect it; only when it was never enabled, and not in a free tenancy, where Oracle does not offer it. off = leave it out. Once this stack has enabled it, leave it on enable: auto or off then deletes the root target, and Cloud Guard stops detecting. |
| `data_safe` | `"auto"` | Step 4 of 7. More sources (Audit and sign-ins are always collected, from every region) | auto = collect it when Data Safe is enabled in this region. on = collect it anyway. off = leave it out. |
| `collect_vulnerability_scanning` | `true` | Step 4 of 7. More sources (Audit and sign-ins are always collected, from every region) | Vulnerability Scanning results. Returns nothing until a scan recipe and target exist. |
| `scan_hosts` | `false` | Step 4 of 7. More sources (Audit and sign-ins are always collected, from every region) | Also create a daily host scan recipe and target, with the policy the scanning service needs. |
| `scan_compartment_ocid` | `""` | Step 4 of 7. More sources (Audit and sign-ins are always collected, from every region) | With scan_hosts: compartment whose hosts are scanned. Empty = compartment_ocid. |
| `collect_bastion` | `true` | Step 4 of 7. More sources (Audit and sign-ins are always collected, from every region) | Bastion sessions. Returns nothing until a bastion exists. |
| `stream_busy_logs` | `false` | Step 5 of 7. Streaming, only for logs too busy to pull (leave it off for a first run) | Send flow logs and Network Firewall traffic through OCI Streaming instead of pulling them, with a second configuration in Abstract. Billed by OCI. Needs at least one such log. |
| `stream_partitions` | `1` | Step 5 of 7. Streaming, only for logs too busy to pull (leave it off for a first run) | Stream partitions, about 1 MB/s each. Cannot change after creation. |
| `stream_retention_hours` | `24` | Step 5 of 7. Streaming, only for logs too busy to pull (leave it off for a first run) | Hours the stream keeps a record, 24 to 168. Cannot change after creation. |
| `stream_filter` | `""` | Step 5 of 7. Streaming, only for logs too busy to pull (leave it off for a first run) | Connector Hub condition for the stream: only records that match are sent, for example data.action = 'REJECT'. Empty sends every record. |
| `other_log_groups_csv` | `""` | Step 5 of 7. Streaming, only for logs too busy to pull (leave it off for a first run) | With stream_busy_logs: names of your other log groups Abstract should keep reading, comma-separated. Without a stream every group is read. |
| `create_alarms` | `false` | Step 6 of 7. Alarms and change notices by email (recommended for production) | Create alarms and a Notifications topic that mail you when collection stops. |
| `alert_emails_csv` | `""` | Step 6 of 7. Alarms and change notices by email (recommended for production) | Addresses that get the alarms, comma-separated. Each must confirm the mail it receives. |
| `watch_identity_changes` | `false` | Step 6 of 7. Alarms and change notices by email (recommended for production) | With create_alarms: also mail changes to users, API keys, groups and policies. |
| `watch_network_changes` | `false` | Step 6 of 7. Alarms and change notices by email (recommended for production) | With create_alarms: also mail changes to networks, route tables, security lists, security groups and gateways in this region. |
| `watch_cloud_guard_problems` | `false` | Step 6 of 7. Alarms and change notices by email (recommended for production) | With create_alarms: also mail every Cloud Guard problem that is detected, dismissed or remediated. Needs Cloud Guard. |
| `identity` | `"create"` | Step 7 of 7. The read-only user Abstract signs in with | create = make the group and the read-only user. existing = use a group and user you made, for example in another identity domain. |
| `user_email` | `""` | Step 7 of 7. The read-only user Abstract signs in with | Shared mailbox for the new user (OCI sends API key notices to it). Must be unique in the tenancy. |
| `existing_user_ocid` | `""` | Step 7 of 7. The read-only user Abstract signs in with | With identity = existing: the user, by OCID, or by name when it is in the Default domain. It must be in the group and have a free API key slot. |
| `existing_group_ocid` | `""` | Step 7 of 7. The read-only user Abstract signs in with | With identity = existing: the group, by OCID, when it is in the Default domain. It replaces group_name. |
| `identity_domain_ocid` | `""` | Step 7 of 7. The read-only user Abstract signs in with | With identity = existing: the group's identity domain, by OCID. It replaces identity_domain_name. |
| `identity_domain_name` | `""` | Step 7 of 7. The read-only user Abstract signs in with | With identity = existing: the group's identity domain, when it is not Default. |
| `group_name` | `"AbstractSecurity"` | Step 7 of 7. The read-only user Abstract signs in with | Name of the group. With identity = create it must not exist yet. |
| `user_name` | `"abstract-security"` | Step 7 of 7. The read-only user Abstract signs in with | Name of the new user. It must not exist yet. Never change it on a stack that was applied: OCI then deletes the user with its key, and collection stops. |
| `create_policies` | `true` | Step 7 of 7. The read-only user Abstract signs in with | Create the read-only policies. Set false only with identity = existing, when the group already has them, for example in the stack of a second region. |
| `create_compartment_policies` | `true` | Step 7 of 7. The read-only user Abstract signs in with | Create the policies for streaming and for the host scan (AbstractSecurityStreaming and AbstractSecurityScanning) when those are on. Set false in the stack of a second region that uses the same compartments: the first stack made them, and a policy name is unique in its compartment. |
| `api_public_key_pem` | `""` | Step 7 of 7. The read-only user Abstract signs in with | With identity = create, for abstract_setup = manual: the PUBLIC half of a signing key you made (BEGIN PUBLIC KEY), added to the new user so the handover sheet shows its fingerprint. Empty = add a key in the OCI Console later. Once Abstract uses the key, leave it here: emptying this deletes the key in OCI. Never put the private key here. |
| `policy_layout` | `"single"` | Step 7 of 7. The read-only user Abstract signs in with | single = one policy, AbstractSecurityPolicy. by_source = one policy per source, with the same access. |
| `log_group_layout` | `"single"` | Step 3 of 7. Service logs (OCI writes none of these until somebody enables them) | single = one log group, abstract-security. by_service = one per kind of log, so access and retention can be managed separately. |
| `freeform_tags` | `{}` | CLI only, or filled in for you | Extra freeform tags for every resource. |
| `defined_tags` | `{}` | CLI only, or filled in for you | Defined tags for everything this stack makes that can carry one, as "namespace.key" = "value". The tag namespace and key must exist. Needed when your tenancy demands a tag. Taking a tag out here later leaves it on what was made. |
| `defined_tags_text` | `""` | Step 2 of 7. Region and compartment (choose once: hard to change later) | Same as defined_tags, as text for the Resource Manager form: namespace.key=value, separated by commas. Both are used together. A value that holds a comma goes in defined_tags. |
| `config_file_profile` | `null` | CLI only, or filled in for you | CLI only: profile in ~/.oci/config. Leave null in Resource Manager and Cloud Shell. |
| `oci_cli_auth` | `""` | CLI only, or filled in for you | CLI only: sign-in method for the OCI CLI when it is not an API key profile. |
| `run_again` | `""` | Step 1 of 7. Abstract: your account, your API key and the configuration name | Runs the Abstract step once more although nothing else changed, for example after the configuration was deleted in Abstract. Type any word or date, and leave it there: each change of this text, clearing it too, runs the step once and needs an Abstract API key. |
| `stream_is_shared` | `false` | CLI only, or filled in for you | Only for a hub tenancy: another configuration in Abstract reads the stream of oci-source-shared-stream-hub, which carries only the logs of other tenancies. Without this the run stops, because it takes that stream for this tenancy's own. Ignored with stream_busy_logs. |

| Output | What it is |
|---|---|
| `configurations` | Configurations in Abstract: created by this run, or to be created by hand with abstract_setup = manual. |
| `sources` | Sources asked for here. A configuration that was already in Abstract keeps its own unless when_configuration_exists = update. |
| `service_logs_by_kind` | How many service logs this stack switched on, by kind. |
| `service_logs_enabled` | Every service log this stack switched on. |
| `compartments_covered` | Every compartment that was looked in for resources to log, by full path. |
| `compartments_left_out` | Compartments left out on purpose, with everything below them, by full path. |
| `service_logs_skipped` | Logs left out because one already exists: log group and name. Abstract reads those too. One marked (switched off) collects nothing until somebody enables it. |
| `log_groups` | Log groups made for pulled logs. |
| `user_ocid` | The read-only user. |
| `policies` | Policies created, by name. |
| `stream_ocids` | Streams, when logs are streamed. |
| `alarms` | Alarms created. |
| `other_regions` | Other subscribed regions. Audit there is collected already; their service logs need one more stack each. |
| `source_status` | Every source and kind of service log: collected or not, and how to turn it on. |
| `policy_statements` | Every policy this stack created, with its statements word for word. |
| `abstract_form` | The values of each configuration by field label of the Abstract form, for a script or a second pair of eyes. Holds no key. |
| `handover` | One sheet to copy: the values for the Abstract form, the policies, what was made in OCI, every source with its state, and what is left to do. Holds no key. |
| `recommendations` | Advice for this tenancy, from what the look-ups found and what you chose. It is in the plan too, before anything is made. |
| `next_steps` | What to do after the run. |

## oci-source-security-logs-tenancy

[Template page](../modules/tenancy/README.md). 61 options.

| Option | Default | Form section | What it does |
|---|---|---|---|
| `tenancy_ocid` | required | CLI only, or filled in for you | Tenancy OCID (ocid1.tenancy.oc1..). |
| `region` | required | Where | Region for the log groups, stream, connector and scan recipe, for example us-ashburn-1. Run once per region. |
| `home_region` | `""` | Where | Tenancy home region. Empty = detected from the region subscriptions. IAM is always written here. |
| `config_file_profile` | `null` | CLI only, or filled in for you | CLI only: profile in ~/.oci/config. Leave null in Resource Manager. |
| `compartment_ocid` | `""` | Where | Compartment for the log groups and the connector. Empty = the root compartment. |
| `freeform_tags` | `{}` | CLI only, or filled in for you | Extra freeform tags for every resource. abstract-security = collector is always added. |
| `defined_tags` | `{}` | CLI only, or filled in for you | Defined tags for everything this stack makes that can carry one, as "namespace.key" = "value". The tag namespace and key must exist. Needed when your tenancy demands a tag. Taking a tag out here later leaves it on what was made. |
| `defined_tags_text` | `""` | Where | Same as defined_tags, as text for the Resource Manager form: namespace.key=value, separated by commas. Both are used together. A value that holds a comma goes in defined_tags. |
| `create_iam` | `true` | Access (group, user, policies) | Create the group, user and the root policy, or policies. Set false on second and later regions. |
| `create_compartment_policies` | `true` | Access (group, user, policies) | Create the compartment-wide policies (AbstractSecurityStreaming, the Vulnerability Scanning service policy). Set false on a later region that shares the same compartments. |
| `create_group` | `true` | Access (group, user, policies) | Create the group (Default identity domain). False = use an existing group of that name; the new user still joins it. |
| `group_name` | `"AbstractSecurity"` | Access (group, user, policies) | Group that holds the read-only user. |
| `identity_domain_name` | `""` | Access (group, user, policies) | Identity domain of the group when it is not Default; policies then name it '<domain>'/'<group>'. Needs create_group = false and create_user = false. |
| `create_user` | `true` | Access (group, user, policies) | Create the read-only service user (signs in with an API key, no Console password; Default domain) and add it to the group. |
| `user_name` | `"abstract-security"` | Access (group, user, policies) | Name of the read-only service user. |
| `user_email` | `""` | Access (group, user, policies) | Shared mailbox for the user (OCI sends API key and account notices to it). Optional; must be unique in the tenancy. |
| `api_public_key_pem` | `""` | Access (group, user, policies) | Optional PUBLIC key (PEM) to upload as the user's API signing key. Never put the private key here. |
| `policy_layout` | `"single"` | Access (group, user, policies) | How the read statements are grouped: single (one policy, AbstractSecurityPolicy) or by_source (one policy per source, so each can be reviewed or removed on its own). The access is identical. Changing it on a live stack replaces the policies: expect a short gap in collection. |
| `service_log_read_compartment_ocids` | `[]` | CLI only, or filled in for you | Limit the service log lines (read log-content, read log-groups) to these compartments and everything below them. Empty = the whole tenancy. Whether Audit still validates with this limit has not been tested. |
| `allow_service_log_discovery` | `true` | Access (group, user, policies) | AbstractSecurityPolicy: read log-groups (service logs source). |
| `allow_vulnerability_scanning` | `true` | Access (group, user, policies) | AbstractSecurityPolicy: read vss-family (Vulnerability Scanning source). |
| `allow_data_safe` | `true` | Access (group, user, policies) | AbstractSecurityPolicy: read data-safe-family (Data Safe source). |
| `allow_bastion` | `true` | Access (group, user, policies) | AbstractSecurityPolicy: read bastion-family (Bastion sessions source). |
| `log_retention_days` | `30` | Service logs | Retention of each service log in OCI Logging, in days (30-180, a multiple of 30). |
| `log_group_layout` | `"single"` | Service logs | Where pulled service logs go: single (one log group, abstract-security) or by_service (one group per kind, for example abstract-security-vault, so access and retention can be managed separately). Abstract reads them all either way. |
| `service_logs` | `{}` | CLI only, or filled in for you | Service logs to enable, keyed by log name. Each entry:<br>service        Logging service id, e.g. objectstorage, keymanagementservice, flowlogs, waf, loadbalancer, ocinetworkfirewall, apigateway, functions<br>resource       the resource: bucket NAME for objectstorage, otherwise the resource OCID<br>category       e.g. write / read, cryptooperations, all / subnet / vcn / vnic, access / error, threatlog / trafficlog / url_log / tunnellog, access / execution, invoke<br>log_group      "pull" (default), "stream", or a key of extra_streams<br>compartment_id the resource's compartment (default: compartment_ocid)<br>parameters     optional source parameters, e.g. { capture_filter = "<capture filter OCID>" } for VCN flow logs<br>retention_days optional override of log_retention_days |
| `service_logs_json` | `""` | Service logs | Same as service_logs, as a JSON object (used by the Resource Manager form). Merged with service_logs. |
| `bulk_log_compartment_ocids` | `[]` | CLI only, or filled in for you | Compartments to switch service logs on in bulk: every VCN gets a flow log and every bucket an Object Storage write log, into abstract-security. Resources created later are covered when the stack is applied again. |
| `bulk_log_compartments_csv` | `""` | Service logs | Same as bulk_log_compartment_ocids, comma-separated (used by the Resource Manager form). |
| `bulk_skip_compartments_csv` | `""` | Service logs | Compartments to leave out of the bulk switches, comma-separated OCIDs. Everything below them is left out too. |
| `bulk_vcn_flow_logs` | `true` | Service logs | Bulk: one flow log per VCN (category vcn: every subnet and VNIC in it). |
| `bulk_flow_capture_filter_ocid` | `""` | Service logs | Bulk: capture filter (type flow log) applied to every bulk VCN flow log, to sample or drop traffic before it is written. Empty = no filter: every flow is logged. |
| `bulk_bucket_write_logs` | `true` | Service logs | Bulk: an Object Storage write log on every bucket. |
| `bulk_bucket_read_logs` | `false` | Service logs | Bulk: an Object Storage read log on every bucket. Busy buckets make this large; leave off unless the buckets hold sensitive data. |
| `bulk_flow_logs_to_stream` | `false` | OCI Streaming (billed; only for logs too busy to pull) | Bulk: put the VCN flow logs in abstract-security-stream instead of abstract-security (needs enable_streaming). |
| `bulk_include_child_compartments` | `false` | Service logs | Bulk: also cover every active compartment below the listed ones, at any depth. List the root compartment to cover the whole tenancy. |
| `bulk_skip_logged_resources` | `true` | Service logs | Bulk: leave out a resource whose log already exists in another log group, because OCI allows one log per resource and category. Abstract still reads that log. Turn off only if listing the tenancy's log groups or subnets is refused. |
| `bulk_vault_logs` | `false` | Service logs | Bulk: cryptographic operations log on every Vault. |
| `bulk_load_balancer_logs` | `false` | Service logs | Bulk: access and error logs on every load balancer. |
| `bulk_waf_logs` | `false` | Service logs | Bulk: the WAF log on every web application firewall. |
| `bulk_network_firewall_logs` | `false` | Service logs | Bulk: threat and URL logs on every Network Firewall, pulled. The traffic log is added only with enable_streaming, and goes to the stream. |
| `bulk_api_gateway_logs` | `false` | Service logs | Bulk: access and execution logs on every API Gateway deployment. |
| `bulk_functions_logs` | `false` | Service logs | Bulk: the invocation log on every Functions application. |
| `bulk_dns_resolver_logs` | `false` | Service logs | Bulk: query log on every private DNS resolver. Busy VCNs make this large. |
| `bulk_oke_api_logs` | `false` | Service logs | Bulk: Kubernetes API server log on every OKE cluster. |
| `bulk_vpn_logs` | `false` | Service logs | Bulk: the Site-to-Site VPN log on every IPSec connection. |
| `enable_streaming` | `false` | OCI Streaming (billed; only for logs too busy to pull) | Create the stream, the Connector Hub connector and their policies. Streaming is billed; see README. |
| `stream_compartment_ocid` | `""` | OCI Streaming (billed; only for logs too busy to pull) | Compartment for the stream and the streaming policies. Empty = compartment_ocid. |
| `stream_partitions` | `1` | OCI Streaming (billed; only for logs too busy to pull) | Stream partitions. One partition takes about 1 MB/s written. Cannot change after creation. |
| `stream_retention_hours` | `24` | OCI Streaming (billed; only for logs too busy to pull) | Stream retention, 24 to 168 hours. Cannot change after creation. |
| `connector_filter` | `""` | OCI Streaming (billed; only for logs too busy to pull) | Optional Connector Hub log filter for the main stream: only records that match are sent, for example data.action = 'REJECT'. Empty = every record. A record that is filtered out never reaches Abstract. |
| `extra_streams` | `{}` | CLI only, or filled in for you | More streams, each with its own log group, connector and Connector Hub policy, keyed by a short name (lower case, digits, hyphens).<br>Point a service log at one with log_group = "<key>". Each entry:<br>partitions      1 by default; cannot change after creation<br>retention_hours 24 to 168, 24 by default; cannot change after creation<br>filter          optional Connector Hub log filter for this stream only<br>Needs enable_streaming. |
| `enable_cloud_guard` | `false` | Cloud Guard (tenancy-wide) | Enable Cloud Guard for the tenancy. A tenancy-wide decision; leave false if it is already enabled, and in a free tenancy, where Oracle does not offer it. Once this stack has enabled it, leave it on: switching it off here deletes the root target, and Cloud Guard stops detecting. |
| `cloud_guard_reporting_region` | `""` | Cloud Guard (tenancy-wide) | Cloud Guard reporting region. Empty = the home region. Cannot be changed later without disabling Cloud Guard. |
| `cloud_guard_create_root_target` | `true` | Cloud Guard (tenancy-wide) | With enable_cloud_guard: create the root compartment target with the three Oracle-managed detector recipes. |
| `enable_vss_scanning` | `false` | Vulnerability Scanning | Create a host scan recipe and a target for one compartment in this region, plus the scanning service policy. |
| `vss_scanned_compartment_ocid` | `""` | Vulnerability Scanning | Compartment whose hosts are scanned. Empty = compartment_ocid. |
| `vss_agent_scan_level` | `"STANDARD"` | Vulnerability Scanning | Agent-based scan level: NONE or STANDARD. |
| `vss_port_scan_level` | `"STANDARD"` | Vulnerability Scanning | Port scan level: NONE, LIGHT or STANDARD. |
| `vss_schedule` | `"DAILY"` | Vulnerability Scanning | Scan schedule: DAILY or WEEKLY. |
| `vss_day_of_week` | `"SUNDAY"` | Vulnerability Scanning | With vss_schedule = WEEKLY: MONDAY ... SUNDAY. |

| Output | What it is |
|---|---|
| `abstract_form` | Values for the Abstract Security OCI form, by form field label. |
| `tenancy_ocid` | Abstract form: Tenancy OCID. |
| `user_ocid` | Abstract form: User OCID. |
| `fingerprint` | Abstract form: Key fingerprint (only when api_public_key_pem was given). |
| `home_region` | Abstract form: Home region. |
| `service_log_groups` | Abstract form: Service log groups. Only needed with streaming, so the streamed group is not pulled too; otherwise leave the field blank. Once filled in, only the listed groups are read, so add every other group you still want pulled. |
| `pulled_log_groups` | Every log group this stack made for pulled logs. |
| `stream_ocids` | Abstract form: Stream OCIDs, for the Streams configuration. Join the outputs of every region with commas. |
| `stream_ocids_by_name` | Every stream by name, for one Abstract configuration per stream instead of one for all. |
| `group_name` | The group the policies grant to, as written in the policy statements. |
| `region` | Region this run created log groups, stream and connector in. |
| `log_group_ids` | OCIDs of the pulled and streamed log groups. |
| `service_logs_enabled` | Every service log this stack enabled, by name (bulk and listed). |
| `compartments_covered` | Every compartment the bulk switches looked in, by full path. |
| `compartments_left_out` | Compartments left out by bulk_skip_compartments_csv, with everything below them, by full path. |
| `compartments_not_found` | Compartments that were given and are not active compartments of this tenancy. |
| `log_groups_seen` | Names of the log groups found in this region, to check names given by hand. |
| `service_logs_skipped` | Logs left out because one already exists: log group and name. One marked (switched off) collects nothing until somebody enables it. |
| `connector_id` | Connector Hub connector OCID. |
| `policies` | Policies created, by name. |
| `policy_statements` | Every policy this stack created, with its statements word for word, for a review or to recreate by hand. |
| `next_steps` | What is left to do by hand. |

## oci-source-shared-stream-hub

[Template page](../modules/shared-stream-hub/README.md). 15 options.

| Option | Default | Form section | What it does |
|---|---|---|---|
| `tenancy_ocid` | required | CLI only, or filled in for you | Tenancy OCID of this tenancy (the hub, which holds the stream). |
| `region` | required | Where | Region of the shared stream. Every spoke must use the same region. |
| `config_file_profile` | `null` | CLI only, or filled in for you | CLI only: profile in ~/.oci/config. Leave null in Resource Manager. |
| `compartment_ocid` | `""` | Where | Compartment for the stream. Empty = the root compartment. |
| `freeform_tags` | `{}` | CLI only, or filled in for you | Extra freeform tags for every resource. |
| `defined_tags` | `{}` | CLI only, or filled in for you | Defined tags for everything this stack makes that can carry one, as "namespace.key" = "value". The tag namespace and key must exist. Needed when your tenancy demands a tag. Taking a tag out here later leaves it on what was made. |
| `defined_tags_text` | `""` | Where | Same as defined_tags, as text for the Resource Manager form: namespace.key=value, separated by commas. Both are used together. A value that holds a comma goes in defined_tags. |
| `source_tenancies` | `{}` | CLI only, or filled in for you | Tenancies allowed to write to the stream, keyed by a short name (letters and digits, starts with a letter).<br>tenancy_ocid               the spoke's tenancy OCID<br>connector_compartment_ocid the spoke compartment that holds its connector; empty = any compartment of that tenancy |
| `source_tenancies_json` | `""` | Who may write | Same as source_tenancies, as a JSON object (used by the Resource Manager form). Merged with source_tenancies. |
| `stream_name` | `"abstract-security-shared"` | Stream | Name of the shared stream. Changing it replaces the stream: then run every spoke again with the new stream OCID, and change it in Abstract. |
| `stream_partitions` | `1` | Stream | Partitions: about 1 MB/s written each. Changing it replaces the stream: then run every spoke again with the new stream OCID, and change it in Abstract. |
| `stream_retention_hours` | `24` | Stream | Retention, 24 to 168 hours. Changing it replaces the stream: then run every spoke again with the new stream OCID, and change it in Abstract. |
| `group_name` | `"AbstractSecurity"` | Who may read | The group in this tenancy that holds the Abstract Security user (created by oci-source-security-logs-tenancy). For a group outside the Default domain give identity_domain_name too, or write 'Domain'/'Group' here. |
| `identity_domain_name` | `""` | Who may read | Identity domain of that group when it is not Default. The policy then names '<domain>'/'<group>'. |
| `create_reader_policy` | `true` | Who may read | Let that group read the stream. Set false if AbstractSecurityStreaming already covers this compartment. |

| Output | What it is |
|---|---|
| `stream_ocid` | Give this to every spoke (hub_stream_ocid), and enter it in Abstract as Stream OCIDs. |
| `hub_tenancy_ocid` | Give this to every spoke (hub_tenancy_ocid). |
| `region` | Every spoke must run in this region. |

## oci-source-shared-stream-spoke

[Template page](../modules/shared-stream-spoke/README.md). 14 options.

| Option | Default | Form section | What it does |
|---|---|---|---|
| `tenancy_ocid` | required | CLI only, or filled in for you | Tenancy OCID of this tenancy (the spoke, whose logs are sent). |
| `region` | required | Where | Region of the logs and connector. Must be the hub stream's region: the plan stops when it is not. |
| `config_file_profile` | `null` | CLI only, or filled in for you | CLI only: profile in ~/.oci/config. Leave null in Resource Manager. |
| `compartment_ocid` | `""` | Where | Compartment for the log group and connector. Empty = the root compartment. |
| `freeform_tags` | `{}` | CLI only, or filled in for you | Extra freeform tags for every resource. |
| `defined_tags` | `{}` | CLI only, or filled in for you | Defined tags for everything this stack makes that can carry one, as "namespace.key" = "value". The tag namespace and key must exist. Needed when your tenancy demands a tag. Taking a tag out here later leaves it on what was made. |
| `defined_tags_text` | `""` | Where | Same as defined_tags, as text for the Resource Manager form: namespace.key=value, separated by commas. Both are used together. A value that holds a comma goes in defined_tags. |
| `hub_tenancy_ocid` | required | Hub | Tenancy that holds the shared stream (hub output hub_tenancy_ocid). |
| `hub_stream_ocid` | required | Hub | The shared stream (hub output stream_ocid). |
| `service_logs` | `{}` | CLI only, or filled in for you | Busy service logs to send, keyed by log name: service, resource, category, and optionally compartment_id and parameters. Same ids as oci-source-security-logs-tenancy. |
| `service_logs_json` | `""` | Logs to send | Same as service_logs, as a JSON object (used by the Resource Manager form). Merged with service_logs. |
| `log_retention_days` | `30` | Logs to send | Retention of each log in this tenancy's OCI Logging, in days (30-180, a multiple of 30). |
| `connector_filter` | `""` | Logs to send | Optional Connector Hub log filter, for example data.action = 'REJECT'. Empty = every record. A record that is filtered out never reaches Abstract. |
| `log_group_name` | `"abstract-security-shared-stream"` | Logs to send | Log group for the logs sent to the hub. In this tenancy's configuration in Abstract, fill in Service log groups with the groups to read, without this one. Empty reads every group, this one too, and then every event arrives twice. |

| Output | What it is |
|---|---|
| `connector_id` | Connector Hub connector OCID. |
| `connector_compartment_ocid` | Give this to the hub (source_tenancies.<name>.connector_compartment_ocid) to limit the Admit policy to it. |
| `service_logs_enabled` | Logs this run enabled. |
