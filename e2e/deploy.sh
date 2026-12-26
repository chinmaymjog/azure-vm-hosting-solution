#!/usr/bin/env bash
# Deploys the hub and the spoke, then waits for every VM's provisioning script.
# shellcheck source=e2e/env.sh
. "$(dirname "$0")/env.sh"

mkdir -p "$STATE_DIR"
cp "$ROOT/e2e/shared-hub_override.tf" "$HUB_DIR/e2e_override.tf"
cp "$ROOT/e2e/platform_override.tf" "$SPOKE_DIR/e2e_override.tf"

log "Deploying the shared hub"
terraform -chdir="$HUB_DIR" init -input=false -backend-config="path=$STATE_DIR/hub.tfstate"
terraform -chdir="$HUB_DIR" apply -input=false -auto-approve

log "Deploying the platform spoke"
terraform -chdir="$SPOKE_DIR" init -input=false -backend-config="path=$STATE_DIR/spoke.tfstate"
terraform -chdir="$SPOKE_DIR" apply -input=false -auto-approve "${SPOKE_ARGS[@]}"

log "Fetching the SSH key from Key Vault"
(umask 077 && rm -f "$ROOT/ssh-key" &&
  az keyvault secret download --name ssh-private-key \
    --vault-name "$(tf_out "$HUB_DIR" hub_vault_name)" --file "$ROOT/ssh-key")

jumpbox="$(jumpbox_ip)"
proxy="ssh ${SSH_OPTS[*]} -W %h:%p azureuser@$jumpbox"

# wait_provisioned <name> <log line that ends the script> <ssh args...>
wait_provisioned() {
  local name="$1" marker="$2"
  shift 2
  log "Waiting for cloud-init on $name"
  retry 30 10 ssh "${SSH_OPTS[@]}" "$@" true || die "no SSH to $name"
  # The exit status also reports warnings, so the provisioner log decides.
  ssh "${SSH_OPTS[@]}" "$@" "cloud-init status --wait" || true
  # shellcheck disable=SC2029  # the marker is meant to expand here
  if ! ssh "${SSH_OPTS[@]}" "$@" "sudo grep -q '$marker' /var/log/provisioner.log"; then
    ssh "${SSH_OPTS[@]}" "$@" "sudo tail -n 60 /var/log/cloud-init-output.log" || true
    die "provisioning did not finish on $name"
  fi
}

wait_provisioned jumpbox "Jumpbox Hardening and Backup Mount Complete" "azureuser@$jumpbox"
for ip in $(terraform -chdir="$SPOKE_DIR" output -json vm_private_ips | jq -r '.[]'); do
  wait_provisioned "web VM $ip" "Web Server Provisioning Complete" -o ProxyCommand="$proxy" "azureuser@$ip"
done
