# Shared stream across tenancies: hub

<!-- deploy-button:begin -->
[![Deploy to Oracle Cloud](https://oci-resourcemanager-plugin.plugins.oci.oraclecloud.com/latest/deploy-to-oracle-cloud.svg)](https://cloud.oracle.com/resourcemanager/stacks/create?zipUrl=https://github.com/IamABS3C/terraform-oci-abstract-security/releases/latest/download/oci-source-shared-stream-hub.zip)

The button opens OCI Resource Manager's Create stack page with this template's stack selected. Sign in to Oracle Cloud first, in the tenancy you want to connect, as an administrator. Then press the button, fill in the form, untick **Run apply** on the review page and press **Create**. Run **Plan**, read it, and **Apply** that plan.
<!-- deploy-button:end -->

One stream in a hub tenancy that Connector Hub connectors in other tenancies write busy service logs to. Abstract
then reads one stream with one user, instead of one stream per tenancy.

**Status: planned against Abstract's OCI test tenancy on 2026-12-26, never applied, and never run between two
tenancies.** Test it with one spoke and one quiet log before you rely on it.

Use it only when many tenancies have busy logs and one team runs the network. For one or two tenancies, a stream in
each is simpler. Audit is never sent here: each tenancy is pulled by its own Abstract configuration.

## What it creates

| Resource | Name |
|---|---|
| Stream | `abstract-security-shared` |
| Admit policy per source tenancy, root compartment, home region | `AbstractSecuritySharedStreamAdmit-<name>-<region>` |
| Read policy for the Abstract group | `AbstractSecuritySharedStreamRead-<region>` |

Cross-tenancy access needs a pair: **Endorse** where the request starts (the spoke) and **Admit** where it lands
(here). Both only work in the root compartment
([Oracle's tutorial](https://docs.oracle.com/en/learn/cross-tenency-ch-stream)).

## Order

1. Run the tenancy template in the hub, so group `AbstractSecurity` exists.
2. Run this template with each source tenancy's OCID. Note the outputs `stream_ocid`, `hub_tenancy_ocid`, `region`.
3. Run [the spoke template](../../modules/shared-stream-spoke/) in each source tenancy, **in the same region**.
4. Put each spoke's `connector_compartment_ocid` output into `source_tenancies.<name>.connector_compartment_ocid`
   and apply again. The Admit policy then accepts connectors from that compartment only.
5. In Abstract, enter `stream_ocid` under Stream OCIDs in a configuration of its own, signed in as the hub's user with a second API key.
   Or let the [connect template](../../modules/connect/) make it: every source off, `stream_ocids`, and `stream_is_shared = true`.

```bash
cp terraform.tfvars.example terraform.tfvars
terraform init && terraform plan -out tfplan && terraform apply tfplan
```

**Changing the name, partitions or retention makes a new stream** and deletes the old one, with the records Abstract has not read yet. The policies
here follow. Then run every spoke again with the new `stream_ocid`, and change Stream OCIDs in Abstract.

A group outside the Default identity domain: set `identity_domain_name`. The read policy then names `'<domain>'/'<group>'`.

Partitions and retention are fixed when the stream is created: one partition takes 1 MB/s from all tenancies
together. Size it for the sum of their peaks ([VOLUME-AND-COST.md](../../docs/VOLUME-AND-COST.md)).

To shut one tenancy out, remove its entry and apply; its connector should then fail with 404 while the others continue (untested).

Every option: [CONFIGURATION.md](../../docs/CONFIGURATION.md#oci-source-shared-stream-hub).
