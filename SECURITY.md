# Security

Report a vulnerability to **security@abstract.security**. Please do not open a public issue for one.

## What to know before you deploy

- **Read-only.** Abstract's OCI user holds `read` and `inspect` statements. Only when you choose streaming does it also get
  `use stream-pull`, which lets it read a stream and store its position.
- **The OCI private key is never in Terraform.** The quick start and connect templates make it in a temporary folder during the run,
  send it once to Abstract over HTTPS and delete that copy. It is not a variable, output, state value or log line. The other templates never
  handle a private key.
- **The Abstract API key** comes from an OCI Vault secret or an environment variable. It is not in the state, the stack's variables or the
  log. Let it expire in a day, and delete it when the configuration is running.
- **State holds OCIDs.** Keep it in Resource Manager or a private remote backend. `*.tfvars` and state files are git-ignored.
- **Pin what you reviewed.** Use a release tag, and check the zip against `SHA256SUMS`.

Every permission, with what stops working without it: [docs/SECURITY-AND-ACCESS.md](docs/SECURITY-AND-ACCESS.md).
