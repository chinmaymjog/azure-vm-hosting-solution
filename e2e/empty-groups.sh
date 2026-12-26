#!/usr/bin/env bash
# Deletes every resource in the given resource groups, keeping the groups.
set -euo pipefail

template="$(mktemp)"
trap 'rm -f "$template"' EXIT
# shellcheck disable=SC2016  # the $schema key is literal JSON
printf '%s' '{"$schema":"https://schema.management.azure.com/schemas/2019-04-01/deploymentTemplate.json#","contentVersion":"1.0.0.0","resources":[]}' > "$template"

left=0
for rg in "$@"; do
  case "$rg" in rg-e2e-vm-hub | rg-e2e-vm-platform) ;; *) echo "refusing to empty $rg" >&2; exit 1 ;; esac
  for attempt in 1 2 3; do
    count="$(az resource list --resource-group "$rg" --query "length(@)" -o tsv)"
    [ "$count" = 0 ] && break
    echo "==> $rg still has $count resource(s); emptying it (attempt $attempt)"
    az resource list --resource-group "$rg" --query "[].{name:name,type:type}" -o table
    # An empty template in Complete mode removes everything, in dependency order.
    az deployment group create --resource-group "$rg" --mode Complete \
      --template-file "$template" --name e2e-empty --output none || sleep 60
  done
  count="$(az resource list --resource-group "$rg" --query "length(@)" -o tsv)"
  [ "$count" = 0 ] || { echo "ERROR: $count resource(s) left in $rg" >&2; left=1; }
done
exit "$left"
