# New perimeter firewall variables
variable "proxmox_node" {
  type        = string
  description = "Name of your Proxmox VE node (e.f., pve)"
}

variable "workstation_ip" {
  type        = string
  description = "Static LAN IP of your admin desktop workstation"
}

variable "talos_nodes" {
  type = map(object({
    vm_id       = number
    vm_name     = string
    ip          = string
    mac_address = string
    cores       = number
    memory      = number
  }))
  description = "Map of Talos VM names to their Proxmox VMIDs and static IPs"
  # Example:
  # {
  #   controlplane = { vm_id = 100, ip = "192.168.0.1" }
  #   worker1      = { vm_id = 101, ip = "192.168.0.2" }
  #   worker2      = { vm_id = 102, ip = "192.168.0.3" }
  # }
}

# Existing provider credentials
variable "prox_endpoint" {
  type      = string
  sensitive = true
}

variable "prox_api" {
  type      = string
  sensitive = true
}
