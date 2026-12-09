# Release notes – v0.0.28

**Proxmox VE Plugin for HPE Nimble Storage (iSCSI)**

This plugin adds HPE Nimble Storage as a custom storage backend in Proxmox VE. It uses the Nimble REST API to create and manage volumes and presents them as VM disks (and LXC root volumes) over iSCSI, with optional multipath.

---

## What is new in v0.0.28

### Selectable default performance policy ([#14](https://github.com/brngates98/pve-nimble-plugin/issues/14))

New optional storage setting **`nimble_performance_policy`**:

- Set the Nimble performance policy **name** used for newly created volumes (`GET performance_policies?name=` → `perfpolicy_id` on `POST volumes`).
- Leave unset to keep the array **Default** policy.
- If the named policy does not exist on the array, volume creation **fails** (same posture as `nimble_folder`).
- **Clones inherit** the source volume’s policy (not re-applied from storage config).
- Exposed in the Add/Edit UI (main pane) on pre-9.3 via `NimbleEdit.js`, and via APIVER 17+ native dialog field titles.

Example:

```bash
pvesm set <storage_id> --nimble_performance_policy 'SQL Server'
```

### Storage API claim through APIVER 18 (hosts still on 17 today)

- `$tested_apiver` is now **18**. `api()` still returns the **host** APIVER when it is lower (e.g. packaged **17**), so current PVE 9 keeps working without the older-API warning and never claims ahead of the host (which would refuse to load the plugin).
- APIVER **18** is documented on pve-devel (nested `iso`/`vztmpl`/`snippets` dirs, `max-scan-depth`, parse helper moves). Those changes do **not** apply to this raw-block plugin; the bump is so hosts that ship APIVER 18 do not warn.
- Packaged `libpve-storage-perl` through **9.1.26** remains **APIVER 17 / APIAGE 8**.

### Offline regression coverage

Unit tests added/extended for:

- Performance policy lookup + create body / missing-policy errors
- Volume-collection attach on create (and warn-when-missing)
- `vm-state` parse + path resolve activate-on-miss (RAM snapshot path)
- `rootdir` / `ct-vol` content advertising and CT/VM disk naming

Live sync-rep collections, RAM snapshots with memory enabled, and LXC rootdir on a real array remain recommended operator validation.

---

## Highlights

| Area | Change |
|------|--------|
| Performance policy | `nimble_performance_policy` → `perfpolicy_id` on create (#14) |
| APIVER | Claims through **18**; packaged hosts still report **17** |
| Tests | Policy, volcoll, vm-state path, rootdir content coverage |

---

## Upgrading

- Drop-in upgrade: `apt update && apt upgrade libpve-storage-nimble-perl` (or install the `.deb` from Assets).
- On a cluster, install on **every node**. postinst restarts `pvedaemon`, `pvestatd`, `pveproxy`, `pvescheduler`.
- No `storage.cfg` changes required unless you want a non-default performance policy.
- Optional: `pvesm set <id> --nimble_performance_policy '<Policy Name>'`.

---

## Requirements

- **Proxmox VE** 8.2+ (Debian bookworm) or 9.x (Debian trixie)
- **HPE Nimble** / **Alletra 5000/6000** with REST API enabled (default port 5392)
- **iSCSI** initiator on each node (`open-iscsi`) with IQN in `/etc/iscsi/initiatorname.iscsi`
- (Optional) `nimble_initiator_group`; otherwise the plugin creates `pve-<nodename>` per node
- **`san-multipath`:** PVE 9.3+ host with cluster multipath helpers (`PVE::Multipath::Config`)

---

## Configuration

```bash
pvesm add nimble <storage_id> --nimble_address https://<nimble> \
  --username <user> --password '<password>' --content images,rootdir
```

Optional performance policy for new disks:

```bash
pvesm set <storage_id> --nimble_performance_policy 'SQL Server'
```

See the [README](https://github.com/brngates98/pve-nimble-plugin#configuration) for all options.

---

## Installation

- **APT – PVE 8 (bookworm):** `deb [...] https://brngates98.github.io/pve-nimble-plugin bookworm main`
- **APT – PVE 9 (trixie):** `deb [...] https://brngates98.github.io/pve-nimble-plugin trixie main`
- **Scripted install:** [README – scripted install](https://github.com/brngates98/pve-nimble-plugin#installation)
- **Manual:** Download `libpve-storage-nimble-perl_0.0.28-1_all.deb` from Assets and run `apt install ./…deb` or `dpkg -i`.

**Important:** On a cluster, install the plugin on every node.

---

## Documentation

| Document | Description |
|----------|-------------|
| [README](https://github.com/brngates98/pve-nimble-plugin#readme) | Install, config, troubleshooting |
| [docs/GUI_ADD_EDIT_STORAGE.md](https://github.com/brngates98/pve-nimble-plugin/blob/main/docs/GUI_ADD_EDIT_STORAGE.md) | Native 9.3 dialog vs NimbleEdit |
| [docs/API_VALIDATION.md](https://github.com/brngates98/pve-nimble-plugin/blob/main/docs/API_VALIDATION.md) | Plugin ↔ Nimble REST validation |
| [docs/NIMBLE_API_REFERENCE.md](https://github.com/brngates98/pve-nimble-plugin/blob/main/docs/NIMBLE_API_REFERENCE.md) | In-repo HPE REST API extract |
| [docs/AI_PROJECT_CONTEXT.md](https://github.com/brngates98/pve-nimble-plugin/blob/main/docs/AI_PROJECT_CONTEXT.md) | Maintainer / AI context |

---

## Package

- **Name:** `libpve-storage-nimble-perl`
- **Version:** 0.0.28-1
- **Install path:** `NimbleStoragePlugin.pm` → `/usr/share/perl5/PVE/Storage/Custom/`
- **Maintainer scripts:** postinst try-restarts `pvedaemon`, `pvestatd`, `pveproxy`, `pvescheduler`; may update Multipath Overrides; postrm does the same on remove/purge.

---

## Contributors and quality

- **CI:** Unit tests (APIVER 17/18 claim, performance policy, volcoll/path/rootdir, isolate / san-multipath / session fast paths), plugin syntax (bookworm + trixie) must pass before the release deb build.
- Docker co-install verify resolves `nimble_*` via `get_property_schema` when `isolate-properties` is on (APIVER 17 / PVE 9.3 trixie).
- Closes [#14](https://github.com/brngates98/pve-nimble-plugin/issues/14). Discussion [#11](https://github.com/brngates98/pve-nimble-plugin/discussions/11) start delays confirmed fixed on v0.0.27.
