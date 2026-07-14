# Install Dynatrace OneAgent on Windows Server — Terraform + GitHub Actions

This project installs **Dynatrace OneAgent** onto an **existing Windows Server**,
automatically, using **Terraform** and a **GitHub Actions** pipeline.

You give it the name of a Windows Server (as a secret). When you run the pipeline,
it connects to that server, downloads the OneAgent installer from your Dynatrace
tenant, and installs it silently.

> New to this repo? Read the whole README once, top to bottom. It assumes no prior
> knowledge of Terraform, WinRM, or Dynatrace.

---

## 1. What this actually does (the big picture)

Terraform is normally used to *create* servers. Here the server **already exists**,
so Terraform is used only as a remote installer: it logs into the server over
**WinRM** (Windows' remote-command channel, like SSH for Windows) and runs a
PowerShell script that installs OneAgent.

Terraform's **state** (its record of what it has done) is stored **remotely in a
Terraform Cloud / Enterprise (TFE) workspace** — not in a local file. That means
state is shared, locked, and versioned across pipeline runs and team members.

```
   GitHub Actions (self-hosted runner, inside your network)
                        │
                        │  auth to TFE ──►  Terraform Cloud / Enterprise
                        │                   (remote state, locked & versioned)
                        │  runs: terraform apply
                        ▼
                   Terraform
                        │
                        │  connects over WinRM (port 5986)
                        ▼
        ┌───────────────────────────────────────┐
        │        Your Windows Server             │
        │                                        │
        │  install-oneagent.ps1 runs and:        │
        │   1. checks if OneAgent already exists │
        │   2. downloads the installer           │
        │   3. installs it silently (--quiet)    │
        │   4. verifies the service is running   │
        └───────────────────────────────────────┘
                        │
                        ▼
             Host appears in Dynatrace UI
```

> **Important — workspace execution mode:** the TFE workspace **must be set to
> "Local" execution** (or use a [TFC Agent](https://developer.hashicorp.com/terraform/cloud-docs/agents)
> inside your network). Terraform needs to run *on your self-hosted runner* so it
> can reach the on-prem server over WinRM. TFE's default *Remote* execution runs in
> HashiCorp's cloud, which **cannot** reach a server behind your firewall. State is
> still stored remotely either way — only the *execution* stays local.

The install steps mirror the official Dynatrace documentation:
[Install OneAgent on Windows](https://docs.dynatrace.com/docs/ingest-from/dynatrace-oneagent/installation-and-operation/windows/installation/install-oneagent-on-windows).

---

## 2. Files in this repo

| File | What it is |
|------|------------|
| `versions.tf` | Terraform + provider version requirements. |
| `variables.tf` | All inputs (server name, credentials, Dynatrace details). |
| `main.tf` | The core logic: connect over WinRM, copy the script, run it. |
| `outputs.tf` | Prints a summary after install. |
| `scripts/install-oneagent.ps1` | The PowerShell that runs **on the server** and installs OneAgent. |
| `scripts/generate_backend.ps1` | Generates `backend.tf` from the `TFE_*` values so state points at the right TFE workspace. |
| `backend.tf` | **Auto-generated** at pipeline time (git-ignored). Configures the remote TFE backend. Do not edit or commit. |
| `.github/workflows/deploy-oneagent.yml` | The GitHub Actions pipeline. |
| `terraform.tfvars.example` | Template for local testing values. |

---

## 3. Before you start (prerequisites)

You need **all five** of these, or it will not work:

1. **A self-hosted GitHub Actions runner inside your network.**
   GitHub's cloud runners **cannot reach** an on-prem server behind your firewall.
   You must install a runner on a machine that *can* reach the target server.
   ([GitHub docs: adding a self-hosted runner](https://docs.github.com/en/actions/hosting-your-own-runners/managing-self-hosted-runners/adding-self-hosted-runners))

2. **WinRM enabled on the target Windows Server**, reachable from the runner.
   Quick setup on the target (run in an elevated PowerShell — HTTPS recommended for production):
   ```powershell
   # Basic HTTP listener (lab/testing only):
   winrm quickconfig -quiet
   Enable-PSRemoting -Force

   # Allow the runner to connect (adjust for HTTPS/5986 in production):
   New-NetFirewallRule -Name "WinRM-HTTP" -DisplayName "WinRM HTTP" `
     -Protocol TCP -LocalPort 5985 -Action Allow -Direction Inbound
   ```
   For production, configure an **HTTPS listener on 5986** with a certificate.

3. **A Windows admin account** on the target server (OneAgent install needs admin rights).

4. **A Dynatrace API token** with the **`InstallerDownload`** scope, plus your
   **environment URL**.
   - Environment URL looks like `https://<env-id>.live.dynatrace.com` (SaaS)
     or `https://<host>/e/<env-id>` (Managed).
   - Create the token in Dynatrace: **Access Tokens → Generate new token →** enable
     **InstallerDownload**.

5. **A Terraform Cloud / Enterprise account, organization, and workspace.**
   The workspace stores the remote state and **must be set to "Local" execution
   mode** (Workspace → **Settings → General → Execution Mode**) so Terraform runs on
   your runner and can reach the server over WinRM. Create an API token
   (**User Settings → Tokens**, or a Team token) for the pipeline to authenticate with.
   ([TFC/E docs: workspaces](https://developer.hashicorp.com/terraform/cloud-docs/workspaces))

---

## 4. Configure secrets in GitHub

Go to your repo → **Settings → Secrets and variables → Actions**.

### Required secrets (all 9 must be set)
These are the values the pipeline needs. Set them under the **Secrets** tab.

**Target server + Dynatrace** (become Terraform variables via `TF_VAR_*`):

| Secret name | Example | What it is |
|-------------|---------|------------|
| `WINDOWS_SERVER` | `win-prod-01.corp.local` | The server to install on. |
| `WIN_ADMIN_USER` | `Administrator` | Admin account on that server. |
| `WIN_ADMIN_PASSWORD` | `••••••••` | Password for that account. |
| `DT_ENV_URL` | `https://abc12345.live.dynatrace.com` | Your Dynatrace environment URL. |
| `DT_INSTALLER_TOKEN` | `dt0c01.XXXX...` | Token with `InstallerDownload` scope. |

**Terraform Cloud / Enterprise** (used for remote state — see `generate_backend.ps1`):

| Secret name | Example | What it is |
|-------------|---------|------------|
| `TFE_TOKEN` | `xxxxx.atlasv1.xxxx...` | API token the CLI uses to authenticate to TFE/TFC. |
| `TFE_HOSTNAME` | `app.terraform.io` | Your TFE/TFC host (no `https://`). SaaS = `app.terraform.io`. |
| `TFE_ORGANIZATION` | `my-org` | The TFE organization that owns the workspace. |
| `TFE_WORKSPACE` | `oneagent-dev` | The workspace that stores this environment's state. |

That's everything — no repo Variables are required.

### Optional settings (have built-in defaults — you usually leave these alone)
The pipeline does **not** pass these, so they use the defaults defined in
`variables.tf`. Change them only if you need something other than the default.

| Setting | Default | How to change it |
|---------|---------|------------------|
| Host group | `windows-servers` | Edit `host_group` default in `variables.tf`. |
| Monitoring mode | `fullstack` | Edit `monitoring_mode` default in `variables.tf`. |

---

## 5. How to run it

**Option A — Manually (recommended for the first run):**
1. Go to the **Actions** tab in GitHub.
2. Select **"Install Dynatrace OneAgent"**.
3. Click **Run workflow** and confirm.

**Option B — Automatically:**
Any push to `main` that changes a `.tf` file, the script, or the workflow will run it.

---

## 6. What the pipeline logs look like

The pipeline runs these steps in order, each visible in the GitHub Actions log:

1. **Checkout repository** – pulls the code.
2. **Set up Terraform** – installs Terraform on the runner and writes the CLI
   credentials file so it can authenticate to TFE (`TFE_HOSTNAME` + `TFE_TOKEN`).
3. **Generate backend config** – runs `scripts/generate_backend.ps1`, which writes
   `backend.tf` pointing at your `TFE_WORKSPACE`.
4. **Terraform Init** – connects to the **remote state** in the TFE workspace and
   downloads the provider.
5. **Terraform Format (check)** – style check (informational, never fails the run).
6. **Terraform Validate** – checks the config is syntactically valid.
7. **Terraform Plan** – shows what will happen.
8. **Terraform Apply** – connects to the server and installs OneAgent.

During **Apply**, the PowerShell script prints clear, staged output, for example:

```
========== Dynatrace OneAgent installation ==========
[INFO] Target host    : WIN-PROD-01
[INFO] Host group     : windows-servers
[INFO] Monitoring mode: fullstack
========== Stage 1/4  Check if OneAgent is already installed ==========
[INFO] OneAgent not found. Continuing with a fresh install.
========== Stage 2/4  Download the installer ==========
[ OK ] Installer downloaded (78.4 MB) -> C:\Windows\Temp\Dynatrace-OneAgent-Windows.exe
========== Stage 3/4  Install OneAgent (silent) ==========
[ OK ] OneAgent installed successfully.
========== Stage 4/4  Verify installation ==========
[ OK ] Service 'Dynatrace OneAgent' is present (status: Running).
========== Done — OneAgent deployment finished ==========
```

If OneAgent is **already installed**, Stage 1 detects it and exits cleanly —
running the pipeline again is safe and won't break anything (it's *idempotent*).

---

## 7. Testing locally (optional)

You can run it from your own machine instead of the pipeline. Because state lives
in TFE, first generate the backend, then init against it:

```powershell
# 1. TFE connection details (same values as the GitHub secrets)
$env:TFE_HOSTNAME     = "app.terraform.io"
$env:TFE_ORGANIZATION = "my-org"
$env:TFE_WORKSPACE    = "oneagent-dev"

# 2. Log the CLI in to TFE (writes a local credentials file)
terraform login          # or set $env:TF_TOKEN_app_terraform_io = "<TFE_TOKEN>"

# 3. Generate backend.tf, then run Terraform
powershell -ExecutionPolicy Bypass -File scripts/generate_backend.ps1
cp terraform.tfvars.example terraform.tfvars   # then fill in real values
terraform init
terraform plan
terraform apply
```

`terraform.tfvars` and the generated `backend.tf` are git-ignored, so your secrets
and backend config never get committed.

> **Note on state:** state is now stored **remotely in your TFE workspace** —
> shared, locked, and versioned across every run. Remember the workspace must be in
> **Local execution mode** (see the prerequisites) so `apply` runs on your machine
> and can reach the target server over WinRM.

---

## 8. Common problems & fixes

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| `timeout - last error: dial tcp ... connectex` | Runner can't reach the server, or WinRM is off/blocked. | Use a self-hosted runner inside the network; enable WinRM; open the firewall port. |
| `http response error: 401` on connect | Wrong Windows username/password, or NTLM disabled. | Check `WIN_ADMIN_USER` / `WIN_ADMIN_PASSWORD`; keep `winrm_use_ntlm = true`. |
| `Download failed ... 401` in Stage 2 | Bad Dynatrace token or missing scope. | Regenerate the token with the **InstallerDownload** scope; check `DT_ENV_URL`. |
| Installer exit code not `0`/`3010` | Install error on the server. | Read the script output; check `C:\ProgramData\dynatrace\oneagent\log` on the server. |
| Host doesn't appear in Dynatrace | Network/proxy blocks the agent from reaching Dynatrace. | Confirm the server can reach `DT_ENV_URL` outbound (443). |

---

## 9. Frequently asked questions

**Q: Does this create the Windows Server?**
No. The server must already exist. This only installs OneAgent onto it.
**Q:  doesthis will install one agent on onprem windows server ?**
Yes — if the prerequisites are in place. The Terraform + script logic itself is correct and will install OneAgent on an on-prem Windows Server. But it only works when these conditions are met, because the code can't create them for you:

It WILL install, provided:

1. Network path exists — the machine running terraform apply (your self-hosted GitHub runner) can actually reach the Windows Server. On-prem servers sit behind a firewall, so a GitHub cloud runner cannot reach them. You need a self-hosted runner inside the same network (or VPN). This is the #1 reason it would otherwise fail.
2. WinRM is enabled on the target server and its port (5986/5985) is open to the runner. Terraform connects over WinRM — no WinRM, no connection.
3. Valid admin credentials for that server (WIN_ADMIN_USER / WIN_ADMIN_PASSWORD). Install needs local admin rights.
4. The server can reach the internet / your Dynatrace tenant outbound on 443 — to download the installer and, afterward, to send data to Dynatrace.
5. Correct Dynatrace token + URL (InstallerDownload scope).
**Q: Can I install on many servers?**
This version targets one server (the `WINDOWS_SERVER` secret). To handle many,
change `windows_server` to a list and loop with `for_each` in `main.tf`.

**Q: What is a "host group"?**
A label in Dynatrace used to group related hosts together for organization,
alerting, and configuration. It defaults to `windows-servers`; change the
`host_group` default in `variables.tf` if you need a different one.

**Q: Is re-running safe?**
Yes. The script checks whether OneAgent is already installed and skips if so.

**Q: Where does the server name come from?**
The `WINDOWS_SERVER` GitHub secret → the `TF_VAR_windows_server` env var →
Terraform's `var.windows_server` → the WinRM connection `host` in `main.tf`.
