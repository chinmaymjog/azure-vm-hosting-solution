variable "project_name" {
  description = "The unique project prefix used for naming and state storage"
  type        = string
  default     = "shrdhosting"
}


variable "location" {
  description = "Azure region for deployment"
  type        = string
  default     = "East US 2"
}

variable "create_resource_group" {
  description = "Create the spoke resource group. Set to false to deploy into an existing rg-<project_name>-<environment>."
  type        = bool
  default     = true
}

variable "environment" {
  description = "Environment name"
  type        = string
  default     = "main"
}

variable "tags" {
  description = "A mapping of tags to assign to the resources"
  type        = map(string)
  default = {
    Project   = "Shared Hosting Platform"
    ManagedBy = "Terraform"
    Owner     = "Chinmay Jog"
  }
}

# --- Network Variables ---
variable "vnet_address_space" {
  description = "Address space for the VNet"
  type        = list(string)
  default     = ["10.0.0.0/16"]
}

variable "subnet_newbits" {
  description = "Number of additional bits with which to extend the VNet prefix"
  type        = number
  default     = 8
}

# --- Compute Variables ---
variable "vm_count" {
  description = "Number of VMs to deploy in the cluster"
  type        = number
  default     = 2
}

variable "vm_size" {
  description = "Size of the virtual machines (Smallest: Standard_B1s)"
  type        = string
  default     = "Standard_B1s"
}

variable "vm_os_disk_size_gb" {
  description = "Size of the OS disk in GB"
  type        = number
  default     = 30
}

variable "vm_data_disk_size_gb" {
  description = "Size of the Data disk in GB (Min for testing)"
  type        = number
  default     = 10
}

variable "admin_username" {
  description = "Admin username for VMs"
  type        = string
  default     = "azureuser"
}

# --- Database Variables ---
variable "mysql_server_name" {
  description = "MySQL server name, unique across all of Azure. Defaults to mysql-shared-<environment>."
  type        = string
  default     = null
}

variable "mysql_sku" {
  description = "SKU for MySQL Flexible Server (Burstable: B_Standard_B1ms)"
  type        = string
  default     = "B_Standard_B1ms"
}

variable "mysql_storage_gb" {
  description = "Storage size for MySQL in GB (Min 20)"
  type        = number
  default     = 20
}

variable "mysql_backup_retention_days" {
  description = "Number of days to retain backups for MySQL"
  type        = number
  default     = 7
}

# --- Website Storage Variables ---
variable "website_storage_gb" {
  description = "Size of the website NFS share in GB (Premium file shares, min 100)"
  type        = number
  default     = 100
}

# --- Front Door Variables ---
variable "afd_sku" {
  description = "SKU for Azure Front Door"
  type        = string
  default     = "Standard_AzureFrontDoor"
}

# --- Hub & Management Variables ---
variable "hub_address_space" {
  description = "Address space for the Hub VNet"
  type        = list(string)
  default     = ["10.10.0.0/16"]
}

variable "my_ip" {
  description = "Your Home/Office IP for restricted Jumpbox access (e.g. 1.2.3.4). Defaults to the public IP of the machine running Terraform."
  type        = string
  default     = null

  validation {
    condition     = var.my_ip == null || !contains(["*", "0.0.0.0/0", "Internet", "Any"], var.my_ip)
    error_message = "my_ip must be a specific IP or CIDR, not a wildcard such as \"*\" or \"0.0.0.0/0\"."
  }
}

variable "jumpbox_size" {
  description = "Size of the Jumpbox/Ansible VM"
  type        = string
  default     = "Standard_B1s"
}

variable "backup_nfs_host" {
  description = "The FQDN of the shared Hub backup storage account"
  type        = string
  default     = "stsharedbackupshub.file.core.windows.net"
}
