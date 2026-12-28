# Collection monitoring: one region

<!-- deploy-button:begin -->
[![Deploy to Oracle Cloud](https://oci-resourcemanager-plugin.plugins.oci.oraclecloud.com/latest/deploy-to-oracle-cloud.svg)](https://cloud.oracle.com/resourcemanager/stacks/create?zipUrl=https://github.com/IamABS3C/terraform-oci-abstract-security/releases/latest/download/oci-monitor-collection-region.zip)

The button opens OCI Resource Manager's Create stack page with this template's stack selected. Sign in, review the variables, then Plan and Apply.
<!-- deploy-button:end -->

Alarms in the customer's own tenancy for the ways OCI log collection stops. A silent source looks like a quiet
day; these alarms tell the two apart, without Abstract involved.

**Status: planned against Abstract's OCI test tenancy on 2026-12-26, never applied.** Every query was run against
live metrics first; [MONITORING-AND-OPERATIONS.md](../../docs/MONITORING-AND-OPERATIONS.md#alarms) lists which
ones returned data.

![Monitoring template](../../docs/images/monitoring-template.png)

## What it creates

| Resource | Name | When |
|---|---|---|
| Notifications topic, one email subscription per address | `abstract-security-alerts-<region>` | always |
| Alarm, critical: nobody has searched Audit for an hour | `abstract-security-audit-not-read` | `alarm_audit_not_read` (default on) |
| Alarm, warning: no service log has written for six hours | `abstract-security-service-logs-silent` | `alarm_service_logs_silent` (default on) |
| Five alarms: connector cannot write, cannot read, is behind; stream full; stream not read | `abstract-security-connector-*`, `abstract-security-stream-*` | `watch_streaming` (default off) |
| Topic and Events rule for changes to users, API keys, groups, policies and identity providers, home region | `abstract-security-alerts-identity`, `abstract-security-identity-changes` | `watch_identity_changes` (default off) |

It only watches. It never changes a log, stream, connector, user or policy.

## Run it

```bash
cp terraform.tfvars.example terraform.tfvars    # fill in; it is git-ignored
terraform init && terraform plan -out tfplan && terraform apply tfplan
```

Or build the stack zip with the [latest release](https://github.com/IamABS3C/terraform-oci-abstract-security/releases/latest) and upload it in Resource Manager.

- Run it once per region that Abstract collects from. Set `watch_identity_changes = true` in **one** run only.
- Set `watch_streaming = true` only where the tenancy template ran with `enable_streaming`.
- Each address gets a confirmation mail and receives nothing until the link in it is opened.
- For Slack, PagerDuty or HTTPS, add a subscription to the topic (`topic_ocid` output).

## Limits to know

- `absent()` alarms compare against recent history. A log that never wrote, or a stream that was never read, does
  not raise them. Prove the first collection by searching in Abstract.
- A person who searches Audit in the Console also counts as a search, so `audit-not-read` can fire late.
- In a region with little traffic, raise `service_logs_silent_hours` (up to 12) or turn that alarm off.
- An administrator who cannot read metrics in the root compartment sets `metric_compartment_ocid` and turns
  `alarm_audit_not_read` off, because Audit searches are recorded at the root.

Every option: [CONFIGURATION.md](../../docs/CONFIGURATION.md#oci-monitor-collection-region).
