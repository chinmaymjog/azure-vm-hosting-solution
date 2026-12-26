#!/usr/bin/env bash
# Destroys both layers, then empties the two e2e resource groups of anything
# Terraform missed. The groups themselves stay. Safe to run at any stage.
# shellcheck source=e2e/env.sh
. "$(dirname "$0")/env.sh"

failed=0

# destroy <dir> <state file> <args...>
destroy() {
  local dir="$1" state="$2"
  shift 2
  [ -s "$state" ] || return 0
  [ -n "$(terraform -chdir="$dir" state list)" ] || return 0
  terraform -chdir="$dir" destroy -input=false -auto-approve "$@" ||
    terraform -chdir="$dir" destroy -input=false -auto-approve -refresh=false "$@"
}

log "Destroying the platform spoke"
destroy "$SPOKE_DIR" "$STATE_DIR/spoke.tfstate" "${SPOKE_ARGS[@]}" || failed=1
log "Destroying the shared hub"
destroy "$HUB_DIR" "$STATE_DIR/hub.tfstate" || failed=1

"$ROOT/e2e/empty-groups.sh" "${RESOURCE_GROUPS[@]}" || failed=1
[ "$failed" = 0 ] || die "destroy was not clean; check the log above"
