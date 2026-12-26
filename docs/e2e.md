# End-to-end deployment test

The [Azure end-to-end](../.github/workflows/azure-e2e.yml) workflow deploys the
platform into a disposable Azure environment, tests it and destroys it. It
creates billed resources for as long as it runs.

## Before the first run

Set up [azure-e2e-foundation](https://github.com/chinmaymjog/azure-e2e-foundation).
It creates the `rg-e2e-vm-hub` and `rg-e2e-vm-platform` resource groups, a
service principal with roles on those two groups only, and this repo's
`azure-e2e` environment with its four secrets. The client secret expires after
90 days. Do not run its `github-setup.sh` while an end-to-end run is going: it
replaces the client secret, and the run then fails to deploy or destroy.

## Run it

Only the repository owner can run it, from `main`, and the environment waits for
their approval.

```bash
gh workflow run azure-e2e.yml --ref main
```

Approve the run under **Actions** > **Azure end-to-end** > **Review deployments**.

## What it does

1. Empties the two resource groups of anything an earlier run left behind.
2. Applies `shared-hub` and `platform` with `project_name=e2e-vm` and
   `environment=platform`, using [main.tfvars](../infra/terraform/platform/environments/main.tfvars)
   for everything else (two web VMs).
3. Waits for the provisioning script on the jumpbox and both web VMs to finish.
4. Runs `make jenkins-sync` and `make jenkins-up`, then the Jenkins jobs
   `configure_web_server`, `php_install` (PHP 8.3) and `site_add`.
5. Requests a PHP page that logs in to MySQL with the new site's credentials: on
   each web VM and through the load balancer. Requests the default page through
   Front Door.
6. Runs `terraform destroy` on both layers, then removes anything left in the two
   groups. The groups stay. This step runs even when an earlier one fails.

## How it differs from a normal deploy

| Difference | Reason |
| --- | --- |
| Existing resource groups (`create_resource_group = false`) | The identity cannot create or delete groups |
| Terraform state on the runner, no `make bootstrap` | The state group is outside the identity's roles |
| `make hub-deploy` and `make infra-deploy` are not used | `make` strips the hyphen from the project name |
| `make jenkins-sync` and `make jenkins-up` are used as documented | They need only the Terraform outputs and SSH |
| NFS shares created through Azure Resource Manager | The storage firewall may not match the runner's IP address |
| No recovery or purge of soft-deleted Key Vaults | Needs subscription-level access |
| MySQL server name includes the run ID | The name must be unique across Azure |

The provider and share settings are in `e2e/*_override.tf`, which
`e2e/deploy.sh` copies into the Terraform folders.

Not covered: `make setup` and `make bootstrap`, HTTPS custom domains, HTML sites,
the other Jenkins jobs (backups, certificates, authentication, site removal), and
`make infra-destroy`/`make hub-destroy`.

## If a run fails

The job log shows the failing step. If the run was cancelled or the destroy step
failed, resources may still be billing. Run `scripts/sweep.sh` in
azure-e2e-foundation to list them, and `scripts/sweep.sh --delete` to remove
them. Sweep covers the groups of every repo, so check that no other end-to-end
run is active.
