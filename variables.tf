# ---------------------------------------------------------------------------
# Target server (comes from the GitHub secret WINDOWS_SERVER)
# ---------------------------------------------------------------------------
variable "windows_server" {
  description = "Hostname or FQDN of the Windows Server where OneAgent will be installed (e.g. win-prod-01.corp.local)."
  type        = string
}

# ---------------------------------------------------------------------------
# WinRM credentials used to connect to the target server
# ---------------------------------------------------------------------------
variable "admin_user" {
  description = "Windows account with local administrator rights on the target server (required to install OneAgent)."
  type        = string
}

variable "admin_password" {
  description = "Password for admin_user."
  type        = string
  sensitive   = true
}

# ---------------------------------------------------------------------------
# Dynatrace connection details
# ---------------------------------------------------------------------------
variable "dt_env_url" {
  description = "Dynatrace environment URL. SaaS: https://<env-id>.live.dynatrace.com  |  Managed: https://<host>/e/<env-id>"
  type        = string
}

variable "installer_token" {
  description = "Dynatrace API token with the 'InstallerDownload' (PaaS) scope. Used only to download the installer."
  type        = string
  sensitive   = true
}

variable "host_group" {
  description = "Dynatrace host group to assign this server to (used for grouping/organizing hosts)."
  type        = string
  default     = "windows-servers"
}

variable "monitoring_mode" {
  description = "OneAgent monitoring mode: fullstack, infra-only, or discovery."
  type        = string
  default     = "fullstack"

  validation {
    condition     = contains(["fullstack", "infra-only", "discovery"], var.monitoring_mode)
    error_message = "monitoring_mode must be one of: fullstack, infra-only, discovery."
  }
}

variable "installer_arch" {
  description = "Installer architecture to download (x86 covers standard 64-bit Windows Server)."
  type        = string
  default     = "x86"
}

# ---------------------------------------------------------------------------
# WinRM transport settings (sensible defaults; override only if your
# server's WinRM listener is configured differently)
# ---------------------------------------------------------------------------
variable "winrm_port" {
  description = "WinRM port. 5986 = HTTPS (recommended), 5985 = HTTP."
  type        = number
  default     = 5986
}

variable "winrm_use_https" {
  description = "Use HTTPS for WinRM (recommended). Set to false only for HTTP/5985 in trusted lab networks."
  type        = bool
  default     = true
}

variable "winrm_insecure" {
  description = "Skip TLS certificate validation. Set true if the server uses a self-signed WinRM cert."
  type        = bool
  default     = true
}

variable "winrm_use_ntlm" {
  description = "Use NTLM authentication (recommended for domain/local accounts)."
  type        = bool
  default     = true
}
