# Security

Report a vulnerability to **security@abstract.security**. Please do not open a public issue for one.

## What to know before you deploy

- **Read-only.** Abstract's OCI user holds `read` and `inspect` statements. Only when you choose streaming does it also get
  `use stream-pull`, which lets it read a stream and store its position.
- **The OCI private key is never in Terraform.** The quick start and connect templates make it in memory during the run and
  send it only to Abstract, over HTTPS, while Abstract validates and saves the configuration. They never write it to a file. It is not a variable, output, state value or log line. The other templates never
  handle a private key.
- **The Abstract API key** comes from an OCI Vault secret, an environment variable, or the form. It is never in the state, the outputs or the log. With a Vault
  secret, the stack keeps only the secret's OCID. A key typed into the form is in the plan file, and Resource Manager keeps it in the stack and in each of its
  jobs, readable by whoever may read those. Let the key expire in a day, and delete it in Abstract when the configuration is running.
- **State holds OCIDs.** Keep it in Resource Manager or a private remote backend. `*.tfvars` and state files are git-ignored.
- **Pin what you reviewed.** Use a release tag, and check the zip against `SHA256SUMS`.

Every permission, with what stops working without it: [docs/SECURITY-AND-ACCESS.md](docs/SECURITY-AND-ACCESS.md).
