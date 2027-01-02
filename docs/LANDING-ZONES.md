# Landing zones and existing logging

How Abstract fits into a tenancy that was built with an Oracle landing zone, or that already sends its logs somewhere.

Read from the code of [Oracle's Core Landing Zone](https://github.com/oci-landing-zones/terraform-oci-core-landingzone)
v1.6.1 (2026-10-20) and its observability modules. Not run together with these templates in one tenancy.

![Landing zone](images/landing-zone.png)

The picture shows flow logs quiet enough to pull. When they are too busy ([how to tell](VOLUME-AND-COST.md#signs-that-a-log-is-too-busy-to-pull)), read them
from a stream and leave their log group out of the pull configuration.

## The one decision

**Pull Audit, or read it from the landing zone's stream. Never both.** The landing zone's connector, when it is on, sends
tenancy-wide Audit and its flow logs to one target. A pulled record and the same record on a stream have different
de-duplication keys, so Abstract would store every Audit event twice.

| The landing zone's connector sends to | Do this in Abstract |
|---|---|
| Nothing (off, the default) | Pull everything. Nothing to change |
| Object Storage | Pull everything. Leave the archive as it is: it is your long-term copy |
| Streaming (a new stream, or yours) | **Recommended:** pull everything and do not enter that stream's OCID. Other tools keep reading it |
| Streaming, and flow logs are too busy to pull | Enter that stream's OCID, **untick Audit**, and list only log groups that are not on the stream. Audit then depends on the connector |
| Functions or Logging Analytics | Pull everything |

Oracle's `siem-integration` example also puts Cloud Guard problems and Data Safe alerts on the stream as OCI events. Those
have not been tested with the Abstract integration. Pull both instead.

## What the landing zone already gives you

| Landing zone | Default | Effect on the tenancy template |
|---|---|---|
| Flow logs on every subnet it creates, log group `<label>-flow-logs-group` | on | Abstract reads that log group when Service log groups is empty. The quick start and the bulk options leave out a VCN when every one of its subnets has a log, so nothing is stored twice. When only some have one, the VCN gets its own log and those subnets are stored twice |
| Connector Hub, one connector | off | See the table above |
| Network Firewall threat and traffic logs, group `<label>-oci-firewall-log` | with the firewall | Read by Abstract. The bulk options find them and leave them out. They are not on the landing zone's connector |
| Cloud Guard, root target | **on** | Keep `enable_cloud_guard = false`: one target per compartment is allowed |
| Vulnerability Scanning | off; covers its own compartments only | Use `vss_create` there for those hosts, and `enable_vss_scanning` here only for a compartment it does not scan |
| Alerts on changes to users, groups, policies and identity providers, by email | on | It does not list API keys. Keep `watch_identity_changes = true` in the monitoring template to hear about a new or deleted key, and expect two mails for the rest |
| Object Storage write logs | only the connector's own bucket, at `cis_level` 2 | Turn on `bulk_bucket_write_logs` here. CIS 4.17 asks for it |

## Where each object goes

| Object | Place | Setting |
|---|---|---|
| Group, user, `AbstractSecurityPolicy` | Root compartment, home region: the statements read the whole tenancy | `create_iam` |
| Log group `abstract-security`, connector, stream | The landing zone's security compartment | `compartment_ocid`, `stream_compartment_ocid` |
| Alarms and topics | The same compartment | `compartment_ocid` in the monitoring template |
| Tags | Your landing zone's tags on every object that can carry them. List the tags that a tag default adds as well, or the next run takes them off | `freeform_tags`, `defined_tags` |

Prefer one policy per source when different people approve them: `policy_layout = "by_source"`. If your landing zone manages
all IAM in one stack, create the group and user there and set `create_group = false` and `create_user = false`.

## Example: Core Landing Zone, defaults

```hcl
module "abstract" {
  source = "git::https://github.com/IamABS3C/terraform-oci-abstract-security.git//modules/tenancy?ref=v1.3.5"

  tenancy_ocid     = var.tenancy_ocid
  region           = var.region
  compartment_ocid = var.security_compartment_ocid # <service_label>-security-cmp
  freeform_tags    = var.landing_zone_tags

  bulk_log_compartment_ocids      = [var.tenancy_ocid]
  bulk_include_child_compartments = true
  bulk_vcn_flow_logs              = false # the landing zone logs its own subnets
  bulk_bucket_write_logs          = true  # it does not log your buckets
  bulk_vault_logs                 = true
  enable_cloud_guard              = false # already on
}
```

Then run the [connect template](../modules/connect/), which creates the configuration in Abstract.

The template brings its own provider settings, so call it without `count`, `for_each` or `depends_on`. A separate stack or
state file, owned by the security team, is simpler to hand over and is what we recommend.

## Practices for security logging on OCI

| Practice | Why |
|---|---|
| Audit first. It is always on, free and covers every compartment | Sign-ins, API calls and policy changes are there from the first run |
| Decide per log: security needs it, operations needs it, or nobody does | Every log costs storage; diagnostics are rarely worth it for security |
| Enable logs by compartment, and apply again on a schedule | OCI has no tenancy-wide switch. A new bucket or VCN has no log until someone enables it |
| One log group for security, owned by the security team | Fewer people can turn a log off, and one policy covers it |
| One path for each log | Two paths store each event twice |
| Archive separately from collection | OCI Logging keeps logs at most 180 days and Audit 365. Send an unfiltered copy to a bucket with a retention rule |
| Filter late, and only what you can name | A record filtered at the source cannot be recovered |
| Alert on silence | A stopped source looks like a quiet day. The [monitoring template](../modules/monitoring/) does this |
| Read-only access, one user, one key, 90-day rotation | [SECURITY-AND-ACCESS.md](SECURITY-AND-ACCESS.md) |
| Watch the limits: 100 searches a minute, 500 logs and 100 log groups per region | They are shared with everyone in the region |

Which logs to enable first: [SOURCES.md](SOURCES.md). Volume and price: [VOLUME-AND-COST.md](VOLUME-AND-COST.md).
