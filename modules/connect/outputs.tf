output "configurations" {
  description = "Names of the configurations in Abstract. Their status and the key fingerprint are in the apply log and in Abstract."
  value       = compact(concat(local.configuration_names, [var.stream_ocids != "" ? "${var.configuration_name} - streams" : ""]))
  depends_on  = [terraform_data.run_keep, terraform_data.run_update]
}

output "sources" {
  description = "Sources this stack asks for. A configuration that was already there keeps its own unless when_configuration_exists = update."
  value       = local.sources
}
