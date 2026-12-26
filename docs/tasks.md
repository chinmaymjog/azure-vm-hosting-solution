# Tasks

Keep this short and current. Delete finished work you don't need a
record of - this is a working list, not an audit log.

## Now

- Nothing in progress.

## Next

- [ ] Switch the Front Door WAF policy from `Detection` to
      `Prevention` mode once traffic patterns are known.
- [ ] Add a secret-rotation runbook for the MySQL admin password.
- [ ] Copy existing sites to VMs added after the site was created.

## Done

- [x] Removed the Azure end-to-end deployment workflow; deployments are now
      checked by hand (2026-12-26)
- [x] Fixed Jenkins jobs that did not load or could not reach the site
      registry, and closed gaps in the deployment docs (2026-12-26)
- [x] Added TLS for the MySQL tasks in `php_site_add.yml` and `site_remove.yml`
      (2026-12-26)
- [x] Swapped Azure NetApp Files for Azure Files Premium NFS and
      dropped the preprod/prod split on `main` for a cheaper, faster
      first deploy - full setup stays on `advanced` (2026-09-15)
- [x] Fixed the Load Balancer backend pool association hardcoding
      `count = 2` instead of `var.vm_count`, silently dropping VMs
      from traffic when `vm_count != 2` (2026-09-15)
- [x] Removed the `require_secure_transport = OFF` MySQL Flexible
      Server override that contradicted the platform's zero-trust
      goal (2026-09-15)
- [x] Pinned the `azurerm` provider to `~> 4.0` - the previously
      unbounded `>= 4.0` constraint pulled provider v5.x on a fresh
      `terraform init`, which has breaking schema changes and broke
      `terraform validate` entirely (2026-09-15)
