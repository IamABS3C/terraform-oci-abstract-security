# Connect OCI to Abstract

New to this? Follow the [tutorial](TUTORIAL.md): one path from start to finish. This page has every way and every detail.

Every way ends the same: a read-only user in OCI, a configuration in Abstract, and Audit and sign-ins arriving from every region
and compartment. Service logs, Cloud Guard and the other sources follow from what you choose.

![Quick start](images/quickstart.png)

## Choose a way

There are three. If you have no preference, use the Deploy button. Use one way for each tenancy, not two: each keeps its own record of what it made.

| | Deploy to Oracle Cloud button | Terraform | By hand |
|---|---|---|---|
| **Choose it when** | You have no preference, or work in the Console | Your infrastructure lives in Git or a pipeline | Nobody may run a stack in this tenancy |
| Where you work | OCI Console, one form | A workstation, a pipeline, or OCI Cloud Shell | OCI Console and the Abstract form |
| What it finds for you | Networks, buckets, vaults and so on, during the plan | The same | Nothing |
| Who handles the OCI private key | Nobody. Made during the run, sent only to Abstract | The same | You download it and upload it |
| Abstract API key | Pasted into the form, or a secret in OCI Vault, or [not needed](#without-an-abstract-api-key) | An environment variable, or not needed | Not needed |
| Terraform state | Kept by Oracle | Yours to keep | None |
| Steps | [Deploy button](#b-resource-manager-form) | [Terraform](#c-terraform) | [By hand](#d-by-hand) |

**Where does Cloud Shell fit?** It is a terminal inside the OCI Console with Terraform installed, not a fourth way. Use it to run Terraform when your computer has none. The button does not use it.

**What is `setup.py`?** A script that asks the form's questions in a terminal and runs the same code. It is optional: see [Setup script](#a-guided-setup).

The button and Terraform run the same [quick start stack](../README.md). More ways, with commands:
[WAYS-TO-DEPLOY.md](WAYS-TO-DEPLOY.md).

**What has been tested.** The [table in the README](https://github.com/IamABS3C/terraform-oci-abstract-security#what-has-been-tested) lists each part: applied, planned or covered by tests only.
Read the plan before you apply.

## Does it create the integration in Abstract?

Yes, with `automatic` (the default) and an Abstract API key. The run adds a configuration of the integration **Oracle Cloud Infrastructure Security Logs** to your
account, switched on, with the user, signing key, sources and log groups filled in. The integration itself must be available in your account. With `manual` you create the
configuration from the [handover sheet](#the-handover-sheet).

If a run cannot reach Abstract, the OCI side stays and you finish with the handover sheet: see [When something stops](#when-something-stops).

## Before you start

In this order: first Abstract, then Oracle Cloud, then the button or Terraform.

1. **Abstract:** check the integration, copy the account ID, make the API key.
2. **Oracle Cloud:** sign in as an administrator, and check in the profile menu that it is the tenancy you want to connect. Have the mailbox ready.
3. **Run it:** press **Deploy to Oracle Cloud**, or run Terraform.


| Need | For | Check |
|---|---|---|
| The integration **Oracle Cloud Infrastructure Security Logs** in your Abstract account | All | Connectors, Available, search Oracle: a card marked **Global** |
| An OCI administrator who can create groups, users and policies in the root compartment | All | |
| An Abstract API key of a user who can create configurations, expiring in a day | Button and Terraform, unless you choose `manual` | In Abstract: Settings, Organization, API Keys, **New API Key**. It is shown only once |
| Your Abstract account ID | Button and Terraform, unless you choose `manual` | In Abstract: Settings, Instances, **Vendor Account ID**. It is not the Organization ID |
| An OCI vault with a symmetric key | Button, only with `vault_secret` | [Create a vault](https://docs.oracle.com/en-us/iaas/Content/KeyManagement/Tasks/managingvaults_topic-To_create_a_new_vault.htm), then [a key](https://docs.oracle.com/en-us/iaas/Content/KeyManagement/Tasks/managingkeys_topic-To_create_a_new_key.htm) in it |
| The API key as a secret in OCI Vault | Button, only with `vault_secret` | [Below](#put-the-abstract-api-key-in-oci-vault) |
| A shared mailbox that is not on another OCI user | All | OCI sends key notices to it |

If the group `AbstractSecurity` or the user `abstract-security` already exist, choose other names, or use the existing ones (step 7 of the
form). Policy names are fixed: see [already exists](#when-something-stops).

<a id="b-resource-manager-form"></a>

## Deploy to Oracle Cloud button

### 1. Decide how to give the Abstract API key

| | `typed_here` | `vault_secret` (default) |
|---|---|---|
| You do | Paste the key into the form | Store it as a secret first, then pick it from a list |
| You need | Nothing more | A vault and an encryption key |
| OCI keeps the key | In the stack and in each of its jobs, readable by whoever may read those | Only in Vault. The stack holds the secret's OCID |
| Choose it when | It is a first run or a test, with a key that expires in a day | Others may read your stacks, or your rules ask for it |

Either way, delete the key in Abstract after the run. For a later change that touches only OCI choose `none`. If Abstract has to change too, the apply stops and asks
for a key.

#### Put the Abstract API key in OCI Vault

Only with `vault_secret`.


In the OCI Console, open Identity & Security, Secret Management, **Create secret**. Pick the compartment, vault and encryption key, choose **Manual
secret generation**, leave the content as plain text and paste the API key
([Oracle](https://docs.oracle.com/en-us/iaas/Content/secret-management/Tasks/create-secret.htm)).

The person who runs the stack must be able to read it. An administrator already can. For anyone else:
`Allow group <group> to read secret-bundles in compartment id <compartment-ocid>`.

### 2. Create the stack

The form looks up your compartments, regions, groups, identity domains and Vault secrets, so you pick them from lists. Answer steps 1, 2, 3 and 7: step 3
decides which service logs you get. **Next** stays on the page and marks any needed field that is empty.

Press **Deploy to Oracle Cloud** in the [quick start's page](../README.md), or download the zip and
use Developer Services, Resource Manager, Stacks, **Create stack**, My configuration, .Zip file.

| Step | What you choose | Suggested |
|---|---|---|
| 1. Abstract | Who creates the configuration, **Abstract account ID (Vendor Account ID)**, **How you give the Abstract API key** and the key or its secret, name, what to do when the name exists, one configuration or several, backfill | `automatic`, `OCI - Pull`, `keep`, one, 24 hours |
| 2. Region and compartment | Region, and the compartment that holds the log groups. The list shows every OCI region: the plan stops at one your tenancy is not subscribed to, and lists yours | A security compartment, or the root |
| 3. Service logs | One compartment, everything below it, or the whole tenancy; more compartments; compartments to leave out; recommended kinds, everything, or your own choice; a capture filter for flow logs; one log group or one per kind | The form starts at the compartment of step 2 and those below it. Choose `tenancy`, or pick the compartment that holds your workloads: logs elsewhere stay off, while Audit still looks fine. Recommended kinds |
| 4. More sources | Cloud Guard and Data Safe (`auto` collects them when they are enabled), Vulnerability Scanning, Bastion, a daily host scan | `auto`; Vulnerability Scanning and Bastion on; the daily host scan off, unless nothing scans your hosts yet |
| 5. Streaming | A stream for flow logs and firewall traffic, and a condition that keeps only some records. OCI bills for it | Off |
| 6. Alarms | Mail when collection stops, or when access, networks or Cloud Guard problems change | On, with your team's address |
| 7. The read-only user | New, or an existing group and user (the group and its domain are picked from lists); names, one policy or one per source | New, one policy |

Fields appear only when a choice needs them, and each one says what it does, when to choose it, and what changing it later does.

### 3. Plan, then apply

On the review page untick **Run apply** if it is ticked (OCI ticks it when you come from the button), then press **Create**. On the stack's page choose **Actions**, **Plan**, and read the job's log. With `automatic` and one policy the plan adds 8 resources, plus one for each service log. Alarms add four more, plus one for each further address. It changes and destroys nothing. The end of the
log lists `recommendations` for this tenancy, and `compartments_covered` by full path: check that none is missing. The output
`service_logs_skipped` lists resources that already have their log: OCI allows one per resource and category, so those stay where they
are, and Abstract reads them there. Then choose **Actions**, **Apply**, and set
**Apply job plan resolution** to that plan instead of **Automatically approved**.

The last resource waits until OCI accepts the new key everywhere. One configuration usually takes three to
seven minutes. The run tries for up to 15 minutes for each configuration. "Not ready yet, trying again" in the log is normal.

### 4. Route it

In Abstract, open **Pipelines**, find the new configuration in the Source column, and see which destinations it is joined to.
Abstract may have joined it to your account's default destinations already. Drag its arrow to any that is missing: nothing reaches a destination without a route.

### 5. Verify and clean up

Continue at [Verify](#verify). Then delete the Abstract API key in Abstract, and schedule the Vault secret for deletion if you made one.

<a id="c-terraform"></a>

## Terraform

```bash
git clone --branch v1.3.4 https://github.com/IamABS3C/terraform-oci-abstract-security.git
cd terraform-oci-abstract-security
cp terraform.tfvars.example terraform.tfvars              # fill in; remove config_file_profile in Cloud Shell
read -rs ABSTRACT_API_KEY && export ABSTRACT_API_KEY      # paste the key, then Enter; nothing is shown
terraform init
terraform plan -out=plan.bin
terraform apply plan.bin
unset ABSTRACT_API_KEY
```

It needs `python3`, `openssl` and the OCI CLI beside Terraform or OpenTofu; Cloud Shell has them ([choose Public Network first](WAYS-TO-DEPLOY.md#cloud-shell-and-code-editor)). Then steps 4 and 5 above. To keep the
two sides in separate states, run the [tenancy template](../modules/tenancy/) and then the
[connect template](../modules/connect/).

<a id="a-guided-setup"></a>

## Setup script

Optional. It asks the same questions as the form, in a terminal, and explains each one.

In the OCI Console, open **Cloud Shell**, choose **Public Network** in its Network menu, get the templates ([how](WAYS-TO-DEPLOY.md#cloud-shell-and-code-editor)), and run:

```bash
python3 setup.py
```

| Step | It shows or checks | It asks |
|---|---|---|
| Look | Regions, compartments, Cloud Guard, and how many resources of each kind can be logged. Read-only | The region, if you have several |
| An earlier run | Your earlier answers, and what this stack made | Change it, start over, or leave it |
| 1. Abstract | The key works, the account, the integration is available. When the name exists: what that configuration collects | Who creates the configuration, API key, account ID, name, one configuration or several. For a name that exists: leave it, update it, or another name |
| 2. Service logs | Resources by compartment, and about how many logs a choice makes | Where, which compartments to leave out, which kinds, one log group or one per kind, stream or pull, and a condition for the stream |
| 3. More sources | Whether Cloud Guard is on; scan targets, databases and bastions found | Which to collect, how far back to read |
| 4. Access | Groups, users and policies already there, and which of them this stack made | New ones, existing ones as they are, or take the existing ones over; names, one policy or one per source |
| 5. Alarms | | Mail when collection stops, or when access, networks or Cloud Guard problems change |
| Run | The full plan, what we recommend for this tenancy, and by name anything it would delete or replace | Here or in Resource Manager. Here, nothing is created until you type `yes`; deleting needs the word `delete` first |
| Result | The [handover sheet](#the-handover-sheet) | |

Run here, nothing is created until you type `yes`. If you choose Resource Manager at the end, the key must be [in OCI Vault first](#put-the-abstract-api-key-in-oci-vault); `y` or Enter
then makes the stack and its plan, removals are only listed, and you apply in the Console.

Press Enter to take a suggested answer. The answers are saved in `terraform.tfvars`, without the key. `python3 setup.py --help` lists
the options: `--plan-only`, `--answers-only`, `--stack`, `--handover`.

Terraform's state stays in that folder in Cloud Shell. Copy it somewhere you keep, or let Resource Manager run the stack.

Then [route it](#4-route-it) and [verify](#verify).

## Without an Abstract API key

Choose `manual` in step 1 (`abstract_setup = "manual"`). The stack does the OCI side and sends nothing to Abstract. Its output
**Handover sheet** then holds every value to copy, under the labels of the Abstract form, one block for each configuration to create.

To have the key's fingerprint on the sheet as well, make the signing key first and give the stack the **public** file:

```bash
cd ~
openssl genrsa -out abstract-oci-key.pem 2048
openssl rsa -in abstract-oci-key.pem -pubout -out abstract-oci-public.pem
```

The setup script asks for its path: `~/abstract-oci-public.pem`. In the form, paste the file's contents into **PUBLIC signing key**, step 7. With Terraform, before every
plan and apply: `export TF_VAR_api_public_key_pem="$(cat ~/abstract-oci-public.pem)"`.

Without it, add an API key to the user in the OCI Console after the apply, and download the private file there. Then continue at
[Abstract](#abstract) and delete the private file when the configuration works.

## The handover sheet

Every run ends with one sheet of plain text, without any key. The setup script prints it and saves it as `abstract-handover.txt`;
`python3 setup.py --handover` prints it again. In Resource Manager, open the stack's Application Information tab and press
**Copy** beside Handover sheet: the page shows only its first words.

| Part | Holds |
|---|---|
| 1. In Abstract | Each configuration, field by field: name, tenancy, user, fingerprint, region, sources to tick and untick, log groups, streams, backfill |
| 2. Access in OCI | Group, user, and every policy statement word for word |
| 3. Made in OCI | Log groups, each service log switched on, the ones that existed already, stream, alarms and mail rules |
| 4. Every source | Collected or not, and how to turn it on |
| 5. Recommended for this tenancy | Advice from what the run found: for example Cloud Guard is off, or flow logs to measure |
| 6. To do | What is left, in order |

It names accounts and compartments: share it like any internal record.

## Change it, add to it, or use it again

Work on the **same** stack or folder. A second stack with the same names does not know what the first one made.

| You want | Setup script | Resource Manager | Terraform |
|---|---|---|---|
| Log new networks, buckets and so on | Run it again. To "Who does the Abstract side" answer **Nobody**, so no API key is needed. Press Enter through the rest | Plan, Apply | Plan, apply |
| Another compartment, source kind or alarm | The same, and change that answer | **Edit** on the stack's page, change it, Plan, Apply | Change the variable |
| Another source in the configuration, or other log groups | Answer **Overwrite** when it finds the name | Set "If that name is in Abstract already" to `update` | `when_configuration_exists = "update"` |
| The newest version of the templates | `git pull`, then run it again | **Edit** on the stack's page, upload the new zip | `git pull`, or raise `ref` in a module block, then `terraform init -upgrade`, plan, apply |
| Another region | Run it in a second folder, and choose that the tenancy is in Abstract already | A new stack, `connected` in step 1 and `existing` in step 7, **Create the read-only policies** off, and the same coverage setting as the first stack | `abstract_setup = "connected"`, `identity = "existing"`, `create_policies = false`, `log_coverage` as in the first |
| Another tenancy | Run it there, with its own configuration name | The same | The same |

**Another region with streaming or a host scan.** When it uses the same compartments as the first region, also turn off
**Create the policies for streaming and the host scan** (`create_compartment_policies`), but only if the first stack made those policies already. The handover sheet gives the new stream's OCID. Add it by hand to the configuration that reads streams, not to the one that pulls.

**Streaming beside a configuration that exists.** Choose `update` as well. Left as it is, that configuration would pull the streamed logs a
second time, so the run stops and says so. With `manual` nothing stops: set **Service log groups** in Abstract yourself. After the run, connect the new source `OCI - Pull - streams` to your destinations in Pipelines.

**Stopping a stream: not with release 1.3.4 or older.** OCI refuses to delete a log group that still holds logs, so the run stops half way and flow logs
can stop arriving. Leave the stream on until a newer release is out. The same happens when `log_group_layout` goes from `by_service` back to `single`.
With a newer release: deactivate the connector `abstract-security` in OCI first. Wait until the Execution History of `OCI - Pull - streams` shows runs that process no events, then switch
that configuration off. Straight away, turn streaming off here with `update` and an API key. In any other order, records still in the stream are lost.

**What an update does.** It needs an Abstract API key again. It overwrites the sources, log groups, streams and user of that configuration. Its name, route, tags, parsers
and paused or running state stay. Abstract never gives a stored key back, so an update makes a new signing key: the user needs a free
slot, and the log names the old key. Other configurations may still use it: delete it only when none shows its fingerprint and events arrive. A configuration that reads another tenancy is never touched.

**Before you delete the API key,** set the field back to `keep`, then plan and apply once more. Left on `update`, the next change runs the Abstract step again
and stops without a key. Answered `connected`? Set it back to `automatic` before you change a source or a stream, or Abstract never hears of it.

**One line always reads as destroyed after such a change:** `module.connect.terraform_data.connect` "must be replaced". It is the stack's own
note that the Abstract step ran. Nothing in OCI is deleted by it, but that step needs an API key. Treat every other "destroyed" or "must be replaced" as real.

**When the objects exist but the state is gone.** The setup script compares the plan with the tenancy. For a group, user, policy, log
group, log, topic or alarm that exists already it offers to take it over: it writes Terraform `import` blocks to `adopt.tf` and plans
again. The file lasts for that run only. For your own Terraform folder run it without `--stack`; it writes `terraform.tfvars` and keeps yours as `terraform.tfvars.before`. In Resource Manager, run `python3 setup.py --stack`, and once more after the apply to take the file out. Things that no Abstract template made are marked, and taking those over is never the suggested answer.

**What a plan may remove.** With one log group, logging fewer compartments or kinds stops the plan with "Discovery did not return the resources
behind": delete those logs in the Console (Logging, Log groups), then plan again. With one log group per kind, a kind you drop is deleted with
its group. Switching `log_group_layout` from `single` to `by_service` moves logs. Changing the compartment of the log group deletes every log with its records: set the old one back. Changing the group name or stream size replaces what they name. The plan lists each one. **Never change the region of an applied stack:** the plan may
show only new objects, while the old ones stay behind, still running and no longer managed. Use one stack or folder per region.

**Release 1.1.0 and earlier: upload 1.1.1 before you apply again.** When a logged resource was in another compartment than the log group, a
second apply deleted its log and made a new one, which can lose the records it held in OCI. From 1.1.1 the same plan shows no changes.

<a id="d-by-hand"></a>

## By hand

### OCI Console

1. **Group.** Identity & Security, Domains, Default, User management, Groups, Create group: `AbstractSecurity`.
2. **User.** Same domain, Users, Create user: `abstract-security`, the shared mailbox, and **Use the email address as the
   username** off. Assign it to `AbstractSecurity` only.
3. **Policy.** Identity & Security, Policies, the **root** compartment, Create policy, Show manual editor:
   `AbstractSecurityPolicy`.

   ```
   Allow group AbstractSecurity to read audit-events in tenancy
   Allow group AbstractSecurity to read log-content in tenancy
   Allow group AbstractSecurity to read cloud-guard-family in tenancy
   Allow group AbstractSecurity to read compartments in tenancy
   Allow group AbstractSecurity to inspect tenancies in tenancy
   Allow group AbstractSecurity to read log-groups in tenancy
   Allow group AbstractSecurity to read vss-family in tenancy
   Allow group AbstractSecurity to read data-safe-family in tenancy
   Allow group AbstractSecurity to read bastion-family in tenancy
   ```

   In a domain other than Default, write the group as `'<domain>'/'AbstractSecurity'`.
4. **API key.** The user, API keys, Add API key, Generate API key pair, **Download private key**, Add. Copy the user,
   fingerprint and tenancy lines of the configuration file preview.
5. **Service logs, if wanted.** Observability & Management, Logging, Log Groups, Create log group: `abstract-security`. Then
   Logs, Enable service log, once per resource. The list is in [SOURCES.md](SOURCES.md).

### Abstract

6. **Open the integration.** Connectors, Available, search Oracle, the card marked **Global**. Connector name `OCI - Pull`.
7. **Connect.**

   | Field | Enter |
   |---|---|
   | Tenancy OCID | `tenancy` from the preview |
   | User OCID | `user` |
   | Key fingerprint | `fingerprint` |
   | API signing private key (PEM) | The `.pem` as downloaded |
   | Home region | The region marked Home in the OCI region menu, for example `us-ashburn-1` |

8. **Collect.**

   | Field | Enter |
   |---|---|
   | Sources | Audit and Service logs. **Untick Cloud Guard**, which is ticked by default, unless it is already enabled. Tick the others when they are set up |
   | Service log groups | Empty: every group the user can see |
   | Stream OCIDs | Empty. Streams go in a second configuration ([DESIGN.md](DESIGN.md)) |
   | Backfill (hours) | 24 |

   Then **Validation**. The message starts `Connected to OCI.` A failure names the source, the region and usually the policy
   statement it needs. A new key can be refused for some minutes: wait and validate again. Then **Finish**.
9. **Route it**, as in step 4 of the quick start.

## Verify

Allow 15 minutes after the configuration exists. The first run reads the last 24 hours, oldest first. Then search in Abstract:

```
events | where vendor == "Oracle"
```

Audit is always there, so events must appear within 15 to 30 minutes. To see which sources have arrived, and when each one last did:

```
events
| where vendor == "Oracle"
| summarize records = count(), newest = max(['@timestamp']) by product
```

Service logs start when the log is enabled, with no history.

In OCI, Logging, Audit, filter on the user `abstract-security`: its regular calls show the collector at work.

## When something stops

| You see | Do |
|---|---|
| Apply stops at the group or user: already exists | Choose other names, or the existing ones, in step 7. Did an earlier run make them? [Take them over](#change-it-add-to-it-or-use-it-again) |
| Apply stops at a policy: already exists | Policy names are fixed and live in the root compartment, so only one stack in a tenancy can make each set. If an earlier run made it, [take it over](#change-it-add-to-it-or-use-it-again). Otherwise choose the other policy layout, or use the existing group and user and untick **Create the read-only policies** |
| Apply stops at the log group: already exists | The compartment has an `abstract-security` log group already. Choose another compartment for the stack, or [take it over](#change-it-add-to-it-or-use-it-again) |
| Apply stops at a log: already exists | It was made after the plan. Plan again: the stack then leaves it out |
| Plan stops: streaming is on, but there is no busy log to stream | Every flow log is already on in another log group, or no network was found. Turn streaming off: Abstract reads those logs where they are. To stream them, use their owner's stream ([landing zones](LANDING-ZONES.md)) |
| Plan stops while listing log groups | Whoever runs it cannot list them in the whole tenancy. Ask a tenancy administrator, or use the tenancy template with `bulk_skip_logged_resources = false` |
| Plan stops at Cloud Guard or Data Safe | The look-up was refused. Data Safe: `on` if you know it is there, otherwise `off`. Cloud Guard: `off`, then tick it in the Abstract configuration. Never `enable` when it is on already |
| The form does not go on after **Next** | A needed field is empty and marked in red. The secret list says **No items**: choose the compartment that holds the secret |
| Plan stops: the region is not subscribed | The form lists every OCI region. Choose one of those the message names |
| Apply stops: another configuration reads this tenancy already | Two would collect everything twice. The message names it: give its name as the configuration name with `update`, or switch it off in Abstract |
| Apply stops: "these would arrive twice" | A configuration that is left as it is collects them already. Choose `update` for a configuration that exists, and apply again |
| A log is marked `(switched off)` in `service_logs_skipped` | Somebody disabled it. Enable it in OCI Logging |
| `No Abstract API key`, or the Vault secret cannot be read | With `none`: choose `typed_here` or `vault_secret` and give a key. With a secret: check its OCID and the `read secret-bundles` right |
| `Abstract did not accept the API key` | It was not copied whole, expired, or belongs to another account. No signing key was made. Make a new key, give it in step 1 (**Edit** the stack), and apply again |
| `No answer from Abstract`, or 403 although the key is right | The run cannot reach Abstract. Run the [setup script](#a-guided-setup) from a computer that can, or choose `manual`, apply again, and fill in the Abstract form from the [handover sheet](#the-handover-sheet). What was made in OCI stays |
| Validation names Cloud Guard | Untick it, or enable Cloud Guard first |
| `the Abstract account is full: … reached limit` | An Abstract account has a limit on active sources. In Abstract, switch off one that is no longer needed, then apply again: what was created stays, and the run makes the rest. Each configuration counts as one, so `single` needs the least room |
| Still `Not ready yet` after 15 minutes | Read the reason in the log. The unused key was removed, so apply again |
| `The OCI user already has three API keys` | Delete one that is not in use |

More: [MONITORING-AND-OPERATIONS.md](MONITORING-AND-OPERATIONS.md).

## Next

| Then | With |
|---|---|
| Another region | The quick start with `connected`, or the tenancy template with `create_iam = false` |
| Another tenancy | The quick start there, with its own configuration name |
| Alarms added later, or in another region | [Monitoring template](../modules/monitoring/) |
| Several streams, or a stream another tenancy writes to | The tenancy template, or the [shared stream hub](../modules/shared-stream-hub/) |
| A landing zone, or an existing logging hub | [LANDING-ZONES.md](LANDING-ZONES.md) |
