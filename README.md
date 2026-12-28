<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/banner-dark.svg">
  <img src="assets/banner-light.svg" alt="Abstract Security for Oracle Cloud Infrastructure: Audit, service logs, Cloud Guard, Vulnerability Scanning, Data Safe and Bastion are read into Abstract Security." width="100%">
</picture>

# Abstract Security for Oracle Cloud Infrastructure

[![checks](https://github.com/IamABS3C/terraform-oci-abstract-security/actions/workflows/ci.yml/badge.svg)](https://github.com/IamABS3C/terraform-oci-abstract-security/actions/workflows/ci.yml)
[![release](https://img.shields.io/github/v/release/IamABS3C/terraform-oci-abstract-security?color=FF216B)](https://github.com/IamABS3C/terraform-oci-abstract-security/releases/latest)
[![License: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-FF216B)](LICENSE)

Terraform and OCI Resource Manager templates that connect an OCI tenancy to Abstract Security. One run creates read-only access, switches on the
service logs it finds missing, and creates the configuration in Abstract.

**Website with the whole deployment guide: https://iamabs3c.github.io/terraform-oci-abstract-security/**

## Quick start

**First time? Follow the [tutorial](docs/TUTORIAL.md):** nine steps, from the two values you need to the first search and the clean-up.

**Guided, in OCI Cloud Shell.** It counts what your tenancy has, explains each choice, and run here it creates nothing until you type `yes`. If you let Resource Manager run it,
Enter at the last question makes the stack and its plan, and you apply in the Console.

```bash
git clone https://github.com/IamABS3C/terraform-oci-abstract-security.git
cd terraform-oci-abstract-security
python3 setup.py
```

[![Open in Code Editor](https://raw.githubusercontent.com/oracle-devrel/oci-code-editor-samples/main/images/open-in-code-editor.png)](https://cloud.oracle.com/?region=home&cs_repo_url=https://github.com/IamABS3C/terraform-oci-abstract-security.git&cs_branch=main&cs_readme_path=docs/TUTORIAL.md&cs_open_ce=true)

**One form, in the OCI Console.** Compartments, regions, groups and secrets are picked from lists, and every field says what we recommend. In this order:

1. In **Abstract**, copy your Vendor Account ID and make an API key that expires in a day.
2. Sign in to **Oracle Cloud** as an administrator of the tenancy you want to connect, and have a shared mailbox ready.
3. Press **Deploy to Oracle Cloud**. Paste the API key, or pick a Vault secret that holds it.
4. On the review page untick **Run apply** and press **Create**. Run **Plan**, read it, then **Apply** that plan. The apply builds the OCI side and creates the integration's configuration in Abstract, switched on.
5. In Abstract, connect the new source to your destinations, and delete the API key.

[![Deploy to Oracle Cloud](https://oci-resourcemanager-plugin.plugins.oci.oraclecloud.com/latest/deploy-to-oracle-cloud.svg)](https://cloud.oracle.com/resourcemanager/stacks/create?zipUrl=https://github.com/IamABS3C/terraform-oci-abstract-security/releases/latest/download/oci-quickstart-security-logs-tenancy.zip)

**No Abstract API key?** Choose `manual`: the run does the OCI side and gives you a sheet with every value for the Abstract form.
**Been here before?** Run it again: it knows what it made and changes only what you change.

Both are described step by step in [docs/QUICKSTART.md](docs/QUICKSTART.md), with Terraform and the by-hand steps. You need the integration
**Oracle Cloud Infrastructure Security Logs** in your Abstract account.

![Quick start](docs/images/quickstart.png)

## Templates

| Template | What it does | Run it | Deploy |
|---|---|---|---|
| **Quick start** (this folder) | Both sides in one run | Once per tenancy | [![Deploy to Oracle Cloud](https://oci-resourcemanager-plugin.plugins.oci.oraclecloud.com/latest/deploy-to-oracle-cloud.svg)](https://cloud.oracle.com/resourcemanager/stacks/create?zipUrl=https://github.com/IamABS3C/terraform-oci-abstract-security/releases/latest/download/oci-quickstart-security-logs-tenancy.zip) |
| [Tenancy](modules/tenancy/) | The OCI side: user, group, policies, log groups, service logs, optional streams | Once per region | [![Deploy to Oracle Cloud](https://oci-resourcemanager-plugin.plugins.oci.oraclecloud.com/latest/deploy-to-oracle-cloud.svg)](https://cloud.oracle.com/resourcemanager/stacks/create?zipUrl=https://github.com/IamABS3C/terraform-oci-abstract-security/releases/latest/download/oci-source-security-logs-tenancy.zip) |
| [Connect](modules/connect/) | The Abstract side: signing key and configurations | Once per tenancy, after Tenancy | [![Deploy to Oracle Cloud](https://oci-resourcemanager-plugin.plugins.oci.oraclecloud.com/latest/deploy-to-oracle-cloud.svg)](https://cloud.oracle.com/resourcemanager/stacks/create?zipUrl=https://github.com/IamABS3C/terraform-oci-abstract-security/releases/latest/download/oci-connect-abstract-tenancy.zip) |
| [Monitoring](modules/monitoring/) | Mail when collection stops or access changes | Once per region | [![Deploy to Oracle Cloud](https://oci-resourcemanager-plugin.plugins.oci.oraclecloud.com/latest/deploy-to-oracle-cloud.svg)](https://cloud.oracle.com/resourcemanager/stacks/create?zipUrl=https://github.com/IamABS3C/terraform-oci-abstract-security/releases/latest/download/oci-monitor-collection-region.zip) |
| [Shared stream, hub](modules/shared-stream-hub/) | One stream for the busy logs of several tenancies | In the hub tenancy | [![Deploy to Oracle Cloud](https://oci-resourcemanager-plugin.plugins.oci.oraclecloud.com/latest/deploy-to-oracle-cloud.svg)](https://cloud.oracle.com/resourcemanager/stacks/create?zipUrl=https://github.com/IamABS3C/terraform-oci-abstract-security/releases/latest/download/oci-source-shared-stream-hub.zip) |
| [Shared stream, spoke](modules/shared-stream-spoke/) | Sends a tenancy's busy logs to the hub | In each source tenancy | [![Deploy to Oracle Cloud](https://oci-resourcemanager-plugin.plugins.oci.oraclecloud.com/latest/deploy-to-oracle-cloud.svg)](https://cloud.oracle.com/resourcemanager/stacks/create?zipUrl=https://github.com/IamABS3C/terraform-oci-abstract-security/releases/latest/download/oci-source-shared-stream-spoke.zip) |

For **another region**, use Tenancy with **Create group, user and root policies** unticked, and **Create the compartment-wide streaming and scanning policies** too when it shares
the first region's compartments. A CLI, module, Git and
private-template route for each: [docs/WAYS-TO-DEPLOY.md](docs/WAYS-TO-DEPLOY.md).

## What is collected

| Source | How it is switched on | In the quick start |
|---|---|---|
| Audit and sign-ins | Always on in OCI, every region and compartment | Always |
| Service logs: network flows, buckets, Vault, WAF, Network Firewall, load balancers, API Gateway, Kubernetes, VPN, Functions, DNS | Once per resource. The template finds them | Recommended kinds below one compartment. Resources already logged are left alone |
| Cloud Guard | Once per tenancy | When it is enabled, or enable it from the form |
| Vulnerability Scanning | A scan recipe and target | Yes. It can create a daily host scan |
| Data Safe | Per tenancy and database | When it is enabled |
| Bastion | Nothing to switch on | Yes |
| Logs too busy to pull | OCI Streaming | Your choice |

Links to Oracle's page for each source: [docs/SOURCES.md](docs/SOURCES.md).

## Access and keys

Abstract gets one OCI user with nine statements, all `read` or `inspect`. Streaming adds one. The OCI private key is made during the run, sent only to
Abstract, and never kept in Terraform or in a file. [Every permission, and why](docs/SECURITY-AND-ACCESS.md).

## What has been tested

| | Applied in a test tenancy | Planned against one | Automated tests |
|---|---|---|---|
| Quick start: access, log group, key, one configuration, one service log, two alarms | Yes, with Terraform | Yes | Yes |
| One configuration per source (`by_source`), six in one run | Yes, with the connect template and Terraform 1.5 | Yes | Yes |
| Quick start: streaming, change notices, Cloud Guard, host scan | No | Yes | Yes |
| Updating a configuration that is already in Abstract | Yes: sources and key replaced, and it collects with the new key | Yes | Yes |
| Connect, with the API key given as `typed_here` | Yes, with Terraform 1.5: configuration created, events arrived | Yes | Yes |
| Guided setup, `setup.py` | Yes, from a workstation. Inside OCI Cloud Shell up to the plan (`--plan-only`) | Yes | Yes |
| Tenancy: access, service logs found in a compartment, a flow-log stream | Yes | Yes | Yes |
| Tenancy: one policy per source | Yes | Yes | Yes |
| Tenancy: its other options | No | Yes | Yes |
| Monitoring: alarms for pulled logs | Yes | Yes | Yes |
| Monitoring: streaming alarms and change notices; shared stream hub and spoke | No | Yes | Yes |
| Quick start in Resource Manager, Abstract side `manual` | Yes | Yes | |
| Leaving compartments out, a condition for the stream, an existing group picked from the list | No | Yes | Yes |
| Quick start in Resource Manager, automatic Abstract side; the other templates there | No | Yes | |

Read the plan before you apply it.

## Documentation

| Page | For |
|---|---|
| [Tutorial](docs/TUTORIAL.md) | A first run, from start to finish |
| [Quick start](docs/QUICKSTART.md) | Every way, every step, checks at the end, and what to do when something stops |
| [Ways to deploy](docs/WAYS-TO-DEPLOY.md) | Button, Cloud Shell, CLI, module, Git, private template |
| [Configuration](docs/CONFIGURATION.md) | Every option of every template, and the Abstract form |
| [Design](docs/DESIGN.md) | Regions, compartments, several tenancies, policies, filters, pull or stream |
| [Landing zones](docs/LANDING-ZONES.md) | Fitting in next to logging you already have |
| [Sources](docs/SOURCES.md) | What each source holds and how to switch it on |
| [Volume and cost](docs/VOLUME-AND-COST.md) | Sizing, and what OCI bills |
| [Security and access](docs/SECURITY-AND-ACCESS.md) | Permissions, keys, CIS items |
| [Monitoring and operations](docs/MONITORING-AND-OPERATIONS.md) | Alarms, routine checks, troubleshooting |

## Help

A problem with a template: [open an issue](https://github.com/IamABS3C/terraform-oci-abstract-security/issues/new/choose), without OCIDs or keys. Your Abstract account or
integration: [contact Abstract Security](https://www.abstract.security/contact-us). A vulnerability: [SECURITY.md](SECURITY.md).

Copyright 2026 Abstract Security. [Apache License 2.0](LICENSE). Oracle and OCI are trademarks of Oracle. This project is not made or endorsed by Oracle.
