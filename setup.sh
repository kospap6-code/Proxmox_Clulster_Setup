# Proxmox Cluster & Ceph Setup Guide

A complete step-by-step guide for building a 3-node Proxmox cluster with Ceph shared storage.

---

## Infrastructure Overview

| Node | FQDN | Management IP | Cluster Link 0 | Cluster Link 1 | Web UI |
|------|------|--------------|----------------|----------------|--------|
| pven1 | pven1.mcampus.gr | 10.131.161.70/24 | 10.10.6.70/24 | 10.10.7.70/24 | https://10.131.161.70:8006 |
| pven2 | pven2.mcampus.gr | 10.131.161.71/24 | 10.10.6.71/24 | 10.10.7.71/24 | https://10.131.161.71:8006 |
| pven3 | pven3.mcampus.gr | 10.131.161.72/24 | 10.10.6.72/24 | 10.10.7.72/24 | https://10.131.161.72:8006 |

### NIC Assignment (per node)

| Interface | Role | Subnet |
|-----------|------|--------|
| nic15 | Management (Web UI, SSH, API) | 10.131.161.0/24 |
| nic6 | Cluster Link 0 — primary Corosync | 10.10.6.0/24 |
| nic7 | Cluster Link 1 — Corosync failover | 10.10.7.0/24 |

> **Tip:** To identify which physical port each NIC maps to, use `ethtool nicXX` — the port LED will blink.

---

## Part 1 — Network Configuration

### 1.1 Configure `/etc/network/interfaces` on each node

```bash
nano /etc/network/interfaces
```

```ini
auto lo
iface lo inet loopback

# Management
auto vmbr0
iface vmbr0 inet static
    address 10.131.161.71/24       # change per node
    gateway 10.131.160.1
    bridge-ports nic15
    bridge-stp off
    bridge-fd 0

# Primary Cluster Network
auto nic6
iface nic6 inet static
    address 10.10.6.71/24          # change per node

# Redundant Backup Cluster Network
auto nic7
iface nic7 inet static
    address 10.10.7.71/24          # change per node
```

Apply changes:

```bash
ifreload -a
```

### 1.2 Set DNS

```bash
nano /etc/resolv.conf
```

```
nameserver 1.1.1.1    # replace with your DNS server IP
```

Save: `Ctrl + O` → `Enter` → `Ctrl + X`

```bash
systemctl restart networking
```

---

## Part 2 — Create the Proxmox Cluster

### 2.1 Create the cluster on pven1

1. Log into the pven1 Web UI
2. Go to **Datacenter → Cluster → Create Cluster**
3. Give it a name (e.g., `MMlab-Cluster`)
4. Set cluster network links:
   - **Link 0:** `10.10.6.70` (nic6)
   - **Link 1:** `10.10.7.70` (nic7)
5. Click **Create**
6. Click **Join Information** and copy the token

### 2.2 Join pven2 and pven3

1. Log into the node's Web UI
2. Go to **Datacenter → Cluster → Join Cluster**
3. Paste the join token from pven1
4. Map the local interfaces:
   - **Link 0:** local nic6 IP
   - **Link 1:** local nic7 IP
5. Enter pven1's root password and click **Join**

---

## Part 3 — Fix Repositories (all nodes)

By default Proxmox points at the enterprise repo which requires a paid subscription.
Disable it and switch to the free no-subscription repo.

```bash
# Disable enterprise repos
echo "# disabled" > /etc/apt/sources.list.d/pve-enterprise.list
echo "# disabled" > /etc/apt/sources.list.d/ceph.list 2>/dev/null || true

# Add free PVE repo
echo "deb http://download.proxmox.com/debian/pve trixie pve-no-subscription" \
  > /etc/apt/sources.list.d/pve-no-subscription.list

# Add free Ceph Squid (19.x) repo
echo "deb http://download.proxmox.com/debian/ceph-squid trixie no-subscription" \
  > /etc/apt/sources.list.d/ceph-no-subscription.list
```

---

## Part 4 — Update & Upgrade Proxmox (all nodes)

Do one node at a time. Let each node fully reboot before moving to the next.

```bash
apt update && apt upgrade
reboot
```

---

## Part 5 — Ceph Setup

### Step 1 — Install Ceph packages (all nodes)

```bash
pveceph install
```

### Step 2 — Initialize Ceph (pven1 only)

```bash
pveceph init --network 10.10.6.0/24 --cluster-network 10.10.7.0/24
```

- `--network` — public network, used for client/VM traffic (Cluster Link 0)
- `--cluster-network` — private network, used for OSD replication (Cluster Link 1)

### Step 3 — Fix ceph.conf symlink on pven2 and pven3

Proxmox expects `/etc/ceph/ceph.conf` to be a symlink to `/etc/pve/ceph.conf`
(the cluster-synced filesystem). If it was copied as a real file, replace it:

```bash
rm /etc/ceph/ceph.conf
ln -s /etc/pve/ceph.conf /etc/ceph/ceph.conf
```

Verify the config is correct on all nodes:

```bash
cat /etc/ceph/ceph.conf
```

All three nodes must show the same `fsid`.

### Step 4 — Create monitors (one per node)

```bash
# on pven1
pveceph createmon --mon-address 10.10.6.70

# on pven2
pveceph createmon --mon-address 10.10.6.71

# on pven3
pveceph createmon --mon-address 10.10.6.72
```

Verify:

```bash
ceph mon stat
# expected: 3 mons, quorum pven1,pven2,pven3
```

### Step 5 — Create managers (pven1 + pven2)

```bash
# on pven1 (active)
pveceph createmgr

# on pven2 (standby)
pveceph createmgr
```

Verify:

```bash
ceph mgr stat
# expected: available=true, active_name=pven1, num_standby=1
```

### Step 6 — Add OSDs (all nodes)

First, identify the empty second SSD on each node:

```bash
lsblk -o NAME,SIZE,TYPE,MOUNTPOINT,MODEL
```

> ⚠️ Double-check the device name — the next command **wipes the disk completely**.

If the disk already has partitions (e.g., pven2), wipe it first:

```bash
wipefs -a /dev/sdb
sgdisk --zap-all /dev/sdb
```

Add the OSD on each node:

```bash
pveceph createosd /dev/sdb
```

Verify:

```bash
ceph osd stat
# expected: 3 osds: 3 up, 3 in
```

### Step 7 — Create a storage pool (pven1 only)

```bash
pveceph createpool vm-pool --size 3 --min_size 2 --pg_autoscale_mode on
```

| Parameter | Value | Meaning |
|-----------|-------|---------|
| `--size` | 3 | 3 replicas — one per node |
| `--min_size` | 2 | stays writable if one node goes down |
| `--pg_autoscale_mode` | on | Ceph manages PG counts automatically |

Verify:

```bash
ceph osd pool ls detail
# expected: vm-pool, replicated size 3, autoscale on, application rbd
```

### Step 8 — Register as Proxmox storage backend (pven1 only)

```bash
pvesm add rbd ceph-storage --pool vm-pool --content images,rootdir
```

Verify:

```bash
pvesm status
# expected: ceph-storage active, ~1.77 TiB available
```

### Step 9 — Final health check

```bash
ceph -s
```

Expected output:

```
cluster:
  health: HEALTH_OK

services:
  mon: 3 daemons, quorum pven1,pven2,pven3
  mgr: pven1(active), standbys: pven2
  osd: 3 osds: 3 up, 3 in

data:
  pools:   2 pools, 84 pgs
  pgs:     84 active+clean
  usage:   ~99 MiB used, 5.5 TiB avail
```

---

## Part 6 — Add Synology NAS via NFS

### 6.1 Configure the Synology NAS

1. Log into **Synology DSM**
2. Go to **Control Panel → Shared Folder → Create** (e.g., `proxmox-iso`)
3. Go to **Control Panel → File Services → NFS tab** → enable NFS service (NFSv4)
4. Go back to **Shared Folder**, select your folder → **Edit → NFS Permissions → Create**

#### Recommended NFS rule settings (one rule per Proxmox node):

| Setting | Value |
|---------|-------|
| Hostname or IP | `10.131.161.70` (exact IP, not subnet) |
| Privilege | Read/Write |
| Squash | No mapping |
| Security | sys |
| Asynchronous | enabled |
| Non-privileged ports | enabled |

> ⚠️ **Security note:** Create three separate rules — one per node IP (`10.131.161.70`, `.71`, `.72`).
> Do **not** use `10.131.161.0/24` (entire subnet) as that allows any device on the network to connect.
> Do **not** use `Map all users to admin` — use `No mapping` instead.

Note the **Mount path** shown at the bottom (e.g., `/volume1/proxmox-iso`).

### 6.2 Add NFS storage in Proxmox

Go to **Datacenter → Storage → Add → NFS** and fill in:

| Field | Value |
|-------|-------|
| ID | `synology-iso` |
| Server | `10.131.161.x` (your NAS IP) |
| Export | `/volume1/proxmox-iso` |
| Content | ISO Image |

Or via CLI on pven1:

```bash
pvesm add nfs synology-iso \
  --server <NAS-IP> \
  --export /volume1/proxmox-iso \
  --content iso
```

---

## Capacity & Replication Reference

| Raw capacity | Usable capacity | Reason |
|---|---|---|
| 3 × 2TB = 6TB | ~1.77 TiB | Each byte written 3× (one per node) |

With `size=3` and `min_size=2`:
- **1 node down** → cluster stays fully operational, data safe
- **2 nodes down** → cluster goes read-only until a node recovers
- **All 3 nodes up** → full read/write, all 84 PGs active+clean

---

## Quick Reference — Key Commands

```bash
ceph -s                    # overall cluster health
ceph mon stat              # monitor quorum status
ceph mgr stat              # manager status
ceph osd stat              # OSD up/in status
ceph osd pool ls detail    # pool details
pvesm status               # Proxmox storage backends
```

---

*Guide based on actual deployment of MMlab-Cluster — pven1/pven2/pven3 — June 2026*
