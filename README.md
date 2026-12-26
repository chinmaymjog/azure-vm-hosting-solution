# ☁️ Azure Shared Hosting Platform
## Hardened Multi-Tenant Infrastructure on Azure

A modular, enterprise-grade Infrastructure-as-Code (IaC) repository for deploying a secure, high-performance shared hosting platform on Azure using a Hub-Spoke architecture, centralized Jumpbox management, and zero-trust credentials.

> [!TIP]
> This deploys billed Azure resources. [Tear them down](HOW_TO_GUIDE.md#-teardown) when you are done.

## 🏗️ Architecture: The "Hub-Spoke & Private DNS" Design

Public traffic, management and data are separated. The web VMs sit in a private spoke network peered with a management hub.

```mermaid
graph TD
    User([User]) -->|HTTP/HTTPS| AFD[Azure Front Door & WAF]
    AFD -->|HTTP| ALB[Azure Public Load Balancer]

    subgraph "Platform Spoke VNet"
        ALB --> VM1[Ubuntu Compute VM 01]
        ALB --> VM2[Ubuntu Compute VM 02]
        VM1 --> AFS[Azure Files Premium NFS]
        VM2 --> AFS
        VM1 --> DB[(Azure MySQL Flex Server)]
        VM2 --> DB
    end

    subgraph "Shared Management Hub VNet"
        Jumpbox[Jenkins Jumpbox VM] -->|Ansible SSH| VM1
        Jumpbox -->|Ansible SSH| VM2
        Jumpbox -->|Backup Mount| NFS[Azure Files NFS Backups]
        VM1 -->|Backup Push| NFS
        VM2 -->|Backup Push| NFS
        Jumpbox -->|Managed Identity| KV[Azure Key Vault]
    end

    DB -.->|Private Link / DNS| VM1
    DB -.->|Private Link / DNS| VM2
```

## 🚀 Overview

Terraform builds the network and VMs, Ansible configures Apache and PHP-FPM, and
Jenkins jobs on the jumpbox create and manage sites.

## System Docs (Engineering Workflow)

- Project specification: [docs/project-spec.md](docs/project-spec.md)
- Architecture decisions: [docs/architecture.md](docs/architecture.md)
- Execution tracker: [docs/tasks.md](docs/tasks.md)
- End-to-end deployment test: [docs/e2e.md](docs/e2e.md)

---

## 📋 Prerequisites

* macOS or Linux with Azure CLI (`az`), Terraform >= 1.5, Make, `jq`, `rsync`,
  `ssh` and `curl`.
* An Azure subscription with quota for three VMs, where your account is
  **Owner**, or **Contributor** plus **Role Based Access Control Administrator**
  (the hub creates a role assignment).

---

## 🏗️ Stack Catalog

The hosting environment is organized into modular infrastructure blocks:

| Category | Tools | Description |
| :--- | :--- | :--- |
| **Global Ingress** | Azure Front Door & WAF | TLS on the Front Door endpoint; the WAF policy ships in `Detection` mode with no rules |
| **Load Balancing** | Azure Load Balancer | Distributes inbound traffic to compute fleet spokes |
| **Compute Engine** | Ubuntu 22.04 VMs | Apache 2.4 + PHP-FPM, any version the `ondrej/php` PPA provides |
| **Website Storage** | Azure Files Premium NFS | Shared NFS v4.1 storage for live web applications |
| **Backup Storage** | Premium Azure Files NFS | Segmented backups path mounted globally in the Hub |
| **Database** | Azure MySQL Flexible Server | Persistent, private database engine isolated via Private DNS |
| **Secrets** | Azure Key Vault | MySQL admin password and SSH private key |
| **CI/CD & Portal** | Jenkins (Dockerized) | Web-based management portal running on the Jumpbox VM |

`main` deploys a single environment on Azure Files Premium NFS to keep
first-deploy cost and quota barriers low. Want Azure NetApp Files'
sub-millisecond latency, or a preprod+prod split? Check out the
[`advanced` branch](https://github.com/chinmaymjog/azure-vm-hosting-solution/tree/advanced)
- the same platform with both, plus the Terraform workspaces to manage
them.

---

## 🛠️ Quick Start

Every command runs from the repository root. The
[deployment guide](HOW_TO_GUIDE.md) explains each step.

```bash
az login
az account set --subscription "<SUBSCRIPTION_ID>"
```

```bash
# Writes .env; the name is reduced to 12 letters and digits
export PROJECT_NAME="shrdhosting" && make setup
make bootstrap
make hub-init && make hub-deploy
```

```bash
# Fetch the SSH key that the hub created
az keyvault secret download --name ssh-private-key --file ssh-key \
  --vault-name "$(terraform -chdir=infra/terraform/shared-hub output -raw hub_vault_name)"
chmod 600 ssh-key
```

```bash
make infra-init && make infra-deploy
```

Wait about five minutes for the VMs to finish
[provisioning](HOW_TO_GUIDE.md#3-wait-for-provisioning), then start Jenkins:

```bash
export JENKINS_ADMIN_PASSWORD="$(openssl rand -hex 16)" && echo "$JENKINS_ADMIN_PASSWORD" && make jenkins-sync && make jenkins-up
```

Open the SSH tunnel that `make jenkins-up` prints, log in at
`http://localhost:8080` as `admin`, and run these jobs in order:

1. **Administrative_Tools** > **configure_web_server** (tick `Confirmation`)
2. **Administrative_Tools** > **php_install** (for example `php8.3`)
3. **Hosting_Management_Portal** > **site_add**

Check the new site through the load balancer, from the machine that ran
Terraform:

```bash
curl -i -H "Host: mytestsite.com" \
  "http://$(terraform -chdir=infra/terraform/platform output -raw lb_public_ip)/"
```

See [Site management](SITE_MANAGEMENT.md) for the other jobs and for custom
domains.

---

## 🧪 End-to-End Test

The owner-run [Azure end-to-end](.github/workflows/azure-e2e.yml) workflow
deploys the platform into a disposable Azure environment, adds a PHP site
through Jenkins, checks it is served, and destroys everything. See
[docs/e2e.md](docs/e2e.md).

---

## 🧰 Helpful Commands

```bash
make help           # List the targets
make jenkins-sync   # Regenerate the inventory and copy playbooks to the jumpbox
make jenkins-up     # Build and start Jenkins on the jumpbox
make infra-destroy  # Destroy the platform spoke
make hub-destroy    # Destroy the hub (after the spoke)
```

---
*Maintained by [Chinmay Jog](https://github.com/chinmaymjog) | 📖 [Read my articles on Medium](https://medium.com/@chinmaymjog)*
