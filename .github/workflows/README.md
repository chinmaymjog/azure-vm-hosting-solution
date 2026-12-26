# CI Workflows

Workflow definitions live here: `ci.yml` (lint and format checks), `azure-e2e.yml` (owner-only [deployment test](../../docs/e2e.md)) and `claude-agent.yml` (owner-only Claude agent).

Recommended checks:
- lint and formatting
- unit/integration tests
- Terraform plan/policy checks (if applicable)
