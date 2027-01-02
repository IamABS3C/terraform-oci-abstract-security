# Abstract Security: OCI setup with Terraform or Resource Manager

<!-- deploy-button:begin -->
[![Deploy to Oracle Cloud](https://oci-resourcemanager-plugin.plugins.oci.oraclecloud.com/latest/deploy-to-oracle-cloud.svg)](https://cloud.oracle.com/resourcemanager/stacks/create?zipUrl=https://github.com/IamABS3C/terraform-oci-abstract-security/releases/latest/download/oci-source-security-logs-tenancy.zip)

The button opens OCI Resource Manager's Create stack page with this template's stack selected. Sign in to Oracle Cloud first, in the tenancy you want to connect, as an administrator. Then press the button, fill in the form, untick **Run apply** on the review page and press **Create**. Run **Plan**, read it, and **Apply** that plan.
<!-- deploy-button:end -->

This module sets up an Oracle Cloud Infrastructure tenancy for the Abstract Security integration
**Oracle Cloud Infrastructure Security Logs**. It creates the same things, with the same names, as
the setup by hand. The output is the set of values to paste into the Abstract form.

The design is **pull first**. Abstract pulls Audit (sign-ins included), Cloud Guard, Vulnerability
Scanning, Data Safe and Bastion through their APIs, and reads every service log in one log group,
`abstract-security`, through Logging Search. Streaming is optional and only for logs too busy to
pull, such as VCN flow logs on a large network.

**What has been tested:** [table in the README](https://github.com/IamABS3C/terraform-oci-abstract-security#what-has-been-tested).

![Tenancy template](../../docs/images/tenancy-template.png)

## What it creates

| Resource | Name | When | Region |
|---|---|---|---|
| Group | `AbstractSecurity` | `create_iam` and `create_group` (default on) | home |
| Service user that signs in with an API key (Console password, auth tokens, secret keys and SMTP are off; see the note below) | `abstract-security` | `create_iam` and `create_user` (default on) | home |
| API signing key, public half only | (on the user) | only when `api_public_key_pem` is set | home |
| Policy, root compartment: every read statement Abstract needs | `AbstractSecurityPolicy`, or seven policies with `policy_layout = "by_source"` | `create_iam` | home |
| Log group, every log Abstract pulls | `abstract-security` | always | `region` |
| Service logs, one per VCN and bucket in the listed compartments | `flow-<vcn>-<id>`, `bucket-write-<bucket>`, `bucket-read-<bucket>` | `bulk_log_compartment_ocids` set | `region` |
| Service logs for the other bulk switches (Vault, load balancer, WAF and so on) | `bulk-<kind>-<log>-<id>` | that `bulk_*` switch is on | `region` |
| Service logs, named one by one | the keys of `service_logs` | one per entry | `region` |
| Log group, logs that go through Streaming | `abstract-security-stream` | `enable_streaming` (default off) | `region` |
| Stream (DefaultPool) | `abstract-security` | `enable_streaming` | `region` |
| Connector Hub connector, `abstract-security-stream` to the stream (`_Audit` is **not** included) | `abstract-security` | `enable_streaming` | `region` |
| Policy, stream compartment | `AbstractSecurityStreaming` | `enable_streaming` and `create_compartment_policies` | home |
| Policy, stream compartment (Connector Hub may write to the stream) | `AbstractSecurityConnectorHub-<region>` | `enable_streaming` | home |
| One more log group, stream, connector and Connector Hub policy per entry | `abstract-security-stream-<key>`, `abstract-security-<key>` | `extra_streams` with `enable_streaming` | `region` |
| Cloud Guard enabled, reporting region set | (tenancy) | `enable_cloud_guard` (default **off**) | home |
| Cloud Guard root target with the three Oracle-managed detector recipes | `root` | `enable_cloud_guard` and `cloud_guard_create_root_target` | reporting region |
| Host scan recipe and target (OCI agent and port scan) | `abstract-security` | `enable_vss_scanning` (default off) | `region` |
| Policy, scanned compartment (scanning service may reach hosts) | `AbstractSecurityScanning` | `enable_vss_scanning` and `create_compartment_policies` | home |

Two user capabilities, database passwords and OAuth 2.0 client credentials, have no argument in the provider and keep
OCI's default, on. Neither grants access by itself; turn them off on the user's page if your baseline asks for it.

One policy holds every read statement. Each `allow_*` line is on by default; switch one off only if
you will never use that source.

```
AbstractSecurityPolicy
  Allow group AbstractSecurity to read audit-events in tenancy
  Allow group AbstractSecurity to read log-content in tenancy
  Allow group AbstractSecurity to read cloud-guard-family in tenancy
  Allow group AbstractSecurity to read compartments in tenancy
  Allow group AbstractSecurity to inspect tenancies in tenancy
  Allow group AbstractSecurity to read log-groups in tenancy          allow_service_log_discovery
  Allow group AbstractSecurity to read vss-family in tenancy          allow_vulnerability_scanning
  Allow group AbstractSecurity to read data-safe-family in tenancy    allow_data_safe
  Allow group AbstractSecurity to read bastion-family in tenancy      allow_bastion
AbstractSecurityStreaming  (only with enable_streaming)
  Allow group AbstractSecurity to use stream-pull in compartment id <stream compartment>
AbstractSecurityConnectorHub-<region>  (Oracle's default policy for a Streaming target)
  Allow any-user to use stream-push in compartment id <stream compartment> where all
    {request.principal.type='serviceconnector', target.stream.id='<stream>', request.principal.compartment.id='<connector compartment>'}
AbstractSecurityScanning  (only with enable_vss_scanning)
  Allow service vulnerability-scanning-service to manage instances | read compartments | read vnics | read vnic-attachments in compartment id <scanned compartment>
```

**Split or limit the access.** `policy_layout = "by_source"` writes the same statements as one policy per source.
`read log-content` is in both the Audit and the service log policy, so removing one does not stop the other.
`service_log_read_compartment_ocids` limits `read log-content` and `read log-groups` to the listed compartments and
everything below them. Whether Audit still validates with `read log-content` limited has not been tested; if it is
refused, clear the list. Changing the layout on a live stack replaces the policies, so expect a short gap.

`oci_identity_group` and `oci_identity_user` create the group and user through the IAM API. With
`create_group = false`, the module looks up an existing group of that name and adds the new user to
it. For an identity domain other than Default, create the group and user in that domain yourself,
then set `identity_domain_name`, `create_group = false` and `create_user = false`. The module then
creates only the policies, which name the group `'<domain>'/'AbstractSecurity'`.

To create the Abstract configuration without the form, run the [connect template](../../modules/connect/) next.

What it does not do: it never handles the private key, and it does not register databases in Data
Safe, create bastions or change Audit (Audit is always on). Data Safe and Bastion only need their
policy lines.

## Service logs

OCI has no tenancy-wide switch for service logs. Each log is enabled on one resource, whichever way
Abstract then collects it. The module offers two ways to do that.

**Bulk, by compartment.** Set `bulk_log_compartment_ocids` (or `bulk_log_compartments_csv` in
Resource Manager). For what it finds in those compartments, the module enables:

| Log | Switch | Default | `service` / `category` |
|---|---|---|---|
| VCN flow logs, whole VCN | `bulk_vcn_flow_logs` | on | `flowlogs` / `vcn` |
| Object Storage write events | `bulk_bucket_write_logs` | on | `objectstorage` / `write` |
| Object Storage read events | `bulk_bucket_read_logs` | off (busy on a data bucket) | `objectstorage` / `read` |
| Vault crypto operations | `bulk_vault_logs` | off | `keymanagementservice` / `cryptooperations` |
| Load balancer access and error | `bulk_load_balancer_logs` | off | `loadbalancer` / `access`, `error` |
| WAF | `bulk_waf_logs` | off | `waf` / `all` |
| Network Firewall threat and URL; traffic only with a stream | `bulk_network_firewall_logs` | off | `ocinetworkfirewall` / `threatlog`, `url_log`, `trafficlog` |
| API Gateway access and execution | `bulk_api_gateway_logs` | off | `apigateway` / `access`, `execution` |
| Functions invocations | `bulk_functions_logs` | off | `functions` / `invoke` |
| Private DNS queries | `bulk_dns_resolver_logs` | off (busy) | `dns` / `private_resolver_query_response` |
| Kubernetes API server | `bulk_oke_api_logs` | off | `oke-k8s-cp-prod` / `kube-apiserver` |
| Site-to-Site VPN | `bulk_vpn_logs` | off | `oci_c3_vpn` / `read` |

This is the pattern of Oracle's landing-zone logging module (`oci-landing-zones/terraform-oci-modules-observability//logging`),
written natively so the stack has no external module. Buckets whose names start with `oci-logs.` are OCI's own (the flow-log archive
bucket) and are skipped. Set `bulk_include_child_compartments = true` to
cover every compartment below the listed ones; with the root compartment listed, that is the whole tenancy. Without
it, list each compartment. A tenancy with more than 500 logs in a region needs a higher limit from Oracle first.
`bulk_flow_capture_filter_ocid` puts one capture filter on every bulk flow log. **Resources created after a run are not logged until
the stack is applied again.**

**Logs that already exist.** OCI allows one log per resource and category
([Oracle](https://docs.oracle.com/en-us/iaas/Content/Logging/Task/enabling_logging.htm)). Bulk finds the ones that a landing zone or
another team already made, leaves them where they are (also a VCN whose subnets, in whatever compartment, all have a flow log), and lists them in the output `service_logs_skipped`. Abstract still reads
them, unless the configuration names its log groups: then add those groups to the list. One marked `(switched off)` collects
nothing until somebody enables it.

**One by one.** `service_logs` lists each log by name:
`{ service, resource, category, log_group = "pull" | "stream" }`. In Resource Manager, use the
"Service logs (JSON)" box. These ids were checked against Oracle's own Terraform (provider examples,
oracle-devrel, oracle-quickstart and oci-landing-zones repositories). `objectstorage` and `flowlogs` were also
created by this module.

| Service | `service` | `category` | `resource` |
|---|---|---|---|
| Object Storage | `objectstorage` | `write`, `read` | bucket **name** |
| Vault | `keymanagementservice` | `cryptooperations` | vault OCID |
| VCN flow logs | `flowlogs` | `all` (subnet), `subnet`, `vcn`, `vnic` | subnet, VCN or VNIC OCID |
| WAF | `waf` | `all` | web app firewall OCID (not the policy) |
| Load Balancer | `loadbalancer` | `access`, `error` | load balancer OCID |
| Network Firewall | `ocinetworkfirewall` | `threatlog`, `trafficlog`, `url_log`, `tunnellog` | firewall OCID |
| API Gateway | `apigateway` | `access`, `execution` | deployment OCID |
| Functions | `functions` | `invoke` | application OCID |
| DNS resolver queries | `dns` | `private_resolver_query_response` | the VCN's private resolver OCID |
| Connector Hub | `och` | `runlog` | connector OCID |

A log belongs in one group only, so nothing is collected twice.

### The listing guard

**Measured 2026-12-25:** OCI's ListBuckets call intermittently answers `404 NamespaceNotFound` for a
namespace that exists (2 of 5 CLI calls in a row). The provider reads that answer as "no buckets",
so in 1 of 4 plans Terraform proposed to **destroy** a bucket's write log. The module therefore
stops instead: before it plans, it lists the `flow-`, `bucket-write-`, `bucket-read-` and `bulk-` logs that
already exist in its log groups, and if discovery did not return the VCN or bucket behind one of
them, the plan fails, names each log and says why it would go. Run the plan again. There is one guard per log group, because on the run that first
creates `abstract-security-stream` that group's listing is not known until apply. The guard also decides while
planning when the log group itself changes in the same run (a tag, for example), when a log group is about to be removed
(streaming off, another layout), and when somebody renamed the log group in the Console. After the guard went in, 10 plans in a row showed no changes, and a deliberate
empty discovery stopped the plan as designed.

The cost: switching a bulk toggle off, or deleting a VCN or bucket, needs its log deleted in the
Console first. The error message says so. With `log_group_layout = "by_service"`, a kind that is switched off altogether is not
guarded: its log group goes, and the logs in it.

**Another compartment.** Changing `compartment_ocid` on a stack that was applied stops the plan. It would
otherwise delete every log found in bulk.

**A log you want to keep longer.** Name it in `service_logs_json` by the name it has already, for example
`{"bucket-write-finance": {"service": "objectstorage", "resource": "finance", "category": "write", "retention_days": 90}}`. The log
stays and takes the new retention. Under another name the plan stops.

**Streaming off, or back to one log group.** OCI deletes only an empty log group, so the logs move out first, in the
same run.

## When to stream

Logging Search reads up to 1,000 records per page. With Abstract's pacing, the modelled ceiling is
about 85,000 records per minute per region (100 queries per minute, 0.7 s between pages). This is a
model, not a measurement. Turn Streaming on when the observable signs appear: the integration's
search checkpoint falls further behind on each run, or OCI answers 429.

With `enable_streaming = true`, logs with `log_group = "stream"` go into `abstract-security-stream`
and a connector carries them to the stream. `bulk_flow_logs_to_stream = true` sends every bulk flow
log there. Moving a log between groups is an in-place update; the log is not recreated.

Connector Hub reads the group through Logging Search, which only sees a log some minutes after the
log is created or moved in. **Measured 2026-12-25:** the connector create failed twice with
`400-InvalidParameter, Invalid query. No log sources found to be read`, and Logging Search refused
the group with the same message, for 4 to 5 minutes after the flow log moved in; then both worked.
The module waits 8 minutes (`time_sleep.stream_logs_searchable`, hashicorp/time) before creating
the connector. The wait runs once, when the stream log group is created.

Never stream Audit while also pulling it: the stream's de-duplication keys on partition and offset,
not on the Audit event id, so the same event would arrive twice.

### More than one stream

`extra_streams` adds a log group, stream, connector and policy per key. Point a log at one with
`log_group = "<key>"`. Use it when two busy logs need different filters or retention, or when one stream refuses
writes. `connector_filter` applies to the main stream; each extra stream has its own `filter`.

## Examples

| File | Design |
|---|---|
| [one-region-pull](examples/one-region-pull.tfvars.example) | Pull only, every compartment, no stream. Start here |
| [busy-network](examples/busy-network.tfvars.example) | Flow logs through a stream, everything else pulled |
| [two-streams](examples/two-streams.tfvars.example) | Flow and firewall logs on separate streams: a filter on one, longer retention on the other |
| [second-region](examples/second-region.tfvars.example) | Every region after the first |
| [split-policies](examples/split-policies.tfvars.example) | One policy per source, service logs limited to compartments |

The tests in `tests/` run each design against a mocked provider: `terraform test` (Terraform 1.7 or later).

## Defined tags

`defined_tags = { "Finance.CostCenter" = "42" }`, or in the form `Finance.CostCenter=42,Operations.Owner=secops`. The tag
namespace and the key must exist in the tenancy. Terraform then manages the defined tags of what it made: the two that OCI adds
by itself (`Oracle-Tags.CreatedBy` and `Oracle-Tags.CreatedOn`) are left alone, and any other one that a tag default or a person
added is taken off again, so list it here too. With both inputs empty no defined tag is touched. Emptying them later leaves the
tags where they are.

Everything here that can carry a defined tag gets them. The API key, the user's capabilities, the group membership and the Cloud
Guard settings cannot.

## What it costs

| Item | Cost | Source |
|---|---|---|
| IAM (group, user, policies) | Free | |
| Logging | First 10 GB of log storage per month free, then $0.05 per GB per month | [OCI price list](https://www.oracle.com/cloud/price-list/), Observability and Management, Logging |
| Connector Hub | Free; you pay for the source and target services | [Connector Hub pricing](https://www.oracle.com/application-development/connector-hub/) |
| Streaming (only when enabled) | $0.025 per GB PUT or GET, plus $0.0002 per GB-hour stored. Within the default service limits there is no per-partition charge. Beyond them, Oracle charges a minimum of 10 GB per hour for every 50 partitions | [OCI price list](https://www.oracle.com/cloud/price-list/), Streaming |
| Cloud Guard | Free (Instance Security Enterprise is separate and not enabled here) | [OCI price list](https://www.oracle.com/cloud/price-list/), Cloud Guard |
| Vulnerability Scanning | Free | [OCI price list](https://www.oracle.com/cloud/price-list/), Vulnerability Scanning |

Prices were read from the price list on 2026-12-25 and are list prices in USD. The default (pull)
layout has no Streaming cost. With Streaming, each GB of streamed logs costs about 2 x $0.025 (one
PUT by the connector, one GET by Abstract) plus storage for the retention period.

## Run it from the CLI

Requirements: Terraform 1.5 or later or OpenTofu 1.6 or later, and an OCI CLI profile for an
administrator who can manage IAM in the root compartment.

```sh
cp terraform.tfvars.example terraform.tfvars    # fill in; it is git-ignored
terraform init
terraform plan -out tfplan
terraform apply tfplan
terraform output abstract_form
```

## Run it from OCI Resource Manager

Use the button at the top. Or upload the zip yourself: Resource Manager, Stacks, Create stack, My configuration, .Zip file. The
"Service logs" section of the form takes the bulk compartments and switches. Untick **Run apply** on the review page, then Actions, Plan, and Actions, Apply with
that plan. The stack's Application Information tab holds the values for the Abstract form.

Resource Manager signs in as you, so leave `config_file_profile` empty. Resource Manager fetches
`hashicorp/time` from the Terraform Registry, which Oracle documents for new stacks
([Supported Terraform Providers](https://docs.oracle.com/en-us/iaas/Content/ResourceManager/Concepts/providers.htm)).

## More than one region

IAM is global and written once, in the home region. Log groups, streams and connectors are regional.
Run the module once per region, using a Terraform workspace or one stack per region:

- First region: the defaults.
- Every other region: `create_iam = false`. If the stream and scanned compartments are the same as
  the first region's, also set `create_compartment_policies = false`, because those policies already
  cover every region. Each region with Streaming still gets its own
  `AbstractSecurityConnectorHub-<region>` policy, because that policy names its own stream.

## Fill in the Abstract form

The default layout needs **one** Abstract configuration. A second is needed only for the stream.

| Abstract form field | Output |
|---|---|
| Tenancy OCID | `tenancy_ocid` |
| User OCID | `user_ocid` |
| Key fingerprint | `fingerprint` (when you passed a public key), or the fingerprint shown in the Console after Add API key |
| API signing private key (PEM) | the private key file you hold. It never goes through Terraform |
| Home region | `home_region` |
| Service log groups | leave blank: the integration reads every log group it can see. With Streaming on, `abstract-security` plus every other log group you still want pulled, comma-separated, but never `abstract-security-stream`. Once filled in, only the listed groups are read |
| Stream OCIDs (second configuration, every source unticked) | `stream_ocids` |

`terraform output abstract_form` prints all of them together, and `service_logs_enabled` lists every
log the run enabled.

## Tear down

```sh
terraform destroy
```

Or use Destroy on the stack in Resource Manager. Notes:

- **Cloud Guard stays enabled.** Destroying `oci_cloud_guard_cloud_guard_configuration` only removes
  it from state; the provider's delete does nothing (`cloud_guard_cloud_guard_configuration_resource.go`).
  The root target and its recipe attachments are deleted. Disable Cloud Guard in the Console if you
  want it off.
- **User capabilities are not restored.** The provider's delete for
  `oci_identity_user_capabilities_management` does nothing, but the user itself is deleted.
- **Things OCI creates for you are left behind.** In a test tenancy, enabling
  flow logs created an archive bucket `oci-logs._flowlogs.<compartment OCID>`, and Log Analytics
  discovered entities for the logged resources. Terraform did not create these, so it does not
  delete them.
- An API key added in the Console is not in Terraform state. If destroy cannot delete the user,
  delete its API keys in the Console and run destroy again (untested).

