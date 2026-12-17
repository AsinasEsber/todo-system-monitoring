variable "environment" {
  description = "dev, staging or prod. Part of every resource name."
  type        = string

  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "environment must be dev, staging or prod."
  }
}

variable "location" {
  description = "Azure region."
  type        = string
  default     = "germanywestcentral"
}

variable "address_space" {
  description = "Address space of the environment's virtual network, e.g. 10.10.0.0/16. Must not overlap other environments."
  type        = string
}

variable "admin_cidrs" {
  description = "Networks allowed to reach the Kubernetes API and the Key Vault (replace the documentation range)."
  type        = list(string)
  default     = ["198.51.100.0/24"]
}

variable "admin_group_object_ids" {
  description = "Entra ID groups that get cluster admin rights."
  type        = list(string)
  default     = []
}

variable "aks_node_vm_size" {
  description = "VM size of the system node pool."
  type        = string
  default     = "Standard_D2s_v5"
}

variable "aks_node_count" {
  description = "Autoscaling range of the node pool."
  type        = object({ min = number, max = number })
  default     = { min = 1, max = 3 }
}

variable "db_sku_name" {
  description = "PostgreSQL Flexible Server SKU."
  type        = string
  default     = "B_Standard_B1ms"
}

variable "db_storage_mb" {
  description = "Database storage in MB."
  type        = number
  default     = 32768
}

variable "db_high_availability" {
  description = "Zone-redundant standby for the database (prod)."
  type        = bool
  default     = false
}

variable "db_backup_retention_days" {
  description = "Point-in-time restore window."
  type        = number
  default     = 7
}
