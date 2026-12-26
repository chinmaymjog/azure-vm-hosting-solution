resource "azurerm_resource_group" "rg" {
  count    = var.create_resource_group ? 1 : 0
  name     = "rg-${var.project_name}-${var.environment}"
  location = var.location
  tags     = var.tags
}

# Used when the group already exists (create_resource_group = false), for
# identities whose roles are scoped to the group.
data "azurerm_resource_group" "rg" {
  count = var.create_resource_group ? 0 : 1
  name  = "rg-${var.project_name}-${var.environment}"
}

locals {
  rg = one(concat(azurerm_resource_group.rg[*], data.azurerm_resource_group.rg[*]))
}

# Keeps deployments made before the count was added from being replaced.
moved {
  from = azurerm_resource_group.rg
  to   = azurerm_resource_group.rg[0]
}

resource "azurerm_virtual_network" "vnet" {
  name                = "vnet-${var.project_name}-${var.environment}"
  address_space       = var.vnet_address_space
  location            = local.rg.location
  resource_group_name = local.rg.name
  tags                = var.tags
}

# Subnet for Web/Compute VMs
resource "azurerm_subnet" "snet_compute" {
  name                 = "snet-compute"
  resource_group_name  = local.rg.name
  virtual_network_name = azurerm_virtual_network.vnet.name
  address_prefixes     = [cidrsubnet(var.vnet_address_space[0], var.subnet_newbits, 1)]
  service_endpoints    = ["Microsoft.Storage"]
}

# Subnet for MySQL PaaS
resource "azurerm_subnet" "snet_database" {
  name                 = "snet-database"
  resource_group_name  = local.rg.name
  virtual_network_name = azurerm_virtual_network.vnet.name
  address_prefixes     = [cidrsubnet(var.vnet_address_space[0], var.subnet_newbits, 2)]
  service_endpoints    = ["Microsoft.Storage"]

  delegation {
    name = "fs"
    service_delegation {
      name    = "Microsoft.DBforMySQL/flexibleServers"
      actions = ["Microsoft.Network/virtualNetworks/subnets/join/action"]
    }
  }
}

# Subnets are associated with NSGs in nsg.tf
