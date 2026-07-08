output "install_summary" {
  description = "Human-readable summary of what was installed and where."
  value       = "OneAgent install run on '${var.windows_server}' | host group: ${var.host_group} | mode: ${var.monitoring_mode}"
}
