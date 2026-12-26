# 🚀 Deployment Guide
## End-to-End Environment Provisioning & Hardening

From an empty subscription to a served site, and back to nothing. Run the commands
from the repository root. Install the tools listed in the
[README](README.md#-prerequisites) first.

---

## 🛠️ Step 0: Preparation

### 0.1 Azure Authentication
Ensure you are logged in and have the correct subscription set:
```bash
az login
az account set --subscription "YOUR_SUBSCRIPTION_ID"
```

The `make` targets use the Azure CLI's current subscription. To run `terraform`
yourself, also export it:

```bash
export ARM_SUBSCRIPTION_ID="$(az account show --query id -o tsv)"
```

### 0.2 Project name and state settings

```bash
export PROJECT_NAME="my hosting" && make setup
```

This writes `.env` with:

* `PROJECT_NAME`: lowercase letters and digits only, at most 12 (`myhosting`).
* `TF_STATE_RG` and `TF_STATE_STORAGE`: where Terraform state is kept.
* `MYSQL_SERVER_NAME`: MySQL server names must be unique across Azure.

`make` reads `.env` on every run. If you set this project up before
`MYSQL_SERVER_NAME` existed, do not add it: changing the name replaces the server
and its data.

### 0.3 Size and network settings

Edit [main.tfvars](infra/terraform/platform/environments/main.tfvars) for the
spoke: `location`, `vm_count`, `vm_size`, disk sizes, `mysql_sku`,
`mysql_storage_gb`, `website_storage_gb` (at least 100) and
`vnet_address_space`.

The hub has its own variables, set through the environment:

| Variable | Default | Use |
| --- | --- | --- |
| `TF_VAR_location` | `East US 2` | Hub region (keep it equal to `location` in `main.tfvars`) |
| `TF_VAR_my_ip` | This machine's public IP | Address or CIDR allowed to SSH to the jumpbox; wildcards are rejected |
| `TF_VAR_jumpbox_size` | `Standard_B2s` | Jumpbox VM size |

The SSH key pair is generated during the hub deployment and stored in Key Vault.

---

## 📦 Step 1: Bootstrap State Storage (Once)
Terraform needs a secure place to store its state before it can begin.

```bash
make bootstrap
```
This will securely execute the Azure CLI commands in the background using your unique project prefix, creating the resource group, storage account, and state blob container.

---

## 🏗️ Step 2: Infrastructure Deployment (Terraform)

### 2.1 Shared management and backup hub

The hub holds the jumpbox, the management network, Key Vault and the backup
share.

```bash
make hub-init
make hub-deploy
```

Download the private key from Key Vault:

```bash
az keyvault secret download --name ssh-private-key --file ssh-key \
  --vault-name "$(terraform -chdir=infra/terraform/shared-hub output -raw hub_vault_name)"
chmod 600 ssh-key
```

### 2.2 Platform spoke

The spoke holds the Front Door, load balancer, web VMs, MySQL and website share.

```bash
make infra-init
make infra-deploy
```

---

## ⏳ 3. Wait for provisioning

Each VM configures itself on first boot, which continues after Terraform
finishes. Get the jumpbox address and check it:

```bash
JUMPBOX=$(terraform -chdir=infra/terraform/shared-hub output -raw ssh_command_jumpbox | awk -F@ '{print $NF}')
ssh -i ssh-key azureuser@"$JUMPBOX" 'cloud-init status --wait; tail -n 3 /var/log/provisioner.log'
```

The log must end with `Jumpbox Hardening and Backup Mount Complete.` Web VMs are
reached through the jumpbox, and end with `Web Server Provisioning Complete.`:

```bash
for ip in $(terraform -chdir=infra/terraform/platform output -json vm_private_ips | jq -r '.[]'); do
  ssh -i ssh-key -o ProxyCommand="ssh -i ssh-key -W %h:%p azureuser@$JUMPBOX" azureuser@"$ip" \
    'cloud-init status --wait; tail -n 3 /var/log/provisioner.log'
done
```

---

## 🚀 4. Jenkins and first site

### 4.1 Sync and start Jenkins

`make jenkins-sync` writes the Ansible inventory (`infra/ansible/hosts`) and
`database_vars.yml` from the Terraform outputs, then copies `infra/` to the
jumpbox. `make jenkins-up` builds and starts Jenkins there with your admin
password and the SSH key.

```bash
export JENKINS_ADMIN_PASSWORD="$(openssl rand -hex 16)" && echo "$JENKINS_ADMIN_PASSWORD" && make jenkins-sync && make jenkins-up
```

Store the password; you log in with it. The first build takes several minutes.

### 4.2 Open the portal

Jenkins listens only on the jumpbox itself, so use an SSH tunnel:

```bash
ssh -L 8080:localhost:8080 -i ./ssh-key azureuser@<JUMPBOX_IP>
```

Open `http://localhost:8080` and log in as `admin`.

### 4.3 Configure the web VMs and add a site

1. **Administrative_Tools** > **configure_web_server**, with `Confirmation`
   ticked: Apache and shared settings.
2. **Administrative_Tools** > **php_install** with a version such as `php8.3`.
3. **Hosting_Management_Portal** > **site_add** with the domain, type and PHP
   version. The build log shows the site user and database password.

### 4.4 Deploy your code

The document root is `/websites/<site_user>/web` on the shared share, so copying
to one web VM is enough. The **site_list** job shows `site_user`.

```bash
tar -C ./my-code -cz . | ssh -i ssh-key \
  -o ProxyCommand="ssh -i ssh-key -W %h:%p azureuser@<JUMPBOX_IP>" azureuser@<VM_IP> \
  'sudo tar -C /websites/<site_user>/web -xz --no-same-owner && sudo chown -R <site_user>:web_users /websites/<site_user>/web'
```

An `index.php` takes precedence over the welcome `index.html`.

### 4.5 Test the site

The load balancer accepts direct requests only from the address that ran
Terraform. See [Site management](SITE_MANAGEMENT.md#-3-verification) for testing
and custom domains.

---

## 📈 Changing the deployment

Edit `main.tfvars`, then run `make infra-deploy` again. Read the plan first: run
`terraform plan` with the same variables to see what gets replaced. Changing
`vm_size` restarts VMs.

After raising `vm_count`, run `make jenkins-sync`, then **configure_web_server**
and **php_install**. Existing sites are **not** copied to new VMs: their Apache
and PHP-FPM settings exist only on the VMs that were present when the site was
added.

`make jenkins-up` does not update jobs that already exist in the Jenkins volume.
To load changed job definitions, remove the volume first (this deletes build
history):

```bash
ssh -i ssh-key azureuser@<JUMPBOX_IP> 'cd ~/infra/jenkins && docker compose down -v'
make jenkins-sync && make jenkins-up
```

---

## 🧹 Teardown

This deletes the sites, databases and backups. Copy what you need first. Run from
the machine that deployed, or re-apply first if its public IP changed.

```bash
make infra-destroy
make hub-destroy
```

The state storage remains. Delete it when both destroys have succeeded:

```bash
. ./.env && az group delete --name "$TF_STATE_RG"
```

---

## ⚙️ Generated configuration

`make jenkins-sync` rewrites both files from the Terraform outputs; do not edit
them by hand.

* `infra/ansible/hosts`: web VM private IPs under `[preproduction]`, the single
  environment on `main`.
* `infra/ansible/playbooks/var_files/database_vars.yml`: MySQL host and Key Vault
  name. The playbooks read the password from Key Vault at run time, using the
  jumpbox's user-assigned managed identity.

---

## 💾 Storage Layout

```mermaid
graph TD
    subgraph Hub ["Shared Management Hub (Backups NFS)"]
        NFS_Backups["/backups<br>(Premium Azure Files NFS)"]
        NFS_Backups --> Sites["/backups/sites<br>(JSON site records)"]
        NFS_Backups --> Certs["/backups/csr-certs<br>(CSRs, keys, certificates)"]
        NFS_Backups --> Backups["/backups/shrdhosting<br>(SQL and config archives)"]
    end

    subgraph Spokes ["Platform Spoke"]
        NFS_Websites["/websites<br>(Azure Files Premium NFS)"]
        NFS_Websites --> AppCode["/websites/{site_user}<br>(web, logs, sessions)"]
        Local_LVM["/data<br>(local LVM XFS disk)"]
    end

    Jumpbox["Jumpbox and Jenkins"] -->|Mounts| NFS_Backups
    WebVMs["Web VMs"] -->|Mounts| NFS_Backups
    WebVMs -->|Mounts| NFS_Websites
```

* `/websites`: shared document roots, per-site logs and PHP sessions, reached
  through a private endpoint in the spoke.
* `/backups`: site records, certificates, and backups under
  `/backups/shrdhosting/preproduction/`.
* `/data`: an empty local volume on each web VM for your own use.

## 🔐 Secrets and access

* The MySQL admin password and SSH private key are generated by Terraform and
  stored in Key Vault. **Both are also in the Terraform state**, so restrict
  access to the state storage account.
* Each PHP site's database password is in `/websites/<site_user>/.env`.
* Key Vault, storage accounts and the jumpbox allow the public IP of the machine
  that last ran Terraform. If your IP changes, run `make hub-deploy` and
  `make infra-deploy` again.

## 🛡️ Verification Checklist

- [ ] The default page loads at `https://` + the `frontdoor_url` output (a new
  endpoint can take up to 30 minutes).
- [ ] A new site answers through the load balancer.
- [ ] `/var/log/provisioner.log` on each VM ends with a "Complete" line.
- [ ] `/backups` is mounted on the jumpbox and web VMs.
