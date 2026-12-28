output "alarms" {
  description = "Alarms created, by name."
  value       = sort([for a in oci_monitoring_alarm.collection : a.display_name])
}

output "topic_ocid" {
  description = "Notifications topic for the alarms. Add a Slack, PagerDuty or HTTPS subscription to it if email is not enough."
  value       = try(oci_ons_notification_topic.collection[0].id, null)
}

output "identity_topic_ocid" {
  description = "Notifications topic for identity changes, in the home region."
  value       = try(oci_ons_notification_topic.identity[0].id, null)
}

output "cloud_guard_topic_ocid" {
  description = "Notifications topic for Cloud Guard problems, in the home region."
  value       = try(oci_ons_notification_topic.cloud_guard[0].id, null)
}

output "rules" {
  description = "Event rules created, by name."
  value = compact([try(oci_events_rule.identity[0].display_name, ""), try(oci_events_rule.network[0].display_name, ""),
  try(oci_events_rule.cloud_guard[0].display_name, "")])
}

output "next_steps" {
  description = "What is left to do by hand."
  value       = length(local.emails) > 0 ? "Click the confirmation link mailed to each address. Until then it receives nothing." : "No address was given: add a subscription to the topic, or nobody is told when an alarm fires."
}
