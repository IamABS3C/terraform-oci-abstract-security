# Tutorial: connect OCI to Abstract

The same path with pictures is on the [website](https://iamabs3c.github.io/terraform-oci-abstract-security/#setup). Follow one of them once from top to bottom, in one sitting. After the answers, allow up to 15 minutes while OCI accepts a new key.

You end with a read-only user in OCI, your service logs switched on, and the integration **Oracle Cloud Infrastructure Security Logs** collecting in
Abstract. The setup creates that integration's configuration for you, switched on: you do not fill in the Abstract form. Nothing is created in OCI before
step 5, except the stack itself when you use the form.

**The order matters.** First Abstract (step 1), then sign in to Oracle Cloud (step 2), and only then the **Deploy to Oracle Cloud** button (step 5).

Did you open this page in the OCI Code Editor? The files are already here. Start at step 1. If you choose the setup script in step 4, open a terminal with Terminal, New Terminal.

## Step 1. Get two values from Abstract

| Value | Where | Looks like |
|---|---|---|
| **Vendor Account ID** | Settings, Instances. Not the Organization ID | A short code of letters and digits |
| **API key** | Settings, Organization, API Keys, **New API Key**. Let it expire in a day | A long text, shown only once. Keep the page open until step 5 |

Make the key as a user who can create configurations. While you are there, open Connectors, Available, and search Oracle: the card **Oracle Cloud
Infrastructure Security Logs** marked **Global** must be there. If it is not, ask your Abstract team first.

**No API key?** You can still do everything here. Choose `manual` where you are asked who does the Abstract side. You then get a sheet with every
value for the Abstract form, field by field.

## Step 2. Sign in to Oracle Cloud

1. Open the [OCI Console](https://cloud.oracle.com) and sign in as an administrator: somebody who may create groups, users and policies in the root compartment.
2. Open the profile menu at the top right and check the **tenancy** name. The setup connects the tenancy you are signed in to.
3. Have a shared mailbox ready for the new OCI user. It must not belong to another OCI user.

Stay signed in. The button in step 5 opens in this tenancy.

## Step 3. Decide four things

The suggested answer suits most tenancies. The first two are hard to change later, so settle them now. The others you change by running the same thing
again. Covering fewer compartments later stops the plan until you delete the logs it made there.

| Decide | Suggested | Choose something else when |
|---|---|---|
| **Region** | Where most of your workloads run | Never change it later. Another region with resources to log gets a run of its own. Audit comes from every region anyway |
| **Compartment for the log groups** | Your security or logging compartment | You have none: use the root. It does not limit what is collected |
| **Which compartments to log** | The whole tenancy. **The form starts at one compartment and those below it:** choose `tenancy` there, or logs of networks and buckets elsewhere stay off, while Audit still looks fine | A sandbox should stay out: name it under compartments to leave out. Audit still covers it |
| **Who gets the alarms** | A team mailbox | |

## Step 4. Choose how to run it

Use the **Deploy to Oracle Cloud** button. It opens one form in the OCI Console and OCI keeps the record of what was made.

Two other ways run the same code. Choose one way and stay with it.

| Way | Choose it when | Continue at |
|---|---|---|
| **Deploy button** | You have no preference | [Step 5](#form) |
| **Terraform** | Your infrastructure lives in Git or a pipeline | [Terraform in the quick start](QUICKSTART.md#c-terraform), then step 7 here |
| **Setup script**, `setup.py` | You prefer questions in a terminal. It counts your networks, buckets and vaults before you choose | [Setup script](#guided-setup) |

Cloud Shell is a terminal inside the OCI Console. Use it for Terraform or the script when your computer has no Terraform. The button does not need it.

## Step 5. Answer the questions

<a id="form"></a>

### Deploy button

1. **Choose how to give the API key.** Paste it into the form (`typed_here`): fewest steps. OCI then keeps it in the stack and its jobs, so let it expire in a
   day and delete it in step 9. Or store it first as a [secret in OCI Vault](#store-the-api-key-in-oci-vault) (`vault_secret`): the stack never holds the key.
2. **Open the form.** Use the **Deploy to Oracle Cloud** button on the
   [quick start's page](../README.md). Accept Oracle's terms, then **Next**.
3. **Fill in four of the seven steps.** The others start at the setting we recommend, and every field says what it does.

   | Step in the form | Enter |
   |---|---|
   | Step 1 of 7 | **Abstract account ID (Vendor Account ID)**. Then **How you give the Abstract API key**: `typed_here` and paste the key, or `vault_secret` and pick the secret's compartment and the secret |
   | Step 2 of 7 | The region and the compartment. The list shows every OCI region: pick one your tenancy is subscribed to |
   | Step 3 of 7 | **Where to look for resources**: `tenancy` covers every compartment. It starts at `compartment_tree`, only the compartment of step 2 and those below it |
   | Step 7 of 7 | The shared mailbox |

   For production also tick **Mail me when collection stops** in step 6 and enter the address.
4. **Next.** If a needed field is empty, the page stays and marks it in red. On the review page untick **Run apply** if it is ticked, then **Create**.

Does the secret list say **No items**? Choose the compartment where you stored the secret, in the field above it.

#### Store the API key in OCI Vault

Only for `vault_secret`. OCI Console, Identity & Security, Secret Management, **Create secret**. Pick a vault and its encryption key, choose **Manual secret
generation**, leave the content as plain text, and paste the key. No vault yet?
[Create a vault](https://docs.oracle.com/en-us/iaas/Content/KeyManagement/Tasks/managingvaults_topic-To_create_a_new_vault.htm), then
[a key](https://docs.oracle.com/en-us/iaas/Content/KeyManagement/Tasks/managingkeys_topic-To_create_a_new_key.htm) in it. Whoever runs the stack needs the right to
read the secret (`read secret-bundles`); tenancy administrators have it.

<a id="guided-setup"></a>

### Setup script

Only if you chose the script in step 4.

Cloud Shell must reach the internet: in its **Network** menu, choose **Public Network**. If it is not offered, an administrator adds the policy
`Allow group <group> to use cloud-shell-public-network in tenancy`, and you restart Cloud Shell ([Oracle's page](https://docs.oracle.com/en-us/iaas/Content/API/Concepts/cloudshellintro_topic-Cloud_Shell_Networking.htm)).

Then, in Cloud Shell or the Code Editor's terminal:

```bash
git clone --branch v1.3.5 https://github.com/IamABS3C/terraform-oci-abstract-security.git   # skip this in the Code Editor
cd terraform-oci-abstract-security
python3 setup.py
```

Press Enter to take the answer in brackets. It asks in this order: Abstract, service logs, more sources, access, alarms. Your answers are saved,
without the key, after the last question. If you stop with Ctrl+C before that, you answer them again.

Do not just press Enter at two questions: **Compartment for the log groups** (Enter takes the root compartment) and **Mail someone when collection
stops** (Enter means no).

## Step 6. Read the plan, then apply

| | Deploy button | Setup script |
|---|---|---|
| See the plan | **Actions**, **Plan**, then open the job's log | After the last question it asks where Terraform should run. Take **Here, now**: the plan is then shown |
| Go ahead | **Actions**, **Apply**, and set **Apply job plan resolution** to that plan | Type `yes` |

Read these in the plan:

| Line | Means |
|---|---|
| `Plan: … to add, 0 to change, 0 to destroy` | A first run. This is what you want to see |
| `recommendations` | Advice for this tenancy: for example that Cloud Guard is off, or which logs may be large |
| `compartments_covered`, `compartments_left_out` | Where it looked, by full path. Check that every compartment you expect is there |
| `service_logs_skipped` | Resources somebody logs already. They stay as they are, and Abstract reads those logs too |
| `already exists`, or something is destroyed | Stop, and read [When something stops](QUICKSTART.md#when-something-stops) |

The last part of the apply creates the configuration in Abstract, and its log shows `Created in Abstract: OCI - Pull`. Before that it prints `Not ready yet, trying again` for some minutes. That is normal: OCI takes time to accept a new key everywhere.

If only this last part fails, the OCI side stays. Read the reason in the log, fix it and apply again. If the run cannot reach Abstract, choose `manual`, apply
again, and create the configuration from the handover sheet.

## Step 7. Send the events somewhere

If you chose `manual`, first create the configuration. Open the handover sheet (Deploy button: the stack's **Application
Information** tab, **Copy** beside Handover sheet; setup script: `abstract-handover.txt`) and follow its last part, To do, in order. It starts with adding an API key to the OCI user, unless you gave a
public key. Part 1 has each field of the form with its value.

In Abstract, open **Pipelines**, find `OCI - Pull` in the Source column, and drag its arrow to each destination. Without this step nothing arrives.

## Step 8. Check that it works

Wait 15 to 30 minutes, then search in Abstract:

```
events | where vendor == "Oracle"
```

Events in the result mean that collection works.

Nothing there? [When something stops](QUICKSTART.md#when-something-stops) goes through the causes.

## Step 9. Tidy up and keep the sheet

1. Delete the Abstract API key in Abstract, and schedule the Vault secret for deletion if you made one. Collection uses neither. Deleting the key also makes a copy
   that OCI kept worthless.
2. Click the confirmation link in the alarm mail. Until then no alarm is delivered.
3. Keep the **handover sheet**. Deploy button: the stack's **Application Information** tab, **Copy** beside Handover
   sheet. Setup script: `abstract-handover.txt`. It lists what was made, every permission, every source with its state, what we recommend next, and what is left to do.

## Later

Run the same setup, or edit the same stack, to add a compartment, a source or an alarm. Do not start a second one:
[Change it, add to it, or use it again](QUICKSTART.md#change-it-add-to-it-or-use-it-again). Every field is explained in [CONFIGURATION.md](CONFIGURATION.md).
