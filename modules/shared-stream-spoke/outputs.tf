output "connector_id" {
  description = "Connector Hub connector OCID."
  value       = oci_sch_service_connector.shared.id
}

output "connector_compartment_ocid" {
  description = "Give this to the hub (source_tenancies.<name>.connector_compartment_ocid) to limit the Admit policy to it."
  value       = local.compartment_id
}

output "service_logs_enabled" {
  description = "Logs this run enabled."
  value       = sort(keys(local.service_logs))
}
