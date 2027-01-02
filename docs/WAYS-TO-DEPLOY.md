# Ways to deploy

The same templates, run wherever your team works. If you have no preference, use the [Deploy to Oracle Cloud button](#deploy-to-oracle-cloud-button).
The other rows are for teams with a pipeline, a module of their own, or a list of approved templates.

| Way | You do | State kept by | Updates |
|---|---|---|---|
| [Deploy to Oracle Cloud button](#deploy-to-oracle-cloud-button) | Fill in one form, Plan, Apply | Oracle | Upload the new zip to the same stack |
| [Terraform or OpenTofu module](#terraform-or-opentofu-module) | Add a `module` block | Your backend | Change the version |
| [Cloud Shell and Code Editor](#cloud-shell-and-code-editor) | Run Terraform, or the setup script, in a terminal inside the Console | You, or Resource Manager | `git pull`, plan, apply |
| [OCI CLI](#oci-cli) | Run it from a script or pipeline | Oracle | `stack update` |
| [Resource Manager from your Git repository](#resource-manager-from-your-git-repository) | Fork, connect, plan | Oracle | Merge into your fork |
| [Private template](#private-template) | Save the zip once; colleagues pick it from a list | Oracle | Upload a new template |

Every way needs the integration **Oracle Cloud Infrastructure Security Logs** in your Abstract account. The connect template, and the
quick start with `automatic`, also need an Abstract API key: make one that expires in a day and delete it afterwards.

## Deploy to Oracle Cloud button

The button for the setup is in [Create the stack](QUICKSTART.md#2-create-the-stack); every other template has one on its own page. First get your Vendor Account ID and an API key in Abstract, and sign in to Oracle Cloud in
the right tenancy. A button then opens Resource Manager's Create stack page with that template loaded. OCI ticks **Run apply** on the review page: untick it and create the stack. Then **Actions**,
**Plan**, read it, and **Actions**, **Apply** with that plan under **Apply job plan resolution**.

The quick start and connect forms take the Abstract API key in two ways. **`vault_secret`**, the default, reads it from OCI Vault, and the stack keeps only the
secret's OCID. **`typed_here`** lets you paste it and needs no Vault. Resource Manager then keeps it in the stack and in each of its jobs, so use a key that
expires in a day and delete it in Abstract after the run. Never put a key in `zipUrlVariables`: an address is stored in browser history and logs.

**Fill in values for a colleague.** Add `&zipUrlVariables=` and the values as JSON to the button's address, for example who does the Abstract
side, the configuration's name and what to log:

```
https://cloud.oracle.com/resourcemanager/stacks/create?zipUrl=https://github.com/IamABS3C/terraform-oci-abstract-security/releases/latest/download/oci-quickstart-security-logs-tenancy.zip&zipUrlVariables={"abstract_setup":"manual","configuration_name":"OCI - Production","log_coverage":"tenancy"}
```

The Console fills in only fields that start with a value. The account ID and the mailbox start empty and stay empty: your colleague types them. The names
are in [CONFIGURATION.md](CONFIGURATION.md). Never put a key in an address.

Without the button: download the zip from the
[latest release](https://github.com/IamABS3C/terraform-oci-abstract-security/releases/latest), then Resource Manager, Stacks, Create stack,
My configuration, .Zip file. `SHA256SUMS` in the release lets you check it.

## Cloud Shell and Code Editor

Cloud Shell is a terminal inside the OCI Console with Terraform installed. Use it when your computer has no Terraform. The button does not need it.

[![Open in Code Editor](https://raw.githubusercontent.com/oracle-devrel/oci-code-editor-samples/main/images/open-in-code-editor.png)](https://cloud.oracle.com/?region=home&cs_repo_url=https://github.com/IamABS3C/terraform-oci-abstract-security.git&cs_branch=main&cs_readme_path=docs/TUTORIAL.md&cs_open_ce=true)

The link opens the OCI Console with this repository cloned and the [tutorial](TUTORIAL.md) beside it. Or open Cloud Shell yourself: the Developer tools icon at the top right,
**Cloud Shell**. The first time, it asks whether to run a tutorial: type `N`.

Cloud Shell must reach the internet: in its **Network** menu, choose **Public Network**. If it is not offered, an administrator adds the policy
`Allow group <group> to use cloud-shell-public-network in tenancy`, and you restart Cloud Shell ([Oracle's page](https://docs.oracle.com/en-us/iaas/Content/API/Concepts/cloudshellintro_topic-Cloud_Shell_Networking.htm)).

```bash
git clone --branch v1.3.5 https://github.com/IamABS3C/terraform-oci-abstract-security.git
cd terraform-oci-abstract-security
python3 setup.py
```

`setup.py` counts what your tenancy has, explains each choice and suggests an answer. Run here, it only reads until you type `yes`; if you choose
Resource Manager, `y` or Enter makes the stack and its plan, and you apply in the Console. Run it again to
[change or add something](QUICKSTART.md#change-it-add-to-it-or-use-it-again).

| Option | Does |
|---|---|
| `--plan-only` | Asks, plans, stops. If you choose to change an earlier Resource Manager stack, it updates that stack and plans it there |
| `--answers-only` | Asks, writes `terraform.tfvars`, stops |
| `--stack` | Creates a Resource Manager stack from the answers, or changes the one it finds, and plans it there. You press Apply in the Console |
| `--handover` | Prints the [handover sheet](QUICKSTART.md#the-handover-sheet) of the last run |
| `--region <region>` | Looks for resources in that region |
| `--profile <name>`, `--auth security_token` | On a workstation: the OCI CLI profile and sign-in to use |

## OCI CLI

`python3 setup.py --stack` makes or changes the stack and plans it for you. By hand, save the form's values as `variables.json`, all as text:

```json
{
  "tenancy_ocid": "<tenancy_ocid>",
  "region": "us-ashburn-1",
  "compartment_ocid": "<compartment_ocid>",
  "user_email": "security-logs@example.com",
  "abstract_account_id": "<Abstract account ID>",
  "abstract_api_key_secret_ocid": "<secret_ocid>",
  "log_coverage": "tenancy"
}
```

```bash
curl -LO https://github.com/IamABS3C/terraform-oci-abstract-security/releases/latest/download/oci-quickstart-security-logs-tenancy.zip
stack=$(oci resource-manager stack create --compartment-id <compartment_ocid> --terraform-version 1.5.x \
  --display-name "Abstract Security quick start" --config-source oci-quickstart-security-logs-tenancy.zip \
  --variables file://variables.json --query data.id --raw-output)
plan=$(oci resource-manager job create-plan-job --stack-id "$stack" --wait-for-state SUCCEEDED --wait-for-state FAILED --query data.id --raw-output)
oci resource-manager job get-job-logs-content --job-id "$plan"        # read it before the next line
oci resource-manager job create-apply-job --stack-id "$stack" --execution-plan-strategy FROM_PLAN_JOB_ID --execution-plan-job-id "$plan"
```

To update a stack: `oci resource-manager stack update --stack-id "$stack" --config-source <new zip>`, then plan and apply again. Its
variables stay.

## Terraform or OpenTofu module

```hcl
module "abstract" {
  source = "git::https://github.com/IamABS3C/terraform-oci-abstract-security.git?ref=v1.3.5"

  abstract_account_id = "<Abstract account ID>"
  tenancy_ocid        = var.tenancy_ocid
  region              = "us-ashburn-1"
  compartment_ocid    = var.security_compartment_ocid
  user_email          = "security-logs@example.com"
  log_coverage        = "tenancy"
}
```

Terraform must run where `python3`, `openssl` and a signed-in OCI CLI are available. Set `ABSTRACT_API_KEY` in the environment of the run. To see the handover sheet, add `output "handover" { value = module.abstract.handover }` and run
`terraform output -raw handover`. One template alone: add its folder, for example
`…terraform-oci-abstract-security.git//modules/tenancy?ref=v1.3.5`.

| Module | Folder | For |
|---|---|---|
| Quick start | the root | Both sides at once |
| Tenancy | `modules/tenancy` | The OCI side only, once per region |
| Connect | `modules/connect` | The Abstract side only |
| Monitoring | `modules/monitoring` | Alarms, once per region |
| Shared stream, hub and spoke | `modules/shared-stream-hub`, `modules/shared-stream-spoke` | Busy logs from several tenancies in one stream |

The modules set up their own OCI provider, because group and policy changes must go to the home region. So `count`, `for_each` and
`depends_on` cannot be used on the module block: write one block per tenancy or region. Connect is the exception: it has no provider block and accepts all three. Always pin a version.

## Resource Manager from your Git repository

Fork the repository, or copy the folder into your own. In Resource Manager, add a configuration source provider for GitHub, GitLab or
Bitbucket (it needs an access token), then Create stack, **Source code control system**. The quick start is at the root, so no working directory
is needed.

## Private template

An administrator can save the zip under Resource Manager, **Private templates**, so colleagues choose it by name and never handle a file.
Useful with many stacks.

It is also the one place where Resource Manager shows a publisher's logo: upload
[assets/abstract-logo-130.png](https://github.com/IamABS3C/terraform-oci-abstract-security/blob/main/assets/abstract-logo-130.png) with it. First scale it to 110 by 110 pixels (Oracle's size, 50 KB at most) and save it as `abstract-logo-110.png`. On the Create stack page
Oracle shows its own icon for every stack. The same from Cloud Shell, in the folder that holds the picture and the zip of the release (written from the CLI's own help, not run):

```bash
oci resource-manager template create --compartment-id <compartment_ocid> \
  --display-name "Abstract Security quick start" --description "Connects this tenancy to Abstract Security" \
  --config-source oci-quickstart-security-logs-tenancy.zip --logo-file "$(base64 -w0 abstract-logo-110.png)"
```

A private template stays on the zip you saved. Save a new one for a new release.

## Next to a landing zone

Run the quick start, or the tenancy template, after the landing zone, and give it the landing zone's security compartment. It finds
the logs the landing zone already made and leaves them. See [LANDING-ZONES.md](LANDING-ZONES.md).

## Not available

| Way | Why |
|---|---|
| Terraform Registry and OpenTofu Registry | Not submitted yet. Use the Git address above |
| OCI Marketplace | Not listed |
| Ansible, Pulumi | Not offered. Both can run Terraform or call the OCI CLI commands above |
