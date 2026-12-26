# Architecture

## What This Is

A Hub-Spoke Azure shared hosting platform: a management Hub (Jumpbox +
Key Vault + backups) peered to a Platform Spoke (Front Door, Load
Balancer, web VM fleet, MySQL Flexible Server, website storage). See
the diagram in `README.md`.

## How It Works

1. `make bootstrap` creates the Terraform remote state backend.
2. `make hub-init`/`make hub-deploy` provisions the Hub: Key Vault,
   shared SSH key, backup storage, and the Jumpbox.
3. `make infra-init`/`make infra-deploy` provisions the Spoke: VNet,
   Front Door + WAF, Load Balancer, web VM fleet, MySQL Flexible
   Server, and website storage - peered back to the Hub.
4. `make jenkins-sync`/`make jenkins-up` generates the inventory, syncs
   Ansible playbooks to the Jumpbox and starts the Jenkins management portal
   there. Jenkins mounts the Hub's `/backups` share and listens on localhost
   only.
5. Sites are onboarded through Jenkins jobs (or a direct Ansible CLI
   run), which write Apache/PHP-FPM vhosts and a JSON site record to
   the shared `/backups/sites` registry.

## Testing

The owner-run [end-to-end workflow](e2e.md) deploys, tests and destroys the
platform in a disposable environment.

## Key Decisions

- **Decision:** Website storage uses Azure Files Premium NFS instead
  of Azure NetApp Files.
  **Why:** NetApp Files needs a minimum 4 TiB capacity pool and, on
  many subscriptions, a manual quota approval - a real barrier for a
  first try. Azure Files Premium NFS needs neither, at a fraction of
  the cost. The repo's own ADR history already called this out as a
  valid fallback.
  **Revisit if:** Sites need NetApp's sub-millisecond latency at real
  production scale - the `advanced` branch keeps NetApp Files for
  that case.

- **Decision:** `main` deploys a single environment instead of a
  preprod/prod split.
  **Why:** Two full spoke environments double the VM/database/storage
  cost for someone just trying the repo out.
  **Revisit if:** You need a staging environment before promoting
  changes - the `advanced` branch keeps the preprod/prod Terraform
  workspaces for that.
- **Decision:** Jenkins (Dockerized, on the Jumpbox) is the
  administration portal for site onboarding and backups, with a
  documented Ansible CLI fallback.
  **Why:** Centralizes site provisioning, DB dumps, and cert requests
  behind one authenticated UI instead of ad hoc SSH sessions.
  **Revisit if:** The team outgrows a single Jumpbox-hosted Jenkins
  instance.
- **Decision:** The DB admin password and SSH private key live in
  Azure Key Vault. Playbooks read the password at run time with the
  Jumpbox's User-Assigned Managed Identity. Nothing is stored in Git.
  Both values are also in the Terraform state, and each PHP site keeps its
  own database password in a `.env` file.
  **Why:** A leaked repo should not leak credentials.
  **Revisit if:** Never, without a strong replacement in place first.

## Known Risks / Rough Edges

- This deploys real, billed Azure infrastructure - there is no free
  tier here. Run `make infra-destroy` and `make hub-destroy` when
  you're done experimenting.
- `my_ip` (Jumpbox SSH source) defaults to the public IP of the
  machine running Terraform and rejects wildcards (`*`, `0.0.0.0/0`).
  Set it to a fixed IP/CIDR if you SSH from elsewhere; key-only auth +
  Fail2Ban still apply on top.
- The Azure Front Door WAF policy ships in `Detection` mode with no rules
  (managed rule sets need the Premium SKU), so it protects nothing by default.
- Sites are configured per VM; a VM added later does not get existing sites.
- No secret-rotation automation - Key Vault versioning exists, but
  rotating the MySQL admin password still requires a manual
  `terraform apply` with a new `random_password`.
