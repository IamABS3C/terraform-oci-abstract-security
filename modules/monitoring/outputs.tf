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

output "next_steps" {
  description = "What is left to do by hand."
  value       = length(local.emails) > 0 ? "Click the confirmation link mailed to each address. Until then it receives nothing." : "No address was given: add a subscription to the topic, or nobody is told when an alarm fires."
}
