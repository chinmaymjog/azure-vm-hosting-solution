# shellcheck shell=bash
# Shared settings for the end-to-end scripts. Sourced, never run directly.
# shellcheck disable=SC2034  # used by the scripts that source this file
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HUB_DIR="$ROOT/infra/terraform/shared-hub"
SPOKE_DIR="$ROOT/infra/terraform/platform"
STATE_DIR="${RUNNER_TEMP:?}/e2e-state"

# rg-<project>-hub and rg-<project>-<environment> are the two groups that
# azure-e2e-foundation creates for this repo.
export TF_VAR_project_name=e2e-vm
export TF_VAR_create_resource_group=false
RESOURCE_GROUPS=(rg-e2e-vm-hub rg-e2e-vm-platform)

# Passed after main.tfvars, so these win over it.
SPOKE_ARGS=(
  -var-file=environments/main.tfvars
  -var=project_name=e2e-vm
  -var=environment=platform
  -var="mysql_server_name=mysql-e2e-vm-${GITHUB_RUN_ID:?}-${GITHUB_RUN_ATTEMPT:?}"
)

SSH_OPTS=(-i "$ROOT/ssh-key" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null
  -o LogLevel=ERROR -o ConnectTimeout=10 -o ServerAliveInterval=30)

log() { printf '==> %s\n' "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

# retry <attempts> <seconds between> <command...>
retry() {
  local attempts="$1" delay="$2" i
  shift 2
  for ((i = 1; i <= attempts; i++)); do
    "$@" && return 0
    [ "$i" -eq "$attempts" ] || sleep "$delay"
  done
  return 1
}

tf_out() { terraform -chdir="$1" output -raw "$2"; }
jumpbox_ip() { tf_out "$HUB_DIR" ssh_command_jumpbox | awk -F@ '{print $NF}'; }
