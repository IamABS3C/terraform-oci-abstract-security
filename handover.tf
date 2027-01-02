# The handover sheet: everything a person needs to finish, check or rebuild the Abstract side, and to review what was made in
# OCI. Written the same way whether or not the Abstract API was used. It never holds a key.

locals {
  manual    = var.abstract_setup == "manual"
  connected = var.abstract_setup == "connected"
  user_ocid = var.identity == "create" ? module.tenancy.user_ocid : local.existing_user_ocid

  # Field labels and choices as the released integration's form shows them.
  source_choices = {
    audit        = "Audit and identity sign-ins"
    cloud_guard  = "Cloud Guard problems and sightings"
    service_logs = "Service logs (Object Storage, Vault, WAF, firewall, load balancer...)"
    vss          = "Vulnerability Scanning"
    data_safe    = "Data Safe"
    bastion      = "Bastion sessions"
  }
  source_order = ["audit", "cloud_guard", "service_logs", "vss", "data_safe", "bastion"]
  short_names = { audit = "Audit", cloud_guard = "Cloud Guard", service_logs = "Service logs", vss = "Vulnerability Scanning",
  data_safe = "Data Safe", bastion = "Bastion" }

  # Which sources each configuration reads, from the names the connect module gives them.
  form_sources = { for n in module.connect.configurations : n =>
    n == "${var.configuration_name} - streams" ? [] :
    var.configuration_layout == "by_source" && length(module.connect.sources) > 1 ? [for s in module.connect.sources : s if n == "${var.configuration_name} - ${local.short_names[s]}"] :
    var.configuration_layout == "service_logs_apart" && length(module.connect.sources) > 1 ? [for s in module.connect.sources : s if(s == "service_logs") == (n == "${var.configuration_name} - Service logs")] :
    module.connect.sources
  }
  pulled_group_list = var.stream_busy_logs ? distinct([for g in concat(split(",", module.tenancy.service_log_groups), split(",", var.other_log_groups_csv)) : trimspace(g) if trimspace(g) != ""]) : []
  pulled_groups     = join(", ", local.pulled_group_list)
  # Groups that somebody else made and nobody named. Groups of this stack or of its other regions start with abstract-security.
  groups_not_given = [for g in module.tenancy.log_groups_seen : g if !contains(local.pulled_group_list, g) && !startswith(g, "abstract-security") && !startswith(g, "_Audit")]

  key_text = (
    !local.manual ? "Made during the apply and sent only to Abstract. The apply log shows its fingerprint. Nobody has a copy" :
    var.identity == "create" && var.api_public_key_pem != "" ? "The private file that belongs to the public key you gave this stack" :
    "The .pem file you download when you add the API key (see To do)"
  )
  abstract_form = [for n in module.connect.configurations : {
    "Connector name"                = n
    "Tenancy OCID"                  = var.tenancy_ocid
    "User OCID"                     = coalesce(local.user_ocid, "(known after the apply)")
    "Key fingerprint"               = local.manual && var.identity == "create" && var.api_public_key_pem != "" ? coalesce(module.tenancy.fingerprint, "(known after the apply)") : local.manual ? "(shown by OCI when you add the API key)" : "(in the apply log and in the Abstract form)"
    "API signing private key (PEM)" = local.key_text
    "Home region"                   = module.tenancy.home_region
    "Sources: tick"                 = length(local.form_sources[n]) == 0 ? "(none)" : join("; ", [for s in local.source_order : local.source_choices[s] if contains(local.form_sources[n], s)])
    "Sources: untick"               = join("; ", [for s in local.source_order : local.source_choices[s] if !contains(local.form_sources[n], s)])
    "Service log groups"            = contains(local.form_sources[n], "service_logs") && local.pulled_groups != "" ? local.pulled_groups : "(leave empty)"
    "Stream OCIDs"                  = n == "${var.configuration_name} - streams" ? coalesce(module.tenancy.stream_ocids, "(known after the apply)") : "(leave empty)"
    "Backfill (hours)"              = tostring(var.backfill_hours)
  }]
  form_order = ["Connector name", "Tenancy OCID", "User OCID", "Key fingerprint", "API signing private key (PEM)", "Home region",
  "Sources: tick", "Sources: untick", "Service log groups", "Stream OCIDs", "Backfill (hours)"]

  # Every source: collected or not, and what to do about it.
  no_logs = "Not switched on here. Set log_coverage and apply again"
  source_status = merge({
    "Audit and sign-ins"     = "Collected from every region and compartment. OCI records it by itself: nothing to enable"
    "Cloud Guard"            = local.collect_cloud_guard ? "Collected" : var.cloud_guard == "off" ? "Left out by choice (cloud_guard = off)" : "Not collected: Cloud Guard is not enabled in this tenancy. Set cloud_guard = enable, or enable it in the Console (Identity & Security, Cloud Guard)"
    "Data Safe"              = local.collect_data_safe ? "Collected for every registered database whose audit trail is started (Oracle Database, Data Safe, Target databases)" : var.data_safe == "off" ? "Left out by choice (data_safe = off)" : "Not collected: Data Safe is not enabled in this region. Enable it, register a database and start its audit trail, then apply again"
    "Vulnerability Scanning" = var.scan_hosts ? "Collected, with a daily host scan made by this stack" : var.collect_vulnerability_scanning ? "Collected when a scan recipe and target exist. Set scan_hosts = true to create both" : "Left out by choice"
    "Bastion"                = var.collect_bastion ? "Collected when a bastion exists (Identity & Security, Bastion)" : "Left out by choice"
    }, {
    for kind, label in local.kind_labels : label => (
      length([for k in local.log_kind_of : k if k == label]) + local.skipped_by_kind[kind] == 0 ?
      (var.log_coverage == "none" && var.more_log_compartments_csv == "" ? local.no_logs : !contains(local.kinds_on, kind) ? "Not chosen. Set log_types = everything, or choose it" : "No such resource was found where this stack looked. Apply again after you create one") :
      join(", ", compact([
        length([for k in local.log_kind_of : k if k == label]) > 0 ? "${length([for k in local.log_kind_of : k if k == label])} switched on by this stack" : "",
        local.skipped_by_kind[kind] > 0 ? "${local.skipped_by_kind[kind]} already logged in another log group" : "",
    ])))
  })
  skipped_by_kind = { for kind, _ in local.kind_labels : kind => length([for k in keys(module.tenancy.service_logs_skipped) : k if startswith(k, "${kind}-")]) }
  kinds_on = compact([for prefix, kind in {
    flow     = "network_flows", bucket-write = "bucket_writes", bucket-read = "bucket_reads", bulk-vault = "vault", bulk-lb = "load_balancer",
    bulk-waf = "waf", bulk-nfw = "network_firewall", bulk-apigw = "api_gateway", bulk-fn = "functions", bulk-dns = "dns_queries",
  bulk-oke = "kubernetes_api", bulk-vpn = "vpn" } : contains(local.kinds, kind) ? prefix : ""])

  # connected with a stream: this run makes nothing in Abstract, so somebody has to add the stream there.
  add_stream = local.connected && var.stream_busy_logs ? [
    "In Abstract, open the configuration that reads your streams, or create one with no source ticked. In Stream OCIDs add, after a comma: ${coalesce(module.tenancy.stream_ocids, "(known after the apply)")}",
    "In the configuration that collects Service logs, Service log groups must not be empty and must not name abstract-security-stream, or every streamed event arrives twice. Groups of this run to list there: ${local.pulled_groups}",
  ] : []

  nothing_sent = "Nothing was sent to Abstract by this run. If you added or removed a source here, change it in the configuration in Abstract too. In the stack that made the configuration you can set abstract_setup back to automatic instead, with when_configuration_exists = update and an API key, and apply again."

  # Advice from what the look-ups found. It is in the plan already, so nothing has to be applied to read it.
  flow_logs = length([for k in local.log_kind_of : k if k == local.kind_labels["flow"]])
  advice = compact([
    var.log_coverage == "none" ? "Switch service logs on. OCI writes none by itself, so network flows, bucket writes and key use are not recorded anywhere today. Set log_coverage = compartment_tree and start with one compartment." : "",
    contains(["compartment", "compartment_tree"], var.log_coverage) && !contains(local.log_compartments, var.tenancy_ocid) ? "Cover the whole tenancy once this run looks right. Only the compartments you chose are looked at now. Set log_coverage = tenancy: it adds logs and leaves the ones you have." : "",
    var.cloud_guard == "auto" && !local.cloud_guard_found ? "Enable Cloud Guard. It is off in this tenancy, and it is Oracle's own detector of risky settings and activity, at no charge. Oracle does not offer it in a free tenancy. Set cloud_guard = enable. Agree the reporting region first: it cannot be changed later." : "",
    var.data_safe == "auto" && !local.data_safe_found ? "If you run Oracle databases, enable Data Safe in this region and register them. Nothing records what happens inside them for Abstract until you do. This stack finds it on the next apply." : "",
    !var.create_alarms ? "Turn on the alarms before you rely on this. Without them nobody is told when collection stops. Set create_alarms = true with a team mailbox." : "",
    var.create_alarms && !var.watch_identity_changes ? "Consider a mail for each user, key, group and policy change: watch_identity_changes = true, in one region only." : "",
    local.flow_logs > 0 && !var.stream_busy_logs ? "Measure your flow logs after a day (${local.flow_logs} switched on here). Below about 25 GB a day keep pulling them. Above that, sample them with a capture filter or set stream_busy_logs = true." : "",
    contains(local.kinds, "bucket_reads") || contains(local.kinds, "dns_queries") ? "Watch the volume of bucket reads and DNS queries in the first week. They can be larger than all the other logs together: take them out with log_types = choose if you do not search them." : "",
    var.log_coverage != "none" && var.log_retention_days > 30 ? "30 days of log retention is enough for Abstract to read every log. ${var.log_retention_days} days costs more OCI storage: keep it only when your own teams search the logs in OCI, or your auditors ask for it (Oracle's compliance script asks for 90)." : "",
    length(module.tenancy.service_logs_enabled) > 400 ? "Ask Oracle to raise the limit of logs per region: this run has ${length(module.tenancy.service_logs_enabled)}, and the default limit is 500." : "",
  ])
  recommendations = length(local.advice) == 0 ? ["Nothing to add: the recommended settings are on."] : local.advice

  steps_after = compact([
    local.connected ? "" : "In Abstract, open Pipelines and check that each new source is joined to your destinations. Draw the line if it is not.",
    "Allow 15 to 30 minutes, then search: events | where vendor == \"Oracle\"",
    var.create_alarms ? "Click the confirmation link mailed to each alarm address. Until then it receives nothing." : "",
    var.cloud_guard == "auto" && !local.cloud_guard_found ? "Cloud Guard is not enabled, so it is not collected. Enable it in OCI, then tick it in the Abstract configuration." : "",
    length(module.tenancy.service_logs_enabled) + length(module.tenancy.service_logs_skipped) == 0 ? "No service log was switched on. Edit the stack, choose log_coverage, and apply again to add them." : "Apply the stack again after you add networks, buckets or other resources: new ones are not logged by themselves.",
    anytrue([for v in values(module.tenancy.service_logs_skipped) : strcontains(v, "(switched off)")]) ? "Some resources have a log that somebody switched off. Enable it in OCI Logging: see the output service_logs_skipped." : "",
    length(data.oci_identity_region_subscriptions.this.region_subscriptions) > 1 ? "Service logs in your other regions need one more run each, with abstract_setup = connected, identity = existing and create_policies = false (with streaming or a host scan in the same compartments, create_compartment_policies = false too). See the output other_regions." : "",
    var.abstract_setup == "automatic" ? "Delete the Abstract API key you made for this run (Abstract: Settings, Organization, API Keys), and the Vault secret if you made one. A key typed in the form stays readable in this stack and its jobs, so deleting it in Abstract is what makes it worthless. Make a new one when you want to update the configuration from here." : "",
  ])
  key_steps = [
    "In the OCI Console open Identity & Security, Domains, the user's domain, User management, and the user ${var.identity == "create" ? var.user_name : "you gave"}. Choose API keys, Add API key, Generate API key pair, Download private key, Add. Copy the fingerprint.",
  ]
  to_do = concat(
    local.manual && (var.identity != "create" || var.api_public_key_pem == "") ? local.key_steps : [],
    local.manual ? [
      "In Abstract open Connectors, Available, search Oracle and open the card Oracle Cloud Infrastructure Security Logs marked Global.",
      "Create one configuration for each block in part 1, copying the values field by field. A new key can be refused for some minutes: wait and validate again.",
    ] : [],
    local.add_stream,
    local.connected ? [local.nothing_sent] : [],
    local.steps_after,
  )

  rule = "------------------------------------------------------------"
  handover = join("\n", concat(
    ["ABSTRACT SECURITY FOR ORACLE CLOUD INFRASTRUCTURE", "Handover sheet. It holds no key, but it names accounts and compartments: share it like any internal record.", "",
      "Integration: Oracle Cloud Infrastructure Security Logs, the card marked Global, vendor Oracle",
      "Tenancy: ${data.oci_identity_tenancy.this.name} (${var.tenancy_ocid})",
    "Regions: home ${module.tenancy.home_region}, this run ${var.region}, subscribed ${join(", ", sort(local.regions))}", ""],
    [local.rule, local.connected ? length(local.add_stream) > 0 ? "1. IN ABSTRACT: already connected, but the stream has to be added by hand" : "1. IN ABSTRACT: already connected. Nothing was sent there by this run" : local.manual ? "1. IN ABSTRACT: copy these values into the form" : "1. IN ABSTRACT: made by this run, for your records", local.rule],
    local.connected ? concat(local.add_stream, [local.nothing_sent, ""]) : flatten([for i, f in local.abstract_form : concat(
    ["Configuration ${i + 1} of ${length(local.abstract_form)}"], [for k in local.form_order : "  ${k}: ${f[k]}"], [""])]),
    !local.connected && !local.manual && var.when_configuration_exists == "keep" ? ["A configuration that already existed was left as it was: the apply log lists what differs from the values above.", ""] : [],
    [local.rule, "2. ACCESS IN OCI: policies, word for word", local.rule],
    var.identity == "create" ? ["Group ${var.group_name}, user ${var.user_name}: read-only, API key only, no Console password"] : ["Existing group ${module.tenancy.group_name}, existing user"],
    length(module.tenancy.policy_statements) == 0 ? ["No policy was made here: the group must already have the read-only statements"] : flatten([for n, s in module.tenancy.policy_statements : concat(["${n}"], [for x in s : "  ${x}"])]), [""],
    [local.rule, "3. MADE IN OCI (region ${var.region})", local.rule],
    ["Log groups: ${join(", ", module.tenancy.pulled_log_groups)}"],
    ["Compartments looked in: ${length(module.tenancy.compartments_covered)}"], [for c in module.tenancy.compartments_covered : "  ${c}"],
    length(module.tenancy.compartments_left_out) == 0 ? [] : concat(["Compartments left out by choice:"], [for c in module.tenancy.compartments_left_out : "  ${c}"]),
    ["Service logs switched on: ${length(module.tenancy.service_logs_enabled)}"], [for l in module.tenancy.service_logs_enabled : "  ${l}"],
    length(module.tenancy.service_logs_skipped) == 0 ? [] : concat(["Already logged elsewhere, left as they are:"], [for k, v in module.tenancy.service_logs_skipped : "  ${k}: ${v}"]),
    ["Stream: ${var.stream_busy_logs ? coalesce(module.tenancy.stream_ocids, "(known after the apply)") : "none"}"],
    ["Alarms: ${length(module.alarms.alarms) == 0 ? "none" : join(", ", module.alarms.alarms)}"],
    ["Mail rules: ${length(module.alarms.rules) == 0 ? "none" : join(", ", module.alarms.rules)}", ""],
    [local.rule, "4. EVERY SOURCE", local.rule], [for k, v in local.source_status : "${k}: ${v}"], [""],
    [local.rule, "5. RECOMMENDED FOR THIS TENANCY", local.rule], [for i, s in local.recommendations : "${i + 1}. ${s}"], [""],
    [local.rule, "6. TO DO", local.rule], [for i, s in local.to_do : "${i + 1}. ${s}"],
  ))
}
