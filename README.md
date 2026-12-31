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

## Get started

**[Open the guide](https://iamabs3c.github.io/terraform-oci-abstract-security/):** a quick start, the whole setup step by step, and a chapter for every log source, with pictures, for the way you choose. You need an administrator of the OCI tenancy, a sign-in to Abstract, and the integration
**Oracle Cloud Infrastructure Security Logs** in your Abstract account.

| Way | Start it | Choose it when |
|---|---|---|
| **Guided setup**, recommended | In OCI Cloud Shell, the three lines below | You have no preference |
| **Form** in the OCI Console | [![Deploy to Oracle Cloud](https://oci-resourcemanager-plugin.plugins.oci.oraclecloud.com/latest/deploy-to-oracle-cloud.svg)](https://cloud.oracle.com/resourcemanager/stacks/create?zipUrl=https://github.com/IamABS3C/terraform-oci-abstract-security/releases/latest/download/oci-quickstart-security-logs-tenancy.zip) [First make the API key and sign in](https://iamabs3c.github.io/terraform-oci-abstract-security/#s-abstract) | You prefer one form |
| **Terraform** | [Fill in terraform.tfvars](https://iamabs3c.github.io/terraform-oci-abstract-security/start/run.html?way=terraform) | Your infrastructure lives in Git or a pipeline |

```bash
git clone https://github.com/IamABS3C/terraform-oci-abstract-security.git
cd terraform-oci-abstract-security
python3 setup.py
```

Cloud Shell reaches only OCI until you choose **Public Network** in its **Network** menu ([if it is not offered](https://iamabs3c.github.io/terraform-oci-abstract-security/#s-shell-net)).

All three show a plan first. **No Abstract API key?** Choose `manual`: the run does the OCI side and gives you a sheet with every value for the Abstract form.

![Quick start](docs/images/quickstart.png)

## Templates

| Template | What it does | Run it | Deploy |
|---|---|---|---|
| **Quick start** (this folder) | Both sides in one run | Once per tenancy, and once more per region with service logs | [![Deploy to Oracle Cloud](https://oci-resourcemanager-plugin.plugins.oci.oraclecloud.com/latest/deploy-to-oracle-cloud.svg)](https://cloud.oracle.com/resourcemanager/stacks/create?zipUrl=https://github.com/IamABS3C/terraform-oci-abstract-security/releases/latest/download/oci-quickstart-security-logs-tenancy.zip) |
| [Tenancy](modules/tenancy/) | The OCI side: user, group, policies, log groups, service logs, optional streams | Once per region | [![Deploy to Oracle Cloud](https://oci-resourcemanager-plugin.plugins.oci.oraclecloud.com/latest/deploy-to-oracle-cloud.svg)](https://cloud.oracle.com/resourcemanager/stacks/create?zipUrl=https://github.com/IamABS3C/terraform-oci-abstract-security/releases/latest/download/oci-source-security-logs-tenancy.zip) |
| [Connect](modules/connect/) | The Abstract side: signing key and configurations | Once per tenancy, after Tenancy | [![Deploy to Oracle Cloud](https://oci-resourcemanager-plugin.plugins.oci.oraclecloud.com/latest/deploy-to-oracle-cloud.svg)](https://cloud.oracle.com/resourcemanager/stacks/create?zipUrl=https://github.com/IamABS3C/terraform-oci-abstract-security/releases/latest/download/oci-connect-abstract-tenancy.zip) |
| [Monitoring](modules/monitoring/) | Mail when collection stops or access changes | Once per region | [![Deploy to Oracle Cloud](https://oci-resourcemanager-plugin.plugins.oci.oraclecloud.com/latest/deploy-to-oracle-cloud.svg)](https://cloud.oracle.com/resourcemanager/stacks/create?zipUrl=https://github.com/IamABS3C/terraform-oci-abstract-security/releases/latest/download/oci-monitor-collection-region.zip) |
| [Shared stream, hub](modules/shared-stream-hub/) | One stream for the busy logs of several tenancies | In the hub tenancy | [![Deploy to Oracle Cloud](https://oci-resourcemanager-plugin.plugins.oci.oraclecloud.com/latest/deploy-to-oracle-cloud.svg)](https://cloud.oracle.com/resourcemanager/stacks/create?zipUrl=https://github.com/IamABS3C/terraform-oci-abstract-security/releases/latest/download/oci-source-shared-stream-hub.zip) |
| [Shared stream, spoke](modules/shared-stream-spoke/) | Sends a tenancy's busy logs to the hub | In each source tenancy | [![Deploy to Oracle Cloud](https://oci-resourcemanager-plugin.plugins.oci.oraclecloud.com/latest/deploy-to-oracle-cloud.svg)](https://cloud.oracle.com/resourcemanager/stacks/create?zipUrl=https://github.com/IamABS3C/terraform-oci-abstract-security/releases/latest/download/oci-source-shared-stream-spoke.zip) |

For **another region**, run the quick start again there with `abstract_setup = connected`, `identity = existing`, `create_policies = false` and the same coverage
([steps](https://iamabs3c.github.io/terraform-oci-abstract-security/#o-ch-region)). Or use Tenancy with **Create group, user and root policies** unticked, and **Create the compartment-wide streaming and scanning policies** too when it shares
the first region's compartments. A CLI, module, Git and
private-template route for each: [docs/WAYS-TO-DEPLOY.md](docs/WAYS-TO-DEPLOY.md).

## What is collected

| Source | How it is switched on | In the quick start |
|---|---|---|
| Audit and sign-ins | Always on in OCI, every region and compartment | Always |
| Service logs: network flows, buckets, Vault, WAF, Network Firewall, load balancers, API Gateway, Kubernetes, VPN, Functions, DNS | Once per resource. The template finds them | Recommended kinds. The guided setup looks in every compartment; the form and Terraform start at one, so choose `tenancy` there. Resources already logged are left alone |
| Cloud Guard | Once per tenancy | When it is enabled, or enable it from the form |
| Vulnerability Scanning | A scan recipe and target | Yes. It can create a daily host scan |
| Data Safe | Per tenancy and database | When it is enabled |
| Bastion | Nothing to switch on | Yes |
| Logs too busy to pull | OCI Streaming | Your choice |

Every source, its service id and its switch: [docs/SOURCES.md](docs/SOURCES.md).

## Access and keys

Abstract gets one OCI user with nine statements, all `read` or `inspect`. Streaming adds one. The OCI private key is made during the run, sent only to
Abstract, and never kept in Terraform or in a file. [Every permission, and why](docs/SECURITY-AND-ACCESS.md).

## What has been tested

| | Applied in a test tenancy | Planned against one | Automated tests |
|---|---|---|---|
| Quick start: access, log group, key, one configuration, one service log, two alarms | Yes, with Terraform | Yes | Yes |
| One configuration per source (`by_source`), six in one run | Yes, with the connect template and Terraform 1.5 | Yes | Yes |
| Quick start: streaming added to a setup that already ran, one Object Storage log | Yes, with Terraform: every event written after the connector existed arrived once | Yes | Yes |
| Quick start: change notices, Cloud Guard, host scan | No | Yes | Yes |
| Updating a configuration that is already in Abstract | Yes: sources and key replaced, and it collects with the new key | Yes | Yes |
| Connect, with the API key given as `typed_here` | Yes, with Terraform 1.5: configuration created, events arrived | Yes | Yes |
| Guided setup, `setup.py` | Yes, from a workstation. Inside OCI Cloud Shell up to the plan (`--plan-only`) | Yes | Yes |
| Tenancy: access, service logs found in a compartment, a flow-log stream | Yes | Yes | Yes |
| Tenancy: one policy per source | Yes | Yes | Yes |
| Tenancy: its other options | No | Yes | Yes |
| Monitoring: alarms for pulled logs | Yes | Yes | Yes |
| Monitoring: streaming alarms | Yes. None has been seen firing | Yes | Yes |
| Monitoring: change notices; shared stream hub and spoke | No | Yes | Yes |
| Quick start in Resource Manager, Abstract side `manual` | Yes | Yes | |
| Leaving compartments out, a condition for the stream, an existing group picked from the list | No | Yes | Yes |
| Quick start in Resource Manager, automatic Abstract side; the other templates there | No | Yes | |

The steps for Fusion applications on the website follow Oracle's documentation and the integration's form. They have not been run against a Fusion environment.

Read the plan before you apply it.

## Documentation

| You want to | Website | In this repository |
|---|---|---|
| Set it up the first time | [Set it up](https://iamabs3c.github.io/terraform-oci-abstract-security/#setup) | [Tutorial](docs/TUTORIAL.md), [Quick start](docs/QUICKSTART.md) |
| Switch on a source, check it, fix it | [Audit](https://iamabs3c.github.io/terraform-oci-abstract-security/#audit), [Service logs](https://iamabs3c.github.io/terraform-oci-abstract-security/#service-logs), [Cloud Guard](https://iamabs3c.github.io/terraform-oci-abstract-security/#cloud-guard), [Scanning](https://iamabs3c.github.io/terraform-oci-abstract-security/#scanning), [Data Safe and Bastion](https://iamabs3c.github.io/terraform-oci-abstract-security/#data-safe), [Streaming](https://iamabs3c.github.io/terraform-oci-abstract-security/#streaming) | [Sources](docs/SOURCES.md) |
| Plan regions, tenancies, policies, cost | [Design](https://iamabs3c.github.io/terraform-oci-abstract-security/#design) | [Design](docs/DESIGN.md), [Landing zones](docs/LANDING-ZONES.md), [Volume and cost](docs/VOLUME-AND-COST.md) |
| Collect Oracle Fusion Applications: HCM, ERP, supply chain, sales and service | [Fusion](https://iamabs3c.github.io/terraform-oci-abstract-security/#fusion) | |
| Approve the access | [Security review](https://iamabs3c.github.io/terraform-oci-abstract-security/#n-security) | [Security and access](docs/SECURITY-AND-ACCESS.md) |
| Change it, fix it, watch it, remove it | [Operate](https://iamabs3c.github.io/terraform-oci-abstract-security/#operate) | [Monitoring and operations](docs/MONITORING-AND-OPERATIONS.md) |
| Look up a setting or call the modules | [Reference](https://iamabs3c.github.io/terraform-oci-abstract-security/#reference) | [Configuration](docs/CONFIGURATION.md), [Ways to deploy](docs/WAYS-TO-DEPLOY.md) |

## Help

A problem with a template: [open an issue](https://github.com/IamABS3C/terraform-oci-abstract-security/issues/new/choose), without OCIDs or keys. Your Abstract account or
integration: [contact Abstract Security](https://www.abstract.security/contact-us). A vulnerability: [SECURITY.md](SECURITY.md).

Copyright 2026 Abstract Security. [Apache License 2.0](LICENSE). Oracle and OCI are trademarks of Oracle. This project is not made or endorsed by Oracle.
