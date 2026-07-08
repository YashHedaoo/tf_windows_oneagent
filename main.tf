# ---------------------------------------------------------------------------
# Install Dynatrace OneAgent on an existing Windows Server.
#
# This does NOT create a server. It connects to the server named in
# var.windows_server over WinRM, uploads the install script, and runs it.
# ---------------------------------------------------------------------------
resource "null_resource" "install_oneagent" {

  # The provisioners below run again whenever any of these values change.
  # Bumping the host group, mode, target, or editing the script re-triggers install.
  triggers = {
    server          = var.windows_server
    host_group      = var.host_group
    monitoring_mode = var.monitoring_mode
    script_hash     = filesha256("${path.module}/scripts/install-oneagent.ps1")
  }

  # How Terraform reaches the target Windows Server.
  connection {
    type     = "winrm"
    host     = var.windows_server
    user     = var.admin_user
    password = var.admin_password
    port     = var.winrm_port
    https    = var.winrm_use_https
    insecure = var.winrm_insecure
    use_ntlm = var.winrm_use_ntlm
    timeout  = "5m"
  }

  # Step 1: copy the PowerShell install script onto the server.
  provisioner "file" {
    source      = "${path.module}/scripts/install-oneagent.ps1"
    destination = "C:/Windows/Temp/install-oneagent.ps1"
  }

  # Step 2: run the script. Its output streams into the pipeline logs.
  provisioner "remote-exec" {
    inline = [
      "powershell -ExecutionPolicy Bypass -NoProfile -File C:\\Windows\\Temp\\install-oneagent.ps1 -DtEnvUrl \"${var.dt_env_url}\" -InstallerToken \"${var.installer_token}\" -HostGroup \"${var.host_group}\" -MonitoringMode \"${var.monitoring_mode}\" -InstallerArch \"${var.installer_arch}\""
    ]
  }
}
