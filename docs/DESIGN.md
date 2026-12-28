# Design guide

Labels: **measured** in Abstract's OCI test tenancy, **documented** by Oracle, **code** of the released integration,
**untested**.

## Start here

| Situation | Design | Template example |
|---|---|---|
| One tenancy, ordinary volume | One configuration, everything pulled | [one-region-pull](../modules/tenancy/examples/one-region-pull.tfvars.example) |
| One or two very busy logs | Pull everything, stream the busy logs, two configurations | [busy-network](../modules/tenancy/examples/busy-network.tfvars.example) |
| Busy logs that need different filters or retention | One stream each | [two-streams](../modules/tenancy/examples/two-streams.tfvars.example) |
| Several regions | Identity once, log group per region, same configuration | [second-region](../modules/tenancy/examples/second-region.tfvars.example) |
| Access reviewed per source | One policy per source | [split-policies](../modules/tenancy/examples/split-policies.tfvars.example) |
| Several tenancies | One configuration per tenancy | run the tenancy template in each |
| A landing zone, or logs already sent somewhere | Pull next to it, or read its stream | [LANDING-ZONES.md](LANDING-ZONES.md) |
| Several tenancies with busy networks | The same, plus one shared stream | [hub](../modules/shared-stream-hub/), [spoke](../modules/shared-stream-spoke/) |

![Delivery methods](images/delivery-methods.png)

## Delivery methods

| Method | Good for | Limits | Does Abstract read it? |
|---|---|---|---|
| **API pull** | Audit, sign-ins, Cloud Guard, scans, Data Safe, Bastion, ordinary service logs. Nothing to run in OCI; history on the first run | Logging Search: 100 queries a minute, 5 at once per region, 14 days per search (documented). The integration reads 1,000 records a page, 0.7 s apart, at most 500 pages per search window (code) | Yes, the default |
| **OCI Streaming** | Logs that Logging Search cannot keep up with. A 1 to 7 day buffer, several readers | 1 MB/s in and 2 MB/s out per partition; 5 reads a second per partition and consumer group; 50 groups per stream; partitions and retention fixed at creation | Yes, with Stream OCIDs |
| **Object Storage** | Long-term archive, retention rules, legal hold | Batched files; no path in the integration | No |
| **Functions** | Filtering, enriching or reshaping in your own code | 6 MB payload, 300 s synchronous; you own secrets, retries and errors | Only through an HTTP Collector (untested) |
| **Notifications** (HTTPS, email, Slack, PagerDuty, SMS) | Telling a person | 64 KB per published message, 128 KB from Connector Hub, 60 a minute per topic, retries for 2 hours, then dropped | Not for logs. The HTTPS confirmation has not been tested with an HTTP Collector |
| **Events Service** | Reacting to a resource change within seconds | Resource changes only; Audit already records them | Not needed |
| **Queue** | Work between your own programs | Not a log path | No |
| **Kafka clients on OCI Streaming** | An existing Kafka consumer | No Kafka Streams, transactions or compaction | Reads the stream through the OCI API |
| **OCI Streaming with Apache Kafka** | A full Kafka estate | Billed per broker OCPU; not a Connector Hub target | No |

![API pull](images/api-pull.png)

### One, the other, or both

- **Pull only** until a log falls behind. It has the fewest parts, and history arrives on the first run.
- **Pull and stream** when one or two logs are too busy. Each log takes one path. Configuration 1 lists the pulled log
  groups; configuration 2 holds the Stream OCIDs and no ticked source.
- **Stream only** is not a design here: Cloud Guard, Vulnerability Scanning, Data Safe and Bastion do not write
  service logs, so they would need Events rules and lose detail.
- **Pull and archive** when records must outlive OCI Logging (180 days at most). Give the archive connector no filter.
  Keep its bucket in a compartment that bulk logging does not list: every archived file would write a log record.
- **Fan-out to other tools**: one consumer group per tool on the same stream. All groups share 2 MB/s per partition, so
  at full write speed a partition serves two readers.
- **Never** pull and stream the same log. Pulled and streamed records carry different de-duplication keys (code), so
  each event is stored twice. Audit is never streamed.

### Custom paths

A function or a webhook is for a record the integration does not collect. It can post to an Abstract HTTP Collector
(`/v1/logs`, `/v2/logs`, `/v2/logs/json`, token in a header or `?token=`). Events that arrive this way do not pass the
OCI parser, so they need their own. Keep the token in OCI Vault, and return an error when Abstract refuses a batch so
Connector Hub retries. Reference: Connector Hub to a function to HTTPS is Oracle's documented pattern; this repo does
not ship the function.

## Regions and compartments

![One tenancy, several regions](images/regions.png)

| Object | How many | Note |
|---|---|---|
| Group, user, policy, API key | One per tenancy | Created in the home region |
| Log group `abstract-security` | One per region | The same name everywhere keeps the Abstract form short |
| Service log | One per resource and category | In the resource's region; a log can live in another compartment |
| Stream, stream log group, connector | One set per region with busy logs | Connector Hub works inside one region |
| Cloud Guard | One reporting region | Fixed until Cloud Guard is disabled |
| Alarms, topics | One set per region | [monitoring template](../modules/monitoring/) |

- New regions and compartments are found by the integration itself (code). New **resources** are not logged until
  somebody enables their log; apply the tenancy template again to cover them.
- Split log groups by administrator or by who may read them, not by resource. Default limits: 100 log groups and 500
  logs per region (documented).

## Several tenancies

![Organization](images/several-tenancies.png)

OCI Organizations shares billing, governance rules and quotas. It has no organization-wide log (documented), so each
tenancy is connected on its own: its own user, key, policy and Abstract configuration. Name configurations after the
tenancy.

A shared stream saves configurations only for busy logs. It needs an Endorse policy in each spoke's root compartment
and an Admit policy in the hub's, in the same region, and a connector made outside the Console. The pair has been
planned but never run between two tenancies.

## Policies

| Layout | When | Setting |
|---|---|---|
| One policy | One team owns the setup | default |
| One policy per source | Sources have different approvers, or are added over time | `policy_layout = "by_source"` |
| Service logs limited to compartments | Abstract may read only some compartments' logs | `service_log_read_compartment_ocids` |
| Tied to Abstract's addresses | The baseline ties API keys to a network | A condition on each statement; by hand |

More in [SECURITY-AND-ACCESS.md](SECURITY-AND-ACCESS.md).

## Filters

The earlier the filter, the more it saves and the less can be recovered. Collect everything for a few days, measure,
then filter what you can name.

| Place | Matches | Recoverable? | Setting |
|---|---|---|---|
| 1. Capture filter on a flow log | Disposition, CIDR, protocol, port; sampling 1 to 100 % | No: never written | `bulk_flow_capture_filter_ocid` |
| 2. Log filter on the connector | Any field, AND and OR | Yes, in OCI Logging until retention ends | `connector_filter`, or `filter` per extra stream |
| 3. Pipeline function in Abstract | Any parsed field | Not in Abstract | In Abstract |
| 4. Log groups and sources in the configuration | Whole groups or sources | Yes, in OCI | The Abstract form |

- **Traffic that matches no capture filter rule is not logged** (documented). Up to 10 rules, first match wins; end
  with a rule that includes everything.
- A capture filter is shared: changing it changes every flow log that uses it.
- A connector filter accepts `search` and `where` only. Write the condition the way Logging Search accepts it and test
  it there first.
- **Combined or individual?** Use one filter for all flow logs while the rules are the same. Give a log its own stream
  when it needs a different condition, because one connector has one filter for its whole log group.
- Do not filter Audit, sign-ins or Cloud Guard. On an internet-facing network, measure first: where most
  flows are refused scans, keeping only rejects saves little.

## One stream or several

Start with one stream per region. Add another when a log needs its own filter or retention, a team must own its own
stream, or the first stream refuses writes (partitions cannot be added). All stream OCIDs fit in one Abstract
configuration; use one configuration per stream when the streams go to different destinations or one is far busier.
Sizing and cost: [VOLUME-AND-COST.md](VOLUME-AND-COST.md).
