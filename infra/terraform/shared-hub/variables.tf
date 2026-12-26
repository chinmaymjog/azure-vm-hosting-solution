variable "project_name" {
  description = "The unique project prefix used for naming and state storage"
  type        = string
  default     = "shrdhosting"

  validation {
    # Key Vault names are limited to 24 characters: kv-<project_name>-<8 hex>.
    condition     = length(var.project_name) <= 12
    error_message = "project_name must be 12 characters or fewer."
  }
}

variable "create_resource_group" {
  description = "Create the Hub resource group. Set to false to deploy into an existing rg-<project_name>-hub."
  type        = bool
  default     = true
}

variable "location" {
  description = "Azure region for the Hub"
  type        = string
  default     = "East US 2"
}

variable "tags" {
  description = "Tags for the Hub"
  type        = map(string)
  default = {
    Project   = "Shared Hosting Platform"
    Layer     = "Management Hub"
    ManagedBy = "Terraform"
  }
}

variable "hub_address_space" {
  description = "Address space for the Hub VNet"
  type        = list(string)
  default     = ["10.10.0.0/16"]
}

variable "admin_username" {
  description = "Admin username"
  type        = string
  default     = "azureuser"
}

variable "jumpbox_size" {
  description = "Size of the Jumpbox"
  type        = string
  default     = "Standard_B2s"
}

variable "my_ip" {
  description = "Source address (IP or CIDR) allowed to reach the Jumpbox over SSH. Defaults to the public IP of the machine running Terraform."
  type        = string
  default     = null

  validation {
    condition     = var.my_ip == null || !contains(["*", "0.0.0.0/0", "Internet", "Any"], var.my_ip)
    error_message = "my_ip must be a specific IP or CIDR, not a wildcard such as \"*\" or \"0.0.0.0/0\"."
  }
}
