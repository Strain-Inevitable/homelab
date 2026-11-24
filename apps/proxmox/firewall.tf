# 1. Datacenter IPSet: trusted_k8s
resource "proxmox_virtual_environment_firewall_ipset" "trusted_k8s" {
  name    = "trusted_k8s"
  comment = "Trusted Kubernetes nodes, admin workstation, and Tailscale CGNAT"

  # Add workstation IP
  cidr {
    name    = "${var.workstation_ip}/32"
    comment = "Admin workstation"
  }

  # Add Tailscale CGNAT range
  cidr {
    name    = "100.64.0.0/10"
    comment = "Tailscale CGNAT subnet"
  }

  # Dynamically add every Talos node IP
  dynamic "cidr" {
    for_each = var.talos_nodes
    content {
      name    = "${cidr.value.ip}/32"
      comment = "Talos node: ${cidr.key}"
    }
  }
}

# 2. Datacenter Security Group: k8s_nodes (must be lowercase)
resource "proxmox_virtual_environment_cluster_firewall_security_group" "k8s_nodes" {
  name    = "k8s_nodes"
  comment = "Perimeter rules for Talos Kubernetes VMs"

  rule {
    type    = "in"
    action  = "ACCEPT"
    proto   = "udp"
    dport   = "67:68"
    comment = "Allow DHCP"
  }

  rule {
    type    = "in"
    action  = "ACCEPT"
    source  = "+dc/${proxmox_virtual_environment_firewall_ipset.trusted_k8s.name}"
    comment = "Allow traffic from trusted k8s IPSet"
  }
}

# 3. Datacenter-level inbound rules (omit node_name and vm_id for cluster scope)
resource "proxmox_virtual_environment_firewall_rules" "cluster" {
  depends_on = [proxmox_virtual_environment_firewall_ipset.trusted_k8s]

  rule {
    type    = "in"
    action  = "ACCEPT"
    source  = "+dc/${proxmox_virtual_environment_firewall_ipset.trusted_k8s.name}"
    proto   = "tcp"
    dport   = "8006,22"
    comment = "Allow Proxmox Web UI/API and SSH from trusted_k8s"
  }
}

# 4. Datacenter-level firewall options (applied AFTER allow rules to prevent lockout)
resource "proxmox_virtual_environment_cluster_firewall" "datacenter" {
  depends_on = [proxmox_virtual_environment_firewall_rules.cluster]

  enabled       = true
  input_policy  = "DROP"
  output_policy = "ACCEPT"
}

# 5. Attach k8s_nodes Security Group to each Talos VM
resource "proxmox_virtual_environment_firewall_rules" "talos_vm_rules" {
  for_each    = var.talos_nodes
  depends_on = [proxmox_virtual_environment_cluster_firewall_security_group.k8s_nodes]

  node_name = var.proxmox_node
  vm_id     = each.value.vm_id

  rule {
    security_group = proxmox_virtual_environment_cluster_firewall_security_group.k8s_nodes.name
    enabled        = true
    comment        = "Apply k8s_nodes security group"
  }
}

# 6. VM-level anti-spoofing allowlist for net0 (must be named "ipfilter-net0")
resource "proxmox_virtual_environment_firewall_ipset" "talos_ipfilter" {
  for_each = var.talos_nodes

  node_name = var.proxmox_node
  vm_id     = each.value.vm_id
  name      = "ipfilter-net0"
  comment   = "Allowed source IP on net0 for ${each.key}"

  cidr {
    name    = "${each.value.ip}/32"
    comment = "Primary static LAN IP for ${each.key}"
  }
}

# 7. Enable per-VM firewall options (DHCP, NDP, MAC filter, IP filter, default DROP)
resource "proxmox_virtual_environment_firewall_options" "talos_vm_options" {
  for_each   = var.talos_nodes
  depends_on = [proxmox_virtual_environment_firewall_rules.talos_vm_rules]

  node_name     = var.proxmox_node
  vm_id         = each.value.vm_id
  enabled       = true
  dhcp          = true
  ndp           = true
  macfilter     = true
  ipfilter      = true # Prevents VMs from spoofing unauthorized source IPs
  input_policy  = "DROP"
  output_policy = "ACCEPT"
}
