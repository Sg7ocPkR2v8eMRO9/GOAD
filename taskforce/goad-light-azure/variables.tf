variable "subscription_id" {
  description = "Azure subscription ID waar GOAD in komt."
  type        = string
  default     = "972f1763-4577-43a3-a143-faaa8a12acb8"

  validation {
    condition     = can(regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", var.subscription_id))
    error_message = "subscription_id moet een geldige UUID zijn."
  }
}

variable "resource_group_name" {
  description = "Naam van de nieuw aan te maken resource group. Moet uniek zijn binnen de subscription."
  type        = string
  default     = "rg-taskforce-goad"
}

variable "lab_name" {
  description = "Prefix voor alle resource-namen (VNet, subnet, NSG, VMs)."
  type        = string
  default     = "goad-light"
}

variable "location" {
  description = "Azure region."
  type        = string
  default     = "northeurope"
}

variable "vnet_cidr" {
  description = "CIDR voor het GOAD-VNet. Moet non-overlap zijn met alle andere VNets in de subscription."
  type        = string
  default     = "10.61.0.0/16"

  validation {
    condition     = can(cidrhost(var.vnet_cidr, 0)) && tonumber(split("/", var.vnet_cidr)[1]) >= 8
    error_message = "vnet_cidr moet een geldige CIDR zijn met prefix >= /8."
  }
}

variable "subnet_cidr" {
  description = "CIDR voor het VM-subnet. Moet /24 zijn (ip_offset-range 4-254 gaat daar van uit)."
  type        = string
  default     = "10.61.1.0/24"

  validation {
    condition     = can(cidrhost(var.subnet_cidr, 0)) && can(tonumber(split("/", var.subnet_cidr)[1])) && tonumber(split("/", var.subnet_cidr)[1]) == 24
    error_message = "subnet_cidr moet een geldige /24-CIDR zijn -- ip_offset-range in vm_config gaat daarvan uit."
  }
}

variable "artex_vnet_cidr" {
  description = "CIDR van vnet-rg-taskforce-lab. Inbound-regel in NSG; effectief na VNet-peering."
  type        = string
  default     = "10.60.0.0/16"

  validation {
    condition     = can(cidrhost(var.artex_vnet_cidr, 0)) && var.artex_vnet_cidr != "0.0.0.0/0" && tonumber(split("/", var.artex_vnet_cidr)[1]) >= 8
    error_message = "artex_vnet_cidr moet een geldige CIDR zijn, niet 0.0.0.0/0, en prefix >= /8."
  }
}

variable "ip_whitelist" {
  description = "IP-ranges die inbound RDP/WinRM mogen (jouw thuis/kantoor-IP). Leeg = alleen intra-VNet + Artex-peering."
  type        = list(string)
  default     = []

  validation {
    condition = alltrue([
      for cidr in var.ip_whitelist :
      can(cidrhost(cidr, 0)) && !contains(["0.0.0.0/0", "::/0"], cidr) && tonumber(split("/", cidr)[1]) >= 8
    ])
    error_message = "ip_whitelist moet geldige CIDRs bevatten, geen 0.0.0.0/0 of ::/0, en prefix >= /8."
  }
}

variable "username" {
  description = "Admin username voor alle Windows VMs."
  type        = string
  default     = "goadmin"
}

variable "vm_config" {
  description = "Per-VM configuratie. ip_offset wordt via cidrhost(subnet_cidr, offset) omgezet in een private IP; dus renumbering van subnet raakt deze map niet. Passwords zijn upstream GOAD-publiek -- override via tfvars voor non-public labs. schedule_mode volgt de artex-lab conventie: business_hours | 24_7 | off (zie README)."
  type = map(object({
    name            = string
    publisher       = string
    offer           = string
    windows_sku     = string
    windows_version = string
    ip_offset       = number
    password        = string
    size            = string
    schedule_mode   = string
  }))

  default = {
    "dc01" = {
      name            = "dc01"
      publisher       = "MicrosoftWindowsServer"
      offer           = "WindowsServer"
      windows_sku     = "2019-Datacenter"
      windows_version = "latest"
      ip_offset       = 10
      password        = "8dCT-DJjgScp"
      size            = "Standard_B2s"
      schedule_mode   = "business_hours"
    }
    "dc02" = {
      name            = "dc02"
      publisher       = "MicrosoftWindowsServer"
      offer           = "WindowsServer"
      windows_sku     = "2019-Datacenter"
      windows_version = "latest"
      ip_offset       = 11
      password        = "NgtI75cKV+Pu"
      size            = "Standard_B2s"
      schedule_mode   = "business_hours"
    }
    "srv02" = {
      name            = "srv02"
      publisher       = "MicrosoftWindowsServer"
      offer           = "WindowsServer"
      windows_sku     = "2019-Datacenter"
      windows_version = "latest"
      ip_offset       = 22
      password        = "NgtI75cKV+Pu"
      size            = "Standard_B2s"
      schedule_mode   = "business_hours"
    }
  }

  validation {
    condition = alltrue([
      for k, v in var.vm_config :
      v.ip_offset >= 4 && v.ip_offset <= 254
    ])
    error_message = "vm_config.ip_offset moet tussen 4 en 254 liggen (Azure reserveert .0-.3 en .255 binnen een /24-subnet)."
  }

  validation {
    condition     = length(distinct([for v in var.vm_config : v.ip_offset])) == length(var.vm_config)
    error_message = "vm_config.ip_offset moet uniek zijn per VM -- dubbele offsets geven een static-IP-conflict bij apply."
  }

  validation {
    condition     = alltrue([for v in var.vm_config : contains(["business_hours", "24_7", "off"], v.schedule_mode)])
    error_message = "vm_config.schedule_mode moet \"business_hours\", \"24_7\" of \"off\" zijn (anders draait auto-shutdown stilzwijgend niet)."
  }
}

variable "baseline_snapshot_enabled" {
  description = "Maak een OS-disk snapshot per VM als declaratieve baseline. Aanzetten NA een succesvolle Ansible-rol, niet bij eerste apply. prevent_destroy staat aan -- bewust vervangen vereist een flip van baseline_snapshot_date + terraform apply -replace."
  type        = bool
  default     = false
}

variable "baseline_snapshot_date" {
  description = "Datum-stempel (bv \"2026-12-16\") die in de snapshot-naam komt. Verplicht als baseline_snapshot_enabled=true; bump deze waarde om een nieuwe baseline te maken."
  type        = string
  default     = ""

  validation {
    condition     = !var.baseline_snapshot_enabled || var.baseline_snapshot_date != ""
    error_message = "baseline_snapshot_date is verplicht als baseline_snapshot_enabled=true (bv \"2026-12-16\")."
  }
}
