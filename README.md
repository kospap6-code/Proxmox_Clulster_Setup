# Proxmox VE 3-Node Virtualization & Ceph Storage Cluster Setup

A production-ready infrastructure deployment blueprint focused on multi-node hypervisor clustering, network paravirtualization optimization, and high-availability enterprise services.

---

## 🏗️ Core Infrastructure Architecture

### Hypervisor Tier
* **Proxmox Cluster:** 3-Node High-Availability Cluster consisting of nodes `pven1`, `pven2`, and `pven3`.
* **Network Backbone:** Single-bridge architecture (`vmbr0`) optimized with custom VirtIO models for direct Layer-2 frame passing and local low-latency routing.

### Distributed Storage Tier
* **Storage Engine:** Integrated Ceph Distributed Storage Pool.
* **VM Hard Disks:** Provisioned directly onto the Ceph block store using `Thin Provisioning`, `Discard` (TRIM support), and asynchronous `IO Thread` allocations to maximize IOPS and bypass pipeline bottlenecks.

---

## 🖥️ Virtual Machine Deployments & Kernel Tuning

### 1. Windows 11 Pro Workstation (`VM 100`)
* **Core Resources:** 6 vCPUs | 6.00 GiB RAM | 150 GiB Boot Disk.
* **Kernel Optimization:** 
  * Storage parsed via the **VirtIO SCSI Single** controller. Bypassed native Windows installer limitations by manually loading the Red Hat `vioscsi\w11\amd64` storage driver at partition initialization.
  * Virtual interface bound to the **NetKVM (paravirtualized)** ethernet driver bundle for bare-metal network throughput across `vmbr0`.
* **Telemetry Orchestration:** Fully provisioned with the `virtio-win-guest-tools` bundle to register the `QEMU Guest Agent` daemon. This enables advanced memory ballooning reporting, clean host-initiated ACPI shutdowns, and file-system consistent storage freezes.

### 2. Windows Server 2025 Standard (`VM 101`)
* **Core Resources:** 4 vCPUs | 8.00 GiB RAM | 100 GiB Boot Disk.
* **Deployment Profile:** Desktop Experience (Full GUI) evaluation baseline.
* **Platform Hardening:** 
  * Modernized `q35` machine type executing virtualized `OVMF (UEFI)` secure boot firmware.
  * Provisioned an isolated, simulated `vTPM 2.0` cryptoprocessor stored on the Ceph cluster pool to satisfy modern Microsoft Secured-Core operating system security standards.
* **Driver Pipeline:** Injected `vioscsi\2k25\amd64` and `NetKVM\2k25\amd64` translation layers during early OS bootstrap phases.

---

## 🛠️ Deployment Integration Workflow
1. **Machine Standardization:** Standardized virtual profiles to build exclusively on modern Q35 motherboard emulations rather than legacy i440fx chips.
2. **Snapshot Readiness:** Activated the `Use QEMU Guest Agent` flag and enforced `Freeze/thaw guest filesystems` within Proxmox Options to guarantee seamless, crash-consistent cluster-wide backup snapshots.
3. **Driver Injections:** Mounted the Red Hat VirtIO driver ISO alongside standard Microsoft ISO media to feed storage and ethernet translation bridges directly to the guest kernels out of the box.

---
---

## 📈 Engineering Roadmap & Next Steps
- [x] Establish high-performance paravirtualized IO pathways.
- [x] Resolve KVM guest telemetry communications inside Windows kernels.
- [ ] Deploy a multi-user **Remote Desktop Services (RDS)** Host infrastructure environment on Windows Server.
- [ ] Provision and test lightweight **Thin Client** terminal configurations using customized remote display protocols (RDP) to stream session-based virtual desktops.
