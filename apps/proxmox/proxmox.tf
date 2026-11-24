# Read-only query to verify connection to your Proxmox host
data "proxmox_virtual_environment_nodes" "available_nodes" {}

output "proxmox_nodes" {
  value = data.proxmox_virtual_environment_nodes.available_nodes.names
}

# Nodes
resource "proxmox_virtual_environment_vm" "talos" {
  for_each  = var.talos_nodes

  node_name       = var.proxmox_node
  vm_id           = each.value.vm_id
  name            = each.value.vm_name
  bios            = "ovmf"
  machine         = "q35"
  scsi_hardware   = "virtio-scsi-pci"
  boot_order      = ["scsi0", "ide2", "net0"]
  keyboard_layout = "en-us"
  on_boot         = false
  started         = true
  tablet_device   = true
  tags            = ["kube"]

  agent {
    enabled = false
    timeout = "15s"
    trim    = false
    type    = "virtio"

    wait_for_ip {
      disabled = true
    }
  }

  cdrom {
    file_id   = "none"
    interface = "ide2"
  }

  cpu {
    cores   = each.value.cores
    sockets = 1
    type    = "host"
  }

  memory {
    dedicated = each.value.memory
    floating  = 0
  }

  efi_disk {
    datastore_id      = "local-lvm"
    file_format       = "raw"
    type              = "4m"
    pre_enrolled_keys = false
  }

  tpm_state {
    datastore_id = "local-lvm"
    version      = "v2.0"
  }

  disk {
    aio          = "io_uring"
    backup       = true
    cache        = "writethrough"
    datastore_id = "local-lvm"
    discard      = "on"
    file_format  = "raw"
    interface    = "scsi0"
    iothread     = false
    replicate    = true
    size         = 100
    ssd          = true
  }

  network_device {
    bridge       = "vmbr0"
    disconnected = false
    enabled      = true
    firewall     = true
    mac_address  = each.value.mac_address
    model        = "virtio"
  }

  operating_system {
    type = "l26"
  }

  lifecycle {
    prevent_destroy = true
  }
}
