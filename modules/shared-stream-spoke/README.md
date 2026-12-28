# Shared stream across tenancies: spoke

<!-- deploy-button:begin -->
[![Deploy to Oracle Cloud](https://oci-resourcemanager-plugin.plugins.oci.oraclecloud.com/latest/deploy-to-oracle-cloud.svg)](https://cloud.oracle.com/resourcemanager/stacks/create?zipUrl=https://github.com/IamABS3C/terraform-oci-abstract-security/releases/latest/download/oci-source-shared-stream-spoke.zip)

The button opens OCI Resource Manager's Create stack page with this template's stack selected. Sign in to Oracle Cloud first, in the tenancy you want to connect, as an administrator. Then press the button, fill in the form, untick **Run apply** on the review page and press **Create**. Run **Plan**, read it, and **Apply** that plan.
<!-- deploy-button:end -->

Enables named busy service logs in one tenancy and sends them through Connector Hub to the stream in the hub
tenancy. Run [the hub template](../../modules/shared-stream-hub/) first.

**Status: planned against Abstract's OCI test tenancy on 2026-12-26, never applied, and never run between two
tenancies.**

## What it creates

| Resource | Name |
|---|---|
| Log group for the busy logs, and the logs named in `service_logs` | `abstract-security-shared-stream` |
| Connector to the hub's stream, with an optional filter | `abstract-security-shared` |
| Endorse policy, root compartment, home region | `AbstractSecuritySharedStreamEndorse-<region>` |

The Console cannot choose a stream in another tenancy, so this connector can only be made through the API, the CLI
or Terraform.

```bash
cp terraform.tfvars.example terraform.tfvars
terraform init && terraform plan -out tfplan && terraform apply tfplan
```

- `region` must be the hub stream's region.
- Name at least one log: Connector Hub refuses an empty log group.
- The apply waits 8 minutes before it creates the connector, because a new log is not searchable at once.
- This tenancy still needs its own Abstract configuration for Audit and every pulled source. In that configuration,
  fill in Service log groups **without** `abstract-security-shared-stream`, or the streamed logs arrive twice.
- `connector_filter` drops records before they reach the hub, for example `data.action = 'REJECT'`.

Every option: [CONFIGURATION.md](../../docs/CONFIGURATION.md#oci-source-shared-stream-spoke).
