# Changelog

## 1.3.5

Changing a setup later is now safe, and a mistake in a field no longer shows a key.

**Changing a setup**

- **Streaming can be turned off**, and `log_group_layout` can go back from `by_service` to `single`. The logs move first, and only then is the empty log group deleted.
- **Another compartment stops the plan.** It used to delete every service log with its records. The plan also stops when a log group was moved or renamed in the Console, or when OCI's listing comes back short while a tag changes. The message names each log and the reason.
- **Abstract hears of every change that matters.** With `keep`, a change of the account, name, layout, user, log groups or streams now runs the Abstract step, which says to choose `update`. It used to report success and change nothing in Abstract.
- **Going back from `update` to `keep` runs nothing**, so it needs no API key.
- **`run_again`** runs the Abstract step once more without any other change.

**Keys**

- A key with a space in it, a key in the field for the secret, or a private key in the field for the public key stops the plan without being printed.

**What is collected**

- **Flow logs of every subnet.** A VCN whose covered subnets all had a flow log of their own got none for a subnet in a compartment you do not cover. It now gets a VCN flow log.
- **Connecting only a stream** collects only the stream. It used to add Audit, Cloud Guard and service logs.
- **Shared stream hub.** Groups of another identity domain are written correctly in the policy.
- **Shared stream spoke.** The form no longer leads to storing logs twice, and the run stops if the shared stream's log group would be pulled as well.

**New**

- **Defined tags** on everything that can carry them: `defined_tags`, in the form "Defined tags". Tags that OCI adds by itself are left alone.
- **Warnings in the plan**: a stream in the root compartment, log groups that Abstract will not read beside a stream, a new user that nobody tells Abstract about, and a log that exists in another group already.
- The handover sheet says plainly when nothing was sent to Abstract.
- **Absence alarms stay up for three days** instead of one, and the stream alarms watch only this setup's stream.
- Hub and spoke check tenancies and regions in the plan, before anything is made.

## 1.3.4

One fix for streaming, and clearer texts. A stack without streaming needs only the new zip: nothing changes in it.

- **Streaming beside older log groups.** When the tenancy already had a log group of its own named `abstract-security-stream`, the run made the stream and then stopped before
  the Abstract part, with `Every streamed event would arrive twice`. That group is now left out of the list Abstract reads directly, and the plan names the logs in it that nobody would read.
  If a run stopped there, make a new plan with this version and apply it: what is in OCI already stays.
- **`other_log_groups_csv`** is refused before the plan when it names the stream's group, and a group is listed once.
- **Routing.** The pages now say to check the route first: Abstract may have joined a new configuration to your default destinations already.
- **Changing the layout of the configurations.** The form now gives the right order for each layout. Switching the old configuration off first is right for `by_source` and wrong for `service_logs_apart`.
- The guide has a switch between guided setup, form and Terraform wherever the three differ, one row of chapters on a phone, corrected steps for Fusion's audit pages and OAuth, and the right order for stopping a stream.

## 1.3.3

Texts only. A stack made with 1.1.1 or later needs only the new zip: no field, default or resource changed since 1.3.1.

- **The form and the pages cover collection only.** Notes on what to look for in a log are gone. Each log is described by what it records and how large it is.
- **Fusion Applications.** The guide covers every Fusion product, the platform audit, environments, subscriptions, what OCI records about them, and Oracle's other applications.
- **Second region.** The pages now name the coverage setting it needs: without it the second stack looks only in its own compartment.
- **Shared stream hub.** The stream is read by a configuration of its own, with a second API key for the hub's user.
- The guide has corrected steps for the first plan, for a failed run and for a lost state, and new limits for the connector, Data Safe and flow logs.

## 1.3.2

Texts only. A stack made with 1.1.1 or later needs only the new zip: no field, default or resource changed since 1.3.1.

- **The quick start form asks for an answer in step 3.** It recommended `compartment_tree` for a first run, which leaves the service logs of every other compartment off.
  It now recommends `tenancy` and says what the starting value leaves out. The starting value itself is still `compartment_tree`.
- **Second region.** The form says when to leave **Create the policies for streaming and the host scan** on: without them Abstract cannot read the stream.
- **Key rotation by hand.** The form says to empty **PUBLIC signing key** after the old key is deleted, or the next apply adds it again.
- The guide and pages say the same, and add: which configurations may still use an old key, routing a stream that is added later, stopping a stream, and changes in OCI that need no API key.

## 1.3.1

Fixes only. A stack made with 1.1.1 or later needs only the new zip: nothing changes in it, unless its group has a space or another special character in
its name. The plan then shows its policies updated, with the name in quotes.

- **A full Abstract account stops the run at once.** An account has a limit on active sources. The run used to wait up to 15 minutes and say `Not ready yet`; now it
  names the limit and says what to do. Configurations already created stay, and the next run makes the rest.
- **No double collection beside a stream.** A new configuration that would pull the log group a stream already brings is now refused.
- **Other kinds of service log (JSON).** An entry for a log the stack also finds by itself replaces that one: OCI allows only one, so the apply used to stop. Entries with and
  without `parameters` can be mixed.
- **Group names with a space** are quoted in the policies.
- **Cloud Guard.** The form now warns: once the stack has enabled it, going back to `auto` or `off` deletes its root target.
- The form and the pages say where to untick **Run apply**, and that the new source must be connected in Pipelines. Steps that were missing from the by-hand routes are there.

## 1.3.0

You can type the Abstract API key into the form. A stack made with 1.1.1 or later needs only the new zip: nothing changes until you choose something new.

- **How you give the Abstract API key** is a new choice in the quick start and connect forms. `vault_secret` is the default and works as before. `typed_here` shows a
  field for the key, so no Vault is needed. `none` is for a later change that touches only OCI.
- **What a typed key means.** It is never in the state, the outputs or the log. It is in the plan file, and Resource Manager keeps it in the stack and in each of its
  jobs, where whoever may read them can read it. Use a key that expires in a day and delete it in Abstract after the run.
- **The steps are in order**, in the form, beside the buttons and in the tutorial: first Abstract, then sign in to Oracle Cloud, then the button.
- `setup.py` never carries over a key typed into an earlier stack, and takes it out of the stack's variables when it changes that stack. Finished jobs keep theirs.
- When Abstract does not accept the key, the message says what to check and how to try again. Nothing has been changed in Abstract by then, and no signing key made.

## 1.2.0

A clearer form, and advice for your own tenancy. A stack made with 1.1.1 or later needs only the new zip: a plan shows new outputs and nothing else.

- **The form is numbered Step 1 of 7 to Step 7 of 7.** The Abstract account ID and the Abstract API key come first and say where to find or make them. You pick the
  key's Vault secret, the group and the identity domain from lists. **Next** does not go on while a needed field is empty.
- **Every field says what we recommend**, and what changing it later does.
- **Recommendations.** The plan and the handover sheet list advice from what the run found: Cloud Guard or Data Safe off, compartments not covered yet, logs that may be
  large, alarms missing.
- **Compartments to leave out**, with everything below them. The plan shows the compartments covered and left out by full path, and names one it cannot find.
- **A condition for the stream**, so that only matching records are sent.
- **No double collection.** Before it creates or changes anything in Abstract, the apply looks at every active configuration in the Abstract account, whatever its name,
  and stops when one collects the same sources from this tenancy. What the stack made in OCI stays.
- A region your tenancy is not subscribed to stops the plan with a list of those it is.
- `setup.py` clears an earlier stream condition, log group list or identity domain when you type `none`; Enter keeps it. It asks for compartments to leave out by number, accepts an existing user by name, and shows the recommendations with the plan.
- New [tutorial](docs/TUTORIAL.md). It opens beside the files in the OCI Code Editor.

## 1.1.3

Fixes from a full review. A stack made with 1.1.1 or 1.1.2 needs only the new zip.

- **Streaming added later no longer collects twice.** When the configuration in Abstract is left as it is and would pull the streamed logs as
  well, the run stops before it changes anything in Abstract, and says to choose `update`.
- **The public key you gave with `manual` stays** when the stack goes on as `connected` or `automatic`. Before, the next apply deleted it in OCI
  while Abstract still used it.
- Changing from one configuration to several, or back, stops while the old ones still collect the same sources.
- The signing key is made in memory and never written to a file. After an apply that was interrupted, an unused public key can stay on the user:
  the log names its fingerprint, for you to delete.
- A plan without an email for the new user warns: most tenancies refuse such a user.
- `connected` with streaming: the handover sheet gives the stream's OCID and what to add in Abstract.
- New `create_compartment_policies`, for a second region that streams or scans in the first region's compartments.
- `setup.py`: Ctrl+C lets Terraform finish and save its state. A run that stopped between the group and the user can go on. It never makes a second
  stack because Cloud Shell opened in another region. No to Vulnerability Scanning also takes the host scan out.
- Corrected: what happens when you log less than before, where to find the account ID and API key, the module version in the examples, and the
  policies made for Oracle's own services.

## 1.1.2

Wording only. A stack made with 1.1.1 needs no change.

- The instructions follow the OCI Console as it is: OCI ticks **Run apply** on the review page, so untick it; Plan and Apply are under
  **Actions**; an apply uses the plan you read only when you set **Apply job plan resolution** to it.
- Where to create the secret, and how to copy the whole handover sheet from Application Information.
- When `setup.py` stops at existing objects, it says which answers help. Policy names are fixed.

## 1.1.1

**Upload this version before you apply an earlier one again.** When a logged resource was in another compartment than the stack's log group,
the next apply deleted its log and made a new one, which can lose the records it held in OCI. The plan showed it as "must be replaced". This
version leaves such a log alone; a stack made with 1.0.0 or 1.1.0 needs only the new zip. Affects the quick start, tenancy and spoke templates.

- What to do when a policy or log group exists already is described correctly: policy names cannot be chosen.

## 1.1.0

**Run `setup.py` again only with this version.** In 1.0.0 a second run took the group and user it had made for somebody else's, suggested
using them as existing ones, and so planned to delete them. The plan showed it; nothing was deleted without your `yes`.

- `setup.py` remembers your answers, recognises what it made, changes an earlier Resource Manager stack instead of making a second one, and
  asks for a separate word before anything is deleted.
- Existing groups, users, policies, log groups, logs, topics and alarms can be taken over with Terraform imports.
- An Abstract API key is optional: `abstract_setup = "manual"` does the OCI side and lists every value for the Abstract form.
- `when_configuration_exists = "update"` changes a configuration that is already in Abstract.
- New outputs: a handover sheet, the state of every source, and every policy statement.
- Mail on network changes and Cloud Guard problems.
- Every field in the forms says what it does, when to choose it, and what changing it later does.

## 1.0.0

First public release.

- Quick start: both sides in one run, with resource discovery, several configurations, log groups and policies, streaming and alarms.
- `setup.py`: guided setup for OCI Cloud Shell, with Terraform there or in Resource Manager.
- Modules: tenancy, connect, monitoring, shared stream hub and shared stream spoke.
- A Resource Manager zip and a Deploy to Oracle Cloud button for each template.
