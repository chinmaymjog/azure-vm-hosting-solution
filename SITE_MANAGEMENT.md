# 📖 Site Management Guide
## Provisioning Tenants, Web Configurations, and Verification

This guide details the operational runbook of the shared web hosting architecture. It provides clear, actionable instructions for provisioning web servers, onboarding new sites (via Jenkins or CLI), and verified secure access testing.

---

## 🏗️ 1. Web Server Setup

Deploy the platform and start Jenkins first
([deployment guide](HOW_TO_GUIDE.md)). Then, under **Administrative_Tools**:

1. **configure_web_server** (tick `Confirmation`) runs
   [server_web_configuration.yml](infra/ansible/playbooks/server_web_configuration.yml):
   Apache with `rewrite`, `ssl`, `security2` and FastCGI proxy modules, the
   `web_users` group, a default page and log rotation.
2. **php_install** installs one PHP-FPM version. Run it once per version.

---

## 🚀 2. Onboarding New Sites

`site_add` creates a site user, directories under `/websites`, an Apache virtual
host and a record in `/backups/sites`. PHP sites also get a PHP-FPM pool, a MySQL
database and user, and a `.env` file with the credentials.

### Method A: Using the Hosting Management Portal (Jenkins) — *Recommended*
1. Open your browser and navigate to the portal:
   * Start an SSH tunnel to the Jumpbox:
     ```bash
     ssh -L 8080:localhost:8080 -i ./ssh-key azureuser@<JUMPBOX_IP>
     ```
   * Open **[http://localhost:8080](http://localhost:8080)**
2. Log in using your admin credentials.
3. Under **Hosting_Management_Portal**, open **site_add** and choose
   **Build with Parameters**:
   * **`site_url`**: the domain, such as `mysharedsite.com`.
   * **`site_type`**: `php` or `html`.
   * **`php_version`**: one of the installed versions (`NA` for HTML).
4. Click **Build**. The welcome page is `web/index.html`.

### Method B: Ansible from the jumpbox

The jumpbox does not keep the SSH key, so forward your agent to it:

```bash
ssh-add ssh-key && ssh -A azureuser@<JUMPBOX_IP>
```

```bash
cd ~/infra/ansible && ansible-playbook -i hosts playbooks/php_site_add.yml \
  --extra-vars "site_url=mysharedsite.com php_version=php8.3"
```

---

## 🧰 Other jobs

All jobs run when you start them; none is scheduled.

| Job | Folder | What it does |
| --- | --- | --- |
| `ping_test` | Administrative_Tools | Checks Ansible can reach the web VMs |
| `site_remove` | Administrative_Tools | Deletes the site's configuration, user, database and record. Files under `/websites` stay |
| `backup_databases` | Administrative_Tools | Dumps every database to `/backups/shrdhosting/preproduction/database_backup` |
| `backup_apache_config` | Administrative_Tools | Archives Apache and PHP-FPM settings from each web VM |
| `backup_site_config` | Administrative_Tools | Archives `.env`, `.htaccess` and `wp-config.php` files |
| `site_list` | Hosting_Management_Portal | Shows the site records |
| `site_disable`, `site_enable` | Hosting_Management_Portal | Takes a site offline and back |
| `db_dump` | Hosting_Management_Portal | Dumps one PHP site's database |
| `http_auth_add` | Hosting_Management_Portal | Creates HTTP basic auth credentials, stored in the site record. Then run `http_auth_enable` |
| `http_auth_enable`, `http_auth_disable` | Hosting_Management_Portal | Turns basic auth on or off |
| `generate_csr` | Hosting_Management_Portal | Creates a private key and CSR in `/backups/csr-certs/<domain>` |
| `generate_pfx` | Hosting_Management_Portal | Bundles the issued certificate and CA chain with the key into a `.pfx` |

The `.pfx` is not uploaded anywhere. Import it into Key Vault or Front Door
yourself.

---

## 🔒 3. Verification

A Front Door custom domain needs DNS validation, so test new sites against the
load balancer first. It accepts direct requests only from the public IP that ran
Terraform:

```bash
terraform -chdir=infra/terraform/platform output -raw lb_public_ip
```

### ⚡ 1. Rapid Command Line Verification (cURL)
To bypass Front Door and test the raw Apache Virtual Host matching immediately, send a request directly to the **Public Load Balancer IP** while overriding the HTTP `Host` header:

```bash
curl -i -H "Host: <your-new-site-url>" http://<LOAD_BALANCER_PUBLIC_IP>
```
*Example:*
```bash
curl -i -H "Host: mysharedsite.com" http://<LOAD_BALANCER_PUBLIC_IP>
```
A working site returns `200 OK` with the welcome page, or your own code.

---

### 🖥️ 2. Full Browser Validation (Local Hostfile Override)
To access and test your shared website interactively in a web browser without buying a domain or configuring DNS records:

1. **Open your hosts file with administrative privileges (macOS or Linux):**
   ```bash
   sudo nano /etc/hosts
   ```
2. **Add a local DNS map pointing your site's domain directly to the Load Balancer IP:**
   ```text
   <LOAD_BALANCER_PUBLIC_IP>   <your-new-site-url>
   ```
   *(For example: `<LOAD_BALANCER_PUBLIC_IP> mysharedsite.com`)*
3. **Save and Exit** (`Ctrl + O`, `Enter`, then `Ctrl + X`).
4. **Open your web browser and navigate directly to:**
   👉 **`http://<your-new-site-url>`**

---

### 🌐 3. Production Deployment (Adding Custom Domains to Front Door)
For multiple hosted sites, treat Front Door custom domains as an operational workflow per site instead of repeatedly editing one static Terraform example.

Recommended approach:

1. Add the site in this platform first (`site_add`) and validate it using the load balancer host-header method.
2. For each production domain, onboard it in Azure Front Door using the official Microsoft workflow:
    - Add custom domain: [How to add a custom domain in Azure Front Door Standard/Premium](https://learn.microsoft.com/azure/frontdoor/standard-premium/how-to-add-custom-domain)
    - Configure HTTPS/TLS: [Configure HTTPS for custom domains](https://learn.microsoft.com/azure/frontdoor/standard-premium/how-to-configure-https-custom-domain)
3. Associate the domain with the correct route/origin group for that site.
4. Complete DNS validation (`_dnsauth` TXT and CNAME records) at your registrar.
5. Confirm the domain serves traffic through Front Door before announcing go-live.

Tip for scale: maintain a domain-to-site mapping inventory (domain, environment, Front Door route, origin group, certificate status) so onboarding dozens of sites stays deterministic.
