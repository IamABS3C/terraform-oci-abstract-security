# Security and access

## What Abstract can do in the tenancy

One user, `abstract-security`, in one group, `AbstractSecurity`, with nine statements that are all `read` or `inspect`.
Streaming adds `use stream-pull` on one compartment. Nothing can be created, changed or deleted, with one exception:
reading a stream stores the reader's position in a consumer group on that stream.

| Statement | Needed by | Without it |
|---|---|---|
| `read audit-events in tenancy` | Audit, sign-ins | Validation names Audit |
| `read log-content in tenancy` | Audit, service logs | Validation names Audit |
| `read log-groups in tenancy` | Service logs | No service log is found |
| `read compartments in tenancy` | Service logs, Scanning, Bastion | Compartment listing refused |
| `inspect tenancies in tenancy` | Region list | Validation names it |
| `read cloud-guard-family in tenancy` | Cloud Guard | Validation names it |
| `read vss-family in tenancy` | Vulnerability Scanning | Validation names it |
| `read data-safe-family in tenancy` | Data Safe | **An empty list, no error** |
| `read bastion-family in tenancy` | Bastion | Validation names it |

Two options also let an **Oracle service**, not Abstract, act in one compartment:

| Statement | Made with | For |
|---|---|---|
| `any-user to use stream-push`, only for this stack's connectors and this stream | Streaming | Connector Hub writes logs into the stream |
| `service vulnerability-scanning-service to manage instances`, `read compartments`, `read vnics`, `read vnic-attachments` | The daily host scan | The scanner reaches the hosts. Oracle's own statements |

OCI answers 404 both for "not authorized" and for "not found".

## Practices

| Practice | Why |
|---|---|
| One user for Abstract, in no other group | A change for a person never changes collection |
| One active API key, rotated at least every 90 days | CIS OCI Foundations 3.1.2, items 1.8 and 1.17. Two keys exist only during a rotation |
| Compartment OCIDs in statements, not names | A rename does not break collection |
| Turn on `watch_identity_changes` in one region | An added key or changed policy mails somebody |
| A network source condition, if the baseline asks for it | A stolen key fails from other addresses. Test one statement first; whether every API-key request honours it is not documented |
| Log group, stream and connector in their own compartment | Fewer people can turn a log off |
| Tag what you create, for example `abstract-security = collector` | One search lists every resource of this setup |
| Keep Terraform state in Resource Manager or a private remote backend | State holds OCIDs |

## Keys

- **Automatic:** the [connect template](../modules/connect/), alone or inside the
  [quick start](QUICKSTART.md), makes the key and hands it to Abstract. In Resource Manager that happens on Oracle's job
  runner. The key stays in memory: it is never a file, nobody sees it, and it is not kept in Terraform. Choose this when a person should not carry the file.
- **By hand:** you create the key in the Console and give the private half to Abstract only through the form or an agreed
  secure transfer. No template accepts a private key.
- **Rotate:** add the second key, update the file and fingerprint in every configuration that uses the user, run Validation, choose
  Update connector, confirm new events from each, delete the old key. If a stack holds it as **PUBLIC signing key**, empty that field.
- **Revoke at once:** delete the API key. Collection stops at the next run.

## Data that leaves the tenancy

OCI copies callers' session tokens and authorization headers into some Audit and Object Storage records. The released
integration replaces the ones it recognises with `[redacted by Abstract]` before it sends the event. An archive or a
function you build yourself receives the original record, with the tokens in it: restrict who can read that bucket.

## CIS OCI Foundations 3.1.2 and this setup

| Item | Covered by |
|---|---|
| 4.2 topic and subscription; 4.3 to 4.7 alerts on identity changes | Monitoring template, `watch_identity_changes` (identity providers and their group mappings, groups, policies, users; API keys as well) |
| 4.8 to 4.12 alerts on network changes | Monitoring template, `watch_network_changes` (networks, route tables, security lists, security groups, gateways), in each region |
| 4.13 flow logs for all subnets | Tenancy template, `bulk_vcn_flow_logs` with child compartments |
| 4.14 Cloud Guard in the root compartment | Tenancy template, `enable_cloud_guard` |
| 4.17 write logs for all buckets | Tenancy template, `bulk_bucket_write_logs` |

Item titles were read from a third-party mapping of the benchmark
([Prowler](https://github.com/prowler-cloud/prowler/blob/master/prowler/compliance/oraclecloud/cis_3.1_oraclecloud.json)),
not from the CIS document. The templates have not been assessed by CIS or an auditor.
