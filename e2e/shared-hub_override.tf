# Copied into infra/terraform/shared-hub/ by e2e/deploy.sh. Never used by a normal deploy.

# Keep state on the runner; the e2e identity has no access to a state account.
terraform {
  backend "local" {}
}

# The e2e identity has no subscription-level access, and a GitHub runner in the
# same region as a storage account is not matched by its IP firewall rules.
provider "azurerm" {
  features {
    key_vault {
      recover_soft_deleted_key_vaults = false
      purge_soft_delete_on_destroy    = false
    }

    storage {
      data_plane_available = false
    }
  }
}

# Create the share through Azure Resource Manager, which the firewall does not block.
resource "azurerm_storage_share" "nfs_backups" {
  storage_account_name = null
  storage_account_id   = azurerm_storage_account.st_backups.id
}
