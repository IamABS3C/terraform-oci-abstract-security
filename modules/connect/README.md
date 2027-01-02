# Connect an OCI tenancy to Abstract

<!-- deploy-button:begin -->
[![Deploy to Oracle Cloud](https://oci-resourcemanager-plugin.plugins.oci.oraclecloud.com/latest/deploy-to-oracle-cloud.svg)](https://cloud.oracle.com/resourcemanager/stacks/create?zipUrl=https://github.com/IamABS3C/terraform-oci-abstract-security/releases/latest/download/oci-connect-abstract-tenancy.zip)

The button opens OCI Resource Manager's Create stack page with this template's stack selected. Sign in to Oracle Cloud first, in the tenancy you want to connect, as an administrator. Then press the button, fill in the form, untick **Run apply** on the review page and press **Create**. Run **Plan**, read it, and **Apply** that plan.
<!-- deploy-button:end -->

## Before you press the button

Do these in order. The form cannot do the first two for you.

1. **Abstract.** Copy your **Vendor Account ID** (Settings, Instances). Make an API key (Settings, Organization, API Keys, **New API Key**) that
   expires in a day. Check that Connectors, Available shows **Oracle Cloud Infrastructure Security Logs**, marked **Global**.
2. **Oracle Cloud.** Sign in to the [OCI Console](https://cloud.oracle.com) as an administrator and check, in the profile menu at the top right, that it is the tenancy
   you want to connect. Run the [tenancy template](../../modules/tenancy/) and keep its outputs.
3. **Then press Deploy to Oracle Cloud** and paste the API key in step 1 of the form (`typed_here`), or pick a Vault secret that holds it (`vault_secret`). In step 3 of the form
   untick **Cloud Guard problems and sightings** unless Cloud Guard is enabled in OCI.
4. Untick **Run apply** on the review page, press **Create**, then run **Plan**, read it, and **Apply** that plan.
5. In Abstract, open **Pipelines**, find the new configuration and check that it is joined to your destinations. Draw the line if it is not.
6. **Delete the API key in Abstract.** Resource Manager keeps a typed key in the stack and in each of its jobs.

Creates the **Oracle Cloud Infrastructure Security Logs** configuration in Abstract with an Abstract API key, so nobody
fills in the form or carries a private key. Run the [tenancy template](../../modules/tenancy/) first.

**What has been tested:** [table in the README](https://github.com/IamABS3C/terraform-oci-abstract-security#what-has-been-tested). Nothing set up yet? The [quick start](../../README.md) does both sides.

![Connect template](../../docs/images/connect-template.png)

## What it does

1. Checks the Abstract API key, and whether a configuration with this name exists. If it does, it prints what differs from your
   settings and stops there, or updates it with `when_configuration_exists = "update"`.
2. Makes a 2048-bit API signing key in memory. Only the public half becomes a file, for the OCI CLI.
3. Adds the public half to the read-only OCI user.
4. Asks Abstract to validate the settings, and tries again for up to 15 minutes: a new key takes time to work
   everywhere in OCI. Each try prints Abstract's reason.
5. Creates the configuration, switched on. With stream OCIDs, a second one that reads only the streams.
6. Deletes that file. If nothing was created, it removes the public key from the user. Terraform ends the script at once when you interrupt an
   apply, so an unused public key can then stay on the user: the log names its fingerprint before it is added. Delete it in the OCI Console.

## Where the keys are

| Key | Where it is | Where it never is |
|---|---|---|
| OCI private key | In memory while the script runs, then only in Abstract | Files, Terraform state, variables, outputs, logs |
| Abstract API key | The `ABSTRACT_API_KEY` environment variable, an OCI Vault secret, or typed into the form | Terraform state, outputs, logs |

**A typed key** (`abstract_api_key_source = "typed_here"`) is in the Terraform plan file, and Resource Manager keeps it in the stack and in every plan and
apply job. Whoever may read those can read the key. Editing the stack later does not change the finished jobs, so delete the key in Abstract after the run.
With a Vault secret, only the secret's OCID is kept.

An Abstract API key has a name and an expiry date and acts as the user who made it. Make one for this job, let it expire
in a day, and delete it when the configuration is running.

## Run it in Cloud Shell

Nothing to install, and Cloud Shell is signed in as you.

```bash
git clone --branch v1.3.5 https://github.com/IamABS3C/terraform-oci-abstract-security.git
cd terraform-oci-abstract-security/modules/connect
read -rs ABSTRACT_API_KEY && export ABSTRACT_API_KEY      # paste the key, then Enter; nothing is shown
python3 abstract_connect.py --vendor-account-id <Abstract account ID> --name "<tenancy name>" \
  --tenancy-ocid <tenancy_ocid> --user-ocid <user_ocid> --home-region <home_region>
unset ABSTRACT_API_KEY
```

The three OCI values are outputs of the tenancy template. Cloud Guard not enabled? Add `--sources audit,service_logs`, or the validation fails. `python3 abstract_connect.py --help` lists the rest.

## Run it with Terraform

```bash
cp terraform.tfvars.example terraform.tfvars              # fill in; it is git-ignored
read -rs ABSTRACT_API_KEY && export ABSTRACT_API_KEY
terraform init && terraform apply
```

## Run it in Resource Manager

1. Use the button above, or upload the zip from the [latest release](https://github.com/IamABS3C/terraform-oci-abstract-security/releases/latest).
2. Enter your Vendor Account ID. Choose `typed_here` and paste the API key, or `vault_secret` and pick the secret; the person who runs the stack must be able
   to read it.
3. Plan, read it, and apply that plan.
4. Delete the API key in Abstract, and the secret if you made one.

To change only something in OCI later, choose `none`. The script runs, and needs a key, only in these cases:

| `when_configuration_exists` | It runs |
|---|---|
| `keep` | The first time, and when the account, API address, configuration name, layout, tenancy, user, log groups or streams change |
| `update` | When you choose `update`, and when any of those, a source or the home region changes |

Going back from `update` to `keep` runs nothing. A run that failed is tried
again by the next apply, so that one needs a key too, even when you put the old answers back.

With `keep`, switching a source on or off changes nothing in Abstract, and the run does not say so. To change the sources in Abstract, choose `update` and
stay on it until the apply has passed.

## Choose what to collect

| Setting | Default | Turn on when |
|---|---|---|
| Audit, Cloud Guard, service logs | on | The Abstract form's own defaults. Turn Cloud Guard off while it is not enabled in OCI: validation fails |
| Vulnerability Scanning, Data Safe, Bastion | off | The service is in use and its policy line is in place |
| `stream_ocids` | empty | A log is too busy to pull. `service_log_groups` is then required, without `abstract-security-stream`, or every streamed event arrives twice |
| `stream_is_shared` | `false` | The stream is the one of the [shared stream hub](../../modules/shared-stream-hub/) and carries only other tenancies' logs. This tenancy's log groups can then be pulled beside it |

For all six pulled sources, turn on the three that are off, or pass
`--sources audit,cloud_guard,service_logs,vss,data_safe,bastion` to the script. Validation tests each one you select.

**Audit on a stream you already have?** Do not give that stream to Abstract while Audit is ticked. See
[LANDING-ZONES.md](../../docs/LANDING-ZONES.md).

## Change or remove it

- **Change** sources, log groups or streams in Abstract, or here with `when_configuration_exists = "update"` (`--when-exists update` on
  the script). An update keeps the name, route, tags, parsers and paused or running state, makes a new signing key, and names the old one
  for you to delete. With `keep`, the default, a second run leaves the configuration alone and prints what differs. It stops when the
  configuration would miss a log group or stream you gave here, or signs in as a user that no longer exists in OCI: choose `update` then.
- **Switched off in Abstract?** The run says so and leaves it off: nothing is collected until you switch it on there.
- **Deleted in Abstract?** Terraform cannot see that. Type any word in `run_again`, give an API key and apply: the configuration is made
  again. Leave the word there, because each change of it runs the script once more.
- A configuration that reads another tenancy, or belongs to another integration, is refused either way.
- **Replace the key** in Abstract and OCI by hand ([keys](../../docs/SECURITY-AND-ACCESS.md#keys)).
- **Remove it** in this order: delete the configuration in Abstract, delete the API key on the OCI user, then destroy the
  tenancy stack. `terraform destroy` here removes only the record of the run, because removing the rest would mean
  keeping the Abstract API key in state.

## Tests

```bash
python3 -m unittest discover -s tests     # the script, against a simulated API and OCI CLI
terraform test                            # the form's rules; plan only
```
