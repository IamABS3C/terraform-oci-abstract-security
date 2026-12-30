# Monitoring and operations

## Alarms

The [monitoring template](../modules/monitoring/) creates these. Each query was sent to live
metrics in Abstract's OCI test tenancy on 2026-12-26. "No data" means OCI accepted the query and had nothing to return.

| Alarm | Namespace | Query | Result when tested |
|---|---|---|---|
| Audit not read, critical | `oci_logging` | `SearchSuccess[1h]{namespace = "audit"}.grouping().absent(24h)` | Data |
| Service logs silent, warning | `oci_logging` | `BytesIngested[6h]{logGroupName = "abstract-security"}.grouping().absent(24h)` | Data (tested at 1 h) |
| Connector cannot write, critical | `oci_service_connector_hub` | `ErrorsAtTarget[5m]….sum() > 0` | No data: no errors |
| Connector cannot read, critical | `oci_service_connector_hub` | `ErrorsAtSource[5m]….sum() > 0` | No data: no errors |
| Connector behind, warning | `oci_service_connector_hub` | `DataFreshness[5m]….max() > 1800000` | Data (about 77 s) |
| Stream full, warning | `oci_streaming` | `PutMessagesThrottling.Count[5m]….sum() > 0` | Data (0) |
| Stream not read, critical | `oci_streaming` | `GetMessagesSuccess.Count[10m].groupBy(resourceId).absent(24h)` | **No data**: nobody was reading the stream, and this was tested with one series for all streams. The per-stream form is Oracle's documented one and has not been run. The metric name is Oracle's; the alarm has not been seen firing |

The two alarms for pulled logs were created in a test tenancy on 2026-12-27 and report OK. None has been seen firing. The streaming
alarms and the mail rules for identity, network and Cloud Guard changes were planned, not applied.

- `absent()` compares with recent history, so it reports a source that **stopped**, not one that never started. After 24 hours without data the alarm goes back to OK by itself, with nothing repaired: read the mail, not only the alarm's state.
- Metrics belong to the compartment of the resource. An empty chart usually means the wrong compartment.
- Pending duration is at most one hour; longer waits go into the query interval.

## Is it complete?

| Check | How |
|---|---|
| Every source arrives in Abstract | The first four searches after this table, last 24 hours |
| Every VCN, bucket, firewall and load balancer has a log | `terraform plan` with every kind of log switched on: a missing log shows as an addition |
| Nothing arrives twice | Count one event ID over an hour |
| The stream is keeping up | `DataFreshness` stays under a few minutes |

```
events | where vendor == "Oracle"
events | where vendor == "Oracle" and ['event.category'] == "authentication"
events | where vendor == "Oracle" and ['event.category'] == "file"
events | where vendor == "Oracle" and ['event.category'] == "network" and action == "reject"
```

Counting in OCI, in Logging, Search, Advanced:

```
search "<tenancy-ocid>/_Audit_Include_Subcompartment" | summarize count() as events by type | sort by events desc
search "<compartment-ocid>/<log-group-ocid>" | summarize count() as n by data.action
```

## Routine

| When | Do |
|---|---|
| A new compartment | Nothing for Audit. For its service logs, add it to the bulk list and apply; with `bulk_include_child_compartments` just apply |
| A new VCN, bucket, load balancer | Enable its log, or apply the template again |
| A new region | Tenancy template with `create_iam = false` (and `create_compartment_policies = false` when it shares the stream or scan compartment), then the monitoring template |
| A new tenancy | Tenancy template there, and a new Abstract configuration |
| Every 90 days | Rotate the key ([SECURITY-AND-ACCESS.md](SECURITY-AND-ACCESS.md#keys)) |
| Every month | Run a plan and read the additions; run the four searches |
| Every quarter | Review who can change the policies, log groups and streams. Measure volume again |
| A log grows | Measure, add a capture filter, or move it to a stream |

**Move a log to the stream without a gap:** if **Service log groups** is filled in, add the stream group to it first. Create the stream group and the stream, use Actions, Change log
group on the log, wait about 8 minutes, then create the connector: it cannot be created on an empty group. Then list only
the pulled groups in configuration 1. A few minutes may arrive twice. With Terraform, set
`log_group = "stream"`; the move is an in-place update. When the setup itself switches streaming on, the same run narrows the pull: what Abstract has not read by then is skipped, so let the pull catch up first.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| Validation: not found or not authorized | A statement is missing, the service is off, or the group is in another domain | Check the policy, then the service |
| Data Safe ticked, no events, no error | Statement missing: the API returns an empty list | Add `read data-safe-family` |
| Every flow event twice | Configuration 1 also pulls the streamed group | Fill in Service log groups |
| Flow log empty after a capture filter | No rule matches | End with an include-all rule |
| Connector create fails, "No log sources found to be read" | The log is not searchable yet, 4 to 5 minutes (measured) | Wait; the template waits 8 minutes |
| Plan stops, "Discovery did not return the resources behind" | OCI returned a short list, or the resource is gone, or a VCN or bucket was renamed, or its bulk switch was turned off | Run the plan again. If it repeats, delete that log in the Console |
| 429 in the integration's run log | The search budget of the region is used up, perhaps by another tool | Move the busy log to a stream |
| Stream has messages, none arrive | OCID missing from the configuration, or messages older than the backfill | Check configuration 2 |