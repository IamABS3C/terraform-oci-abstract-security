# Changelog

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
