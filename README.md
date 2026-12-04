# Strain-Inevitable's Talos OS Kubernetes Home Lab (WIP)

A declarative, defense-in-depth Kubernetes homelab built on **Proxmox VE**, **Talos OS**, **HashiCorp Terraform**, **Tailscale**, and **HashiCorp Vault**.

## Pre-requisites

- [Talos OS](https://www.siderolabs.com/talos-linux) (immutable, API-driven Kubernetes OS)
- [Proxmox VE](https://www.proxmox.com/en) (or an equivalent Type-1 hypervisor supporting UEFI Secure Boot and vTPM 2.0)
- [HashiCorp Terraform](https://developer.hashicorp.com/terraform) (`>= 1.5`)
- [`talosctl`](https://www.talos.dev/latest/talos-guides/install/talosctl/) and [`kubectl`](https://kubernetes.io/docs/tasks/tools/)
- [Tailscale](https://tailscale.com/) account with an OAuth client for operator-based API proxying

---

## Setup

### Installing Talos OS

> [!IMPORTANT]
> These instructions target Proxmox VE. Adjust hardware emulation and firmware settings accordingly if you use a different hypervisor.

<details>
<summary>Prepping the ISO</summary>

1. Open the Talos [Image Factory](https://factory.talos.dev/).
2. Select **Cloud Server** as the hardware type.
3. Select Talos version **1.14.6**.
4. Select **Nocloud** as the platform.
5. Select **amd64** architecture and enable **Secure Boot**.
6. Under system extensions, select **only** `siderolabs/qemu-guest-agent` (`11.1.1`) to minimize the OS attack surface while enabling hypervisor telemetry and graceful shutdowns.
7. Leave customization boxes blank and choose **UEFI only**.
8. Copy the download link under **SecureBoot ISO** (do not download it to your workstation).
9. In Proxmox VE, navigate to your node's ISO storage volume $\rightarrow$ **ISO Images** $\rightarrow$ **Download from URL**.
10. Paste the URL, click **Query URL**, and click **Download**.

</details>

<details>
<summary>Setting up the VMs</summary>

Click **Create VM** in Proxmox VE and configure each tab as follows:

<details>
<summary>General Tab</summary>

- Assign a unique **VMID** (e.g., `700`) and descriptive **Name** (e.g., `kubeControl`) indicating a control-plane node.
- Optionally assign tags for resource grouping, then click **Next**.

</details>

<details>
<summary>OS Tab</summary>

- Set **ISO Image** to the Talos `1.14.6` Secure Boot ISO downloaded in the previous step, then click **Next**.

</details>

<details>
<summary>System Tab</summary>

- **Machine:** `q35` (modern PCIe chipset required for UEFI and vTPM support)
- **BIOS:** `OVMF (UEFI)`
- **Add EFI Disk:** Checked; set **EFI Storage** to the same datastore as the VM disk
- **Pre-enroll Keys:** **Unchecked** (allows Talos Secure Boot keys to enroll cleanly without third-party Microsoft UEFI keys)
- **SCSI Controller:** `VirtIO SCSI` *(avoids known boot hangs with `VirtIO SCSI single`)*
- **QEMU Agent:** Checked
- **Add TPM:** Checked; select local/shared datastore and set **Version** to `2.0` (provides hardware-backed key sealing for LUKS2 disk encryption)
- Click **Next**.

</details>

<details>
<summary>Disks Tab</summary>

- **Disk size (GiB):** `100`
- **SSD emulation:** Checked (if backed by SSD/NVMe storage)
- **Cache:** `Write through` or `No cache` (prevents data loss on host power interruption)
- **Discard:** Checked (enables TRIM/unmap space reclamation)
- Click **Next**.

</details>

<details>
<summary>CPU Tab</summary>

- **Cores:** `2`
- **Type:** `host` (exposes native CPU flags for AES-NI cryptographic acceleration)
- Click **Next**.

</details>

<details>
<summary>Memory Tab</summary>

- **Memory (MiB):** `4096` recommended (`2048` minimum)
- **Ballooning Device:** **Unchecked** (prevents dynamic memory reclamation/swapping and ensures predictable `etcd` and control-plane latency)
- Click **Next**.

</details>

<details>
<summary>Network Tab</summary>

- **Bridge:** Select your target LAN bridge (e.g., `vmbr0`)
- **Model:** `VirtIO` (paravirtualized network adapter)
- Click **Next**.

</details>

<details>
<summary>Confirm Tab</summary>

- Review all hardware parameters, check **Start after created**, and click **Finish**.
- Note the DHCP-assigned IP address displayed in the VM **Summary** tab.

</details>

<details>
<summary>Worker Node 1</summary>

Repeat the VM creation workflow above with the following resource adjustments:

- Assign an appropriate **VMID** (e.g., `710`) and **Name** (e.g., `kubeWorker0`).
- **Cores:** `4`
- **Memory (MiB):** `16384` recommended (`6144` minimum)
- Record the assigned IP address.

</details>

<details>
<summary>Worker Node 2</summary>

- Right-click **Worker Node 1** in Proxmox and select **Clone** (Full Clone).
- Assign a unique **VMID** (e.g., `720`) and **Name** (e.g., `kubeWorker1`).
- Start the VM and record its unique MAC and IP address.

</details>

</details>

---

### Setting up Kubernetes

<details>
<summary>Installing Controls</summary>

#### `talosctl`

```shell
curl -sL "[https://talos.dev/install](https://talos.dev/install)" | sh
talosctl version
```

#### `kubectl`

```shell
curl -LO "[https://dl.k8s.io/release/$(curl](https://dl.k8s.io/release/$(curl) -L -s [https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl](https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl)"
curl -LO "[https://dl.k8s.io/release/$(curl](https://dl.k8s.io/release/$(curl) -L -s [https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl.sha256](https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl.sha256)"
echo "$(cat kubectl.sha256)  kubectl" | sha256sum --check
sudo install -o root -g root -m 0755 kubectl /usr/local/bin/kubectl
kubectl version --client
```

#### HashiCorp Terraform

<details>
<summary>Debian / Ubuntu</summary>

```shell
wget -O - [https://apt.releases.hashicorp.com/gpg](https://apt.releases.hashicorp.com/gpg) | sudo gpg --dearmor -o /usr/share/keyrings/hashicorp-archive-keyring.gpg
echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] [https://apt.releases.hashicorp.com](https://apt.releases.hashicorp.com) $(grep -oP '(?<=UBUNTU_CODENAME=).*' /etc/os-release || lsb_release -cs) main" | sudo tee /etc/apt/sources.list.d/hashicorp.list
sudo apt update && sudo apt install terraform
```

</details>

<details>
<summary>CentOS / RHEL</summary>

```shell
sudo yum install -y yum-utils
sudo yum-config-manager --add-repo [https://rpm.releases.hashicorp.com/RHEL/hashicorp.repo](https://rpm.releases.hashicorp.com/RHEL/hashicorp.repo)
sudo yum -y install terraform
```

</details>

<details>
<summary>Fedora</summary>

```shell
wget -O- [https://rpm.releases.hashicorp.com/fedora/hashicorp.repo](https://rpm.releases.hashicorp.com/fedora/hashicorp.repo) | sudo tee /etc/yum.repos.d/hashicorp.repo
sudo yum list available | grep hashicorp
sudo dnf -y install terraform
```

</details>

</details>

<details>
<summary>Preparing the Repo</summary>

Create the repository structure and configure `.gitignore` before generating secrets or Terraform state:

```shell
mkdir -p ~/homelab && cd ~/homelab
nano .gitignore
```

```gitignore
# Terraform state and local plans (contain sensitive metadata)
.terraform/
*.tfstate
*.tfstate.*
*.lock.hcl
plan
tfplan

# Secret variable files
*.tfvars
*.auto.tfvars
secret*.yaml

# Environments
.env
*.snapshot

# Talos OS config
**/talosconfig
**/controlplane.yaml
**/worker.yaml
**/secrets.yaml
**/talos/generated/**
```

Initialize and push the repository:

```shell
cd ~/homelab
git init -b main
git add .gitignore README.md providers.tf apps/ scripts/ struct/
git commit -m "Initial commit"
gh repo create --source=. --public --push
```

</details>

<details>
<summary>Initializing Kubernetes</summary>

Generate base Talos machine configurations and apply role-specific and TPM 2.0 disk-encryption patches (automated via `scripts/config-talos.sh`):

```shell
mkdir -p struct/talos/generated struct/talos/patches
talosctl gen config <cluster-name> https://<control-plane-ip>:6443 -o struct/talos/generated/
nano struct/talos/patches/tpm-encryption.yaml
```

```yaml
apiVersion: v1alpha1
kind: VolumeConfig
name: STATE
encryption:
  provider: luks2
  keys:
    - slot: 0
      tpm: {}
---
apiVersion: v1alpha1
kind: VolumeConfig
name: EPHEMERAL
encryption:
  provider: luks2
  keys:
    - slot: 0
      tpm: {}
      lockToState: true
```

Patch the generated control-plane and worker manifests and lock down file permissions:

```shell
talosctl machineconfig patch struct/talos/generated/controlplane.yaml \
  --patch @struct/talos/patches/base.yaml \
  --patch @struct/talos/patches/controlplane.yaml \
  --patch @struct/talos/patches/tpm-encryption.yaml \
  -o struct/talos/generated/controlplane.yaml

talosctl machineconfig patch struct/talos/generated/worker.yaml \
  --patch @struct/talos/patches/base.yaml \
  --patch @struct/talos/patches/worker.yaml \
  --patch @struct/talos/patches/tpm-encryption.yaml \
  -o struct/talos/generated/worker.yaml

chmod 600 struct/talos/generated/*
```

Apply configurations to each node, bootstrap `etcd`, and retrieve `kubeconfig`:

```shell
talosctl apply-config --insecure -n <control-plane-ip> -f struct/talos/generated/controlplane.yaml
talosctl apply-config --insecure -n <worker1-ip> -f struct/talos/generated/worker.yaml
talosctl apply-config --insecure -n <worker2-ip> -f struct/talos/generated/worker.yaml

talosctl bootstrap -n <control-plane-ip>
talosctl kubeconfig -n <control-plane-ip>
```

</details>

<details>
<summary>Verifying Secure Boot & Volume Encryption</summary>

Run the following on every node (`<control-plane-ip>`, `<worker1-ip>`, `<worker2-ip>`) to confirm UEFI Secure Boot enforcement and TPM-sealed LUKS2 volumes:

```shell
talosctl get securitystate -n <node-ip>
talosctl get volumestatus STATE -n <node-ip> -o yaml
talosctl get volumestatus EPHEMERAL -n <node-ip> -o yaml
```

</details>

---

## Security Architecture: The 4Cs of Cloud-Native Security

This homelab implements defense-in-depth using the **4Cs of Cloud-Native Security** (**Cloud**, **Cluster**, **Container**, and **Code**), where each outer layer protects the inner layers from unauthorized access, tampering, and lateral movement.

| 4Cs Layer | Homelab Controls & Settings | Governing Standards & Documents |
| :--- | :--- | :--- |
| **1. Cloud** *(Infrastructure & Perimeter)* | Proxmox Datacenter & VM default-`DROP` firewalls, `trusted_k8s` IPSet, `k8s_nodes` security group, `macfilter`, `ipfilter` + per-VM `ipfilter-net0` `/32` anti-spoofing, OVMF Secure Boot, vTPM 2.0, LUKS2 encryption (`lockToState: true`), disabled memory ballooning | • **Kubernetes Docs:** *Overview of Cloud Native Security (4Cs)*<br>• **NIST SP 800-53 Rev. 5:** `SC-7`, `SC-28`, `SI-7`, `IA-3`, `CM-6`<br>• **NIST SP 800-190:** *Application Container Security Guide* (§4.5 Host/Hardware)<br>• **CIS Benchmarks:** Host Firewall & UEFI Hardening |
| **2. Cluster** *(Control Plane, Identity & Secrets)* | Talos mTLS API-only management (zero SSH/console), Tailscale MagicDNS/HTTPS & `tailscale-operator` API server proxy (port `6443` hidden from LAN/WAN), Kubernetes RBAC, HashiCorp Vault Shamir unseal (3-of-5) + root token revocation, `cert-manager` PKI | • **Kubernetes Docs:** *Overview of Cloud Native Security (4Cs)*<br>• **NSA/CISA:** *Kubernetes Hardening Guide* (Network Separation, AuthN/RBAC, Secrets)<br>• **NIST SP 800-53 Rev. 5:** `AC-2`, `AC-3`, `AC-6`, `IA-2`, `SC-8`, `SC-12`<br>• **CIS Kubernetes Benchmark:** §1 (Control Plane) & §5 (RBAC) |
| **3. Container** *(Runtime & Image Hardening)* | Immutable read-only `squashfs` OS filesystem, minimal Image Factory schematic (`qemu-guest-agent` only, no shells/package managers), `containerd` namespace/cgroup isolation, isolated `local-path-storage` PVs | • **Kubernetes Docs:** *Overview of Cloud Native Security (4Cs)*<br>• **NIST SP 800-190:** *Application Container Security Guide* (§4.1 Images, §4.4 Runtime)<br>• **NIST SP 800-53 Rev. 5:** `CM-7`, `SC-39`, `SI-7`<br>• **CIS Kubernetes Benchmark:** §5.2 (Pod Security Standards) |
| **4. Code** *(IaC, Drift Control & Secret Hygiene)* | Declarative Terraform HCL modules (`apps/*`, `struct/vault-config/`), modular Talos YAML patches (`struct/talos/patches/`), strict `.gitignore` rules excluding state/keys/configs, `sensitive = true` HCL variables | • **Kubernetes Docs:** *Overview of Cloud Native Security (4Cs)*<br>• **NIST SP 800-53 Rev. 5:** `CM-2`, `CM-3`, `SA-10`, `IA-5(7)`<br>• **OWASP:** *Infrastructure as Code (IaC) Security* & *Secrets Management Cheat Sheets* |

---

### The First C: Cloud

The **Cloud** layer secures the physical/virtualized compute host, hypervisor network perimeter, firmware integrity, and storage at rest. Because all inner layers rely on the underlying infrastructure, compromising the hypervisor or network perimeter compromises the entire cluster.

> [!IMPORTANT]
> Configure static DHCP leases and add your admin workstation IP to `trusted_k8s` **before** enabling the Proxmox Datacenter Firewall to prevent administrative lockout.

<details>
<summary>Network Perimeter & Hypervisor Hardening</summary>

#### Settings in Place (`apps/proxmox/proxmox.tf` & `apps/proxmox/firewall.tf`)

1. **Static IP & MAC Binding:** Router DHCP reservations pin the Proxmox host, admin workstation, and Talos nodes (`controlplane`, `worker1`, `worker2`) to deterministic LAN IPs (`var.talos_nodes`).
2. **Datacenter IPSet (`trusted_k8s`):** Aggregates authorized management and cluster endpoints—the admin workstation IP (`/32`), each Talos node IP (`/32`), and the Tailscale CGNAT range (`100.64.0.0/10`).
3. **Datacenter Perimeter Firewall (`proxmox_virtual_environment_cluster_firewall`):**
   - `enabled = true`, `input_policy = "DROP"`, `output_policy = "ACCEPT"`.
   - Inbound rule permits TCP ports `8006` (Proxmox Web UI/API) and `22` (SSH) **exclusively** from `+trusted_k8s` (the `+` prefix references the Datacenter IPSet).
4. **Datacenter Security Group (`k8s_nodes`):**
   - **Rule 0:** `IN ACCEPT` UDP `67:68` (permits DHCP lease renewals).
   - **Rule 1:** `IN ACCEPT` from `+dc/trusted_k8s` (permits inter-node Kubernetes/Talos traffic and admin access while blocking all other LAN hosts).
5. **Per-VM Firewall & Anti-Spoofing (`talos_vm_options` & `ipfilter-net0`):**
   - Enforces `enabled = true`, `input_policy = "DROP"`, `output_policy = "ACCEPT"`, `dhcp = true`, `ndp = true`, and `macfilter = true` (locks each VM NIC to its assigned hardware MAC address).
   - Enforces `ipfilter = true` paired with a VM-scoped IPSet named `ipfilter-net0` containing only that VM's `/32` IP address (`${each.value.ip}/32`). This prevents any compromised VM from spoofing another node's source IP on `vmbr0` while permitting legitimate node-to-node communication.
6. **Hardware Root of Trust & Volume Encryption:**
   - `OVMF` UEFI Secure Boot (`pre_enrolled_keys = false`) + `TPM 2.0` (`tpm_state`) + `LUKS2` volume encryption on `STATE` and `EPHEMERAL` (`lockToState: true`).
   - Memory ballooning disabled (`ballooning = false`) to prevent host-level memory overcommit and swap exposure.

#### How It Applies the 4Cs & Governing Requirements

- **4Cs Application:** Establishes a default-deny network boundary around the hypervisor and VM interfaces and cryptographically binds OS boot integrity and disk confidentiality to virtual hardware.
- **Governing Documents:**
  - **NIST SP 800-53 Rev. 5 (`SC-7` Boundary Protection & `IA-3` Device Identification):** Satisfied by default `DROP` ingress policies, `trusted_k8s` allowlisting, `macfilter`, and `ipfilter-net0` source-IP verification.
  - **NIST SP 800-53 Rev. 5 (`SC-28` Protection of Information at Rest & `SI-7` System Integrity):** Satisfied by UEFI Secure Boot and TPM 2.0 PCR-sealed LUKS2 encryption (`lockToState: true`), ensuring disk volumes cannot be decrypted if boot measurements change or disks are detached.
  - **NIST SP 800-190 (§4.5 Hardware & Host Countermeasures) & CIS Benchmarks:** Satisfied by hypervisor VM isolation, disabled memory ballooning, and host-level stateful firewalling.

#### Verification

- **External / Untrusted Network (Tailscale OFF):** `kubectl` requests time out.
- **External / Untrusted Network (Tailscale ON):** `kubectl` succeeds via the Tailscale API proxy.
- **Untrusted LAN Host:** ICMP `ping` and TCP scans against the control plane and workers suffer 100% packet loss.

</details>

---

### The Second C: Cluster

The **Cluster** layer protects the Kubernetes control plane, API server endpoint, authentication/authorization policies, and runtime secrets management.

<details>
<summary>Zero-Trust API Proxy & Identity (Tailscale)</summary>

#### Settings in Place (`apps/tailscale/tailscale.tf`)

- **Tailnet DNS & TLS:** `MagicDNS` and `HTTPS Certificates` enabled in the Tailscale Admin Console.
- **Tailscale Kubernetes Operator (`v1.104.7`):** Deployed via Terraform Helm release with `apiServerProxyConfig.mode = "true"` and tagged via `operatorConfig.defaultTags`.
- **RBAC Authorization:** Explicit `ClusterRoleBinding` (`tailscale-operator-admin`) mapping the authenticated Tailscale identity to `cluster-admin`.

```hcl
resource "helm_release" "tailscale_operator" {
  name       = "tailscale-operator"
  repository = "[https://pkgs.tailscale.com/helmcharts](https://pkgs.tailscale.com/helmcharts)"
  chart      = "tailscale-operator"
  version    = "1.104.7"
  namespace  = kubernetes_namespace_v1.tailscale.metadata[0].name

  set = [
    {
      name  = "apiServerProxyConfig.mode"
      value = "true"
    }
  ]
  set_list = [
    {
      name  = "operatorConfig.defaultTags"
      value = [var.tailscale_tag]
    }
  ]
  set_sensitive = [
    {
      name  = "oauth.clientId"
      value = var.tailscale_cid
    },
    {
      name  = "oauth.clientSecret"
      value = var.tailscale_secret
    }
  ]
}

resource "kubernetes_cluster_role_binding_v1" "tailscale_admin" {
  metadata {
    name = "tailscale-operator-admin"
  }
  role_ref {
    api_group = "rbac.authorization.k8s.io"
    kind      = "ClusterRole"
    name      = "cluster-admin"
  }
  subject {
    api_group = "rbac.authorization.k8s.io"
    kind      = "User"
    name      = "<your-tailscale-email>"
  }
}
```

Apply and configure `kubectl` to route through the operator proxy:

```shell
terraform -chdir=apps/tailscale plan -out=tfplan
terraform -chdir=apps/tailscale apply tfplan
tailscale configure kubeconfig tailscale-operator
```

</details>

<details>
<summary>Centralized Secrets & PKI Management (HashiCorp Vault & cert-manager)</summary>

#### Settings in Place (`apps/vault/vault.tf`, `struct/vault-config/config.tf`, `apps/cert-manager/cert-manager.tf`)

- **HashiCorp Vault:** Deployed into the `vault` namespace via Terraform with Raft integrated storage backed by persistent storage.
- **Shamir's Secret Sharing & Root Token Revocation:** Initialized with 5 key shares and a 3-key unseal threshold (`vault operator init`). After applying `struct/vault-config` to configure authentication backends and policies, the bootstrap `initial-root-token` is immediately revoked (`vault token revoke -self`).
- **Automated Certificate Management:** `cert-manager` (`apps/cert-manager/cert-manager.tf`) automates X.509 certificate issuance and rotation for internal cluster workloads.

```shell
# Deploy Vault infrastructure
terraform -chdir=apps/vault apply

# Initialize and unseal (requires 3 of 5 unseal keys)
kubectl exec -it -n vault vault-0 -- vault operator init
kubectl exec -it -n vault vault-0 -- vault operator unseal <unseal-key-1>
kubectl exec -it -n vault vault-0 -- vault operator unseal <unseal-key-2>
kubectl exec -it -n vault vault-0 -- vault operator unseal <unseal-key-3>

# Configure Vault backends via Terraform and revoke the initial root token
kubectl port-forward -n vault pod/vault-0 8200:8200 &
export VAULT_ADDR="[http://127.0.0.1:8200](http://127.0.0.1:8200)"
export VAULT_TOKEN="<initial-root-token>"
terraform -chdir=struct/vault-config apply

kubectl exec -it -n vault vault-0 -- \
  env VAULT_TOKEN="<initial-root-token>" vault token revoke -self
```

#### How It Applies the 4Cs & Governing Requirements

- **4Cs Application:** Eliminates direct exposure of the Kubernetes API server (`6443`) to untrusted networks, enforces cryptographic identity for both OS (`talosconfig` mTLS) and cluster (`tailscale-operator` WireGuard + OAuth) administration, and centralizes secret lifecycle management.
- **Governing Documents:**
  - **NSA/CISA *Kubernetes Hardening Guide* (Network Separation, Authentication & Secrets Management):** Satisfied by restricting API server reachability behind an authenticated WireGuard proxy, eliminating SSH access to nodes, encrypting `etcd`/`STATE` at rest, and revoking root bootstrap tokens.
  - **NIST SP 800-53 Rev. 5 (`AC-2` Account Management, `AC-6` Least Privilege, `IA-2` Identification & Authentication, `SC-8` Transmission Confidentiality, `SC-12` Cryptographic Key Management):** Satisfied by revoking the Vault root token immediately after provisioning, enforcing mTLS/WireGuard transport encryption, and splitting Vault master key custody via Shamir's Secret Sharing.
  - **CIS *Kubernetes Benchmark* (§1 Control Plane & §5 RBAC):** Satisfied by explicit RBAC bindings and isolated control-plane management endpoints.

</details>

---

### The Third C: Container

The **Container** layer secures the container runtime, workload isolation boundaries, and the underlying OS image hosting container workloads.

<details>
<summary>Immutable OS Runtime & Workload Isolation</summary>

#### Settings in Place

- **Immutable Read-Only Root Filesystem:** Talos OS boots from a signed, read-only `squashfs` image into RAM. Host binaries and system directories cannot be modified at runtime, neutralizing persistence mechanisms that rely on modifying host binaries or cron/systemd units.
- **Minimalist Attack Surface (Image Factory Schematic):** Built with *only* `siderolabs/qemu-guest-agent` (`11.1.1`). Package managers (`apt`, `apk`, `yum`), interactive shells (`/bin/sh`, `/bin/bash`), compilers, and network debugging tools are completely absent from the host OS.
- **Hardened Runtime & Storage Isolation:** Workloads execute inside `containerd` using Linux kernel namespaces and cgroups, with persistent storage isolated per PVC via `apps/local-path-storage/local-path-storage.tf` and cluster telemetry monitored via `apps/monitoring/grafana.tf` and `apps/k8s-inspect`.

#### How It Applies the 4Cs & Governing Requirements

- **4Cs Application:** Minimizes available binaries and writable host paths so that even if an application container is compromised, privilege escalation and host-level persistence are severely constrained.
- **Governing Documents:**
  - **NIST SP 800-190 (*Application Container Security Guide*, §4.1 Image Countermeasures & §4.4 Runtime Countermeasures):** Satisfied by using a minimal, purpose-built OS image without extraneous packages/shells and enforcing an immutable runtime filesystem.
  - **NIST SP 800-53 Rev. 5 (`CM-7` Least Functionality & `SC-39` Process Isolation):** Satisfied by stripping non-essential services/utilities from the Talos image and isolating workloads via `containerd` namespaces and dedicated persistent volumes.
  - **CIS *Kubernetes Benchmark* (§5.2 Pod Security Standards):** Aligns with restricted host-access principles by removing host shell/package exposure.

</details>

---

### The Fourth C: Code

The **Code** layer secures how infrastructure and workloads are defined, versioned, reviewed, and deployed—preventing configuration drift and credential leakage.

<details>
<summary>Declarative IaC, Patch Management & Secret Hygiene</summary>

#### Settings in Place

- **Modular Infrastructure as Code (`apps/*`, `struct/vault-config/`, `providers.tf`):** All Proxmox VMs and firewall rules, Tailscale operator resources, Vault deployment/policies, `cert-manager`, `local-path-storage`, `monitoring`, and `rancher` are declared in version-controlled Terraform HCL referencing a shared root `providers.tf`.
- **Declarative Machine Configuration Patching (`struct/talos/patches/` & `scripts/config-talos.sh`):** Cluster configurations are compiled reproducibly from small, auditable YAML patches (`base.yaml`, `controlplane.yaml`, `worker.yaml`, `tpm-encryption.yaml`) rather than imperative manual edits.
- **Repository Secret Hygiene (`.gitignore` & HCL Sensitivity Controls):**
  - `.gitignore` explicitly blocks Terraform state/plans (`*.tfstate`, `*.tfstate.*`, `tfplan`, `plan`), secret variable files (`*.tfvars`, `*.auto.tfvars`, `secret*.yaml`), environment files (`.env`), and generated Talos PKI/secrets (`**/talosconfig`, `**/secrets.yaml`, `**/controlplane.yaml`, `**/worker.yaml`, `**/talos/generated/**`).
  - Sensitive provider inputs (`tailscale_cid`, `tailscale_secret`, Proxmox API tokens) are declared with `sensitive = true` in `variables.tf` so secrets are masked in CLI output and plan logs.

#### How It Applies the 4Cs & Governing Requirements

- **4Cs Application:** Treats infrastructure and security policies as auditable, repeatable source code while ensuring cryptographic keys, state files, and tokens never enter version control.
- **Governing Documents:**
  - **NIST SP 800-53 Rev. 5 (`CM-2` Baseline Configuration, `CM-3` Configuration Change Control, `SA-10` Developer Configuration Management):** Satisfied by maintaining declarative Terraform HCL and Talos YAML patches in Git for deterministic rebuilds and drift detection.
  - **NIST SP 800-53 Rev. 5 (`IA-5(7)` No Embedded Unencrypted Static Authenticators) & OWASP *Secrets Management* / *IaC Security Cheat Sheets*:** Satisfied by excluding `.tfvars`, `.tfstate`, and `secrets.yaml` via `.gitignore`, marking sensitive variables in Terraform, and delegating runtime secrets to HashiCorp Vault.

</details>

---

## Repository Structure

```console
homelab/
├── apps
│   ├── cert-manager
│   │   ├── cert-manager.tf
│   │   └── providers.tf -> ../../providers.tf
│   ├── k8s-inspect
│   │   └── providers.tf -> ../../providers.tf
│   ├── local-path-storage
│   │   ├── local-path-storage.tf
│   │   └── providers.tf -> ../../providers.tf
│   ├── monitoring
│   │   ├── grafana.tf
│   │   ├── providers.tf -> ../../providers.tf
│   │   └── variables.tf
│   ├── proxmox
│   │   ├── firewall.tf
│   │   ├── providers.tf -> ../../providers.tf
│   │   ├── proxmox.tf
│   │   └── variables.tf
│   ├── rancher
│   │   ├── providers.tf -> ../../providers.tf
│   │   ├── rancher.tf
│   │   └── variables.tf
│   ├── tailscale
│   │   ├── providers.tf -> ../../providers.tf
│   │   ├── tailscale.tf
│   │   └── variables.tf
│   └── vault
│       ├── providers.tf -> ../../providers.tf
│       ├── terraform.tfstate
│       ├── terraform.tfstate.backup
│       └── vault.tf
├── providers.tf
├── README.md
├── scripts
│   ├── config-talos.sh
│   ├── initUpgradeEverything.sh
│   └── restartEverything.sh
└── struct
    ├── talos
    │   ├── generated
    │   │   ├── controlplane.yaml
    │   │   ├── secrets.yaml
    │   │   ├── talosconfig
    │   │   └── worker.yaml
    │   └── patches
    │       ├── base.yaml
    │       ├── controlplane.yaml
    │       ├── tpm-encryption.yaml
    │       └── worker.yaml
    └── vault-config
        ├── config.tf
        └── providers.tf -> ../../providers.tf
```
