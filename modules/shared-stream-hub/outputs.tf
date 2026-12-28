output "stream_ocid" {
  description = "Give this to every spoke (hub_stream_ocid), and enter it in Abstract as Stream OCIDs."
  value       = oci_streaming_stream.shared.id
}

output "hub_tenancy_ocid" {
  description = "Give this to every spoke (hub_tenancy_ocid)."
  value       = var.tenancy_ocid
}

output "region" {
  description = "Every spoke must run in this region."
  value       = var.region
}
