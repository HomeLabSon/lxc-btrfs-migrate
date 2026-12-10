# Proxmox LXC Btrfs Migration

[Deutsch](README.de.md)

Scripts to migrate Proxmox VE LXC container root filesystems and bind mounts to Proxmox-managed Btrfs subvolumes.

## Table of contents

- [Why migrate?](#why-migrate)
  - [Root filesystem](#root-filesystem)
  - [Bind mounts](#bind-mounts)
- [Requirements and project status](#requirements-and-project-status)
- [Preparation](#preparation)
- [Installation](#installation)
- [Usage](#usage)
- [Migration process and rollback](#migration-process-and-rollback)
- [Shared bind mounts](#shared-bind-mounts)
- [State, logs and cleanup](#state-logs-and-cleanup)
- [Limitations](#limitations-and-known-constraints)
- [Uninstallation](#uninstallation)
- [Technical background](#technical-background)

## Why migrate?

### Root filesystem

A RAW image on Btrfs is a poor combination: the guest filesystem writes blocks inside one large file, while Btrfs manages that file with copy-on-write (CoW). Overwritten regions require new extents, and snapshots can keep old extents alive. Depending on the write pattern, this can cause **write amplification, severe fragmentation and unexpected space consumption**. For containers with sustained write activity, this is a significant drawback.

A native Btrfs subvolume removes the extra RAW-file layer. Container files live directly on Btrfs, and Proxmox can manage the subvolume through its storage backend. The root filesystem is already included in normal `vzdump` backups; the reason for this migration is to avoid the unfavourable RAW-on-CoW combination and use native Btrfs integration.

[Detailed explanation: RAW images on CoW storage and native subvolumes](docs/background.en.md#raw-images-on-cow-storage).

### Bind mounts

A traditional bind mount points to an ordinary directory on the Proxmox host. Proxmox does not manage that path as a volume, so its contents are **not automatically included in container `vzdump` backups**. Backup and restore must be handled separately.

A Proxmox-managed mount-point volume can instead be included in the container backup with `backup=1` and restored as a managed volume.

[Detailed explanation: mount points, backup behaviour and Btrfs](docs/background.en.md#bind-mounts-and-backups).

## Requirements and project status

- Proxmox VE with a configured Btrfs storage of type `btrfs`.
- Root privileges and Proxmox tools `pct` and `pvesm`.
- `bash`, `rsync`, `btrfs-progs`, `findmnt`; inventory also uses `pveversion`.
- Target storage must support container volumes and be available on the node running the container.

**Project status:** Practically tested with Proxmox VE 9.3.1 on test containers. This does not imply full compatibility with every PVE version or storage configuration. Proxmox's official documentation labels Btrfs integration a *technology preview*. Check the current [Proxmox Btrfs documentation](https://pve.proxmox.com/pve-docs/chapter-pvesm.html#storage_btrfs) before production use.

## Preparation

1. Create a current, tested backup of the container and affected data.
2. Ensure the target storage has enough free space for a complete additional copy. Source and target coexist during migration.
3. Review the container configuration and mount points, especially shared paths, nested mounts and unprivileged containers.
4. In a cluster, ensure the storage is available on the node running the container. This Btrfs storage is not a replacement for cluster-wide replication or shared storage.

There is no general `--dry-run` mode. Inventory is read-only.

## Installation

Run the installer as root:

```bash
bash -c 'set -Eeuo pipefail; tmp="$(mktemp -d)"; trap '\''rm -rf -- "$tmp"'\'' EXIT; curl -fsSL "https://codeload.github.com/HomeLabSon/lxc-btrfs-migrate/tar.gz/refs/heads/main" | tar -xz --strip-components=1 -C "$tmp"; bash "$tmp/install.sh"'
```

The installer downloads the current `main` branch. For reproducible installations, use a verified release tag once one is published. The installer updates program files; migration state, logs and container data are left unchanged.

## Usage

Show all commands:

```bash
lxc-btrfs-migrate help
```

### Inventory

```bash
lxc-btrfs-migrate inventory
lxc-btrfs-migrate inventory --all
```

Without `--all`, only open or review-required entries are shown. Inventory does not modify configurations or volumes.

### Root filesystem migration

The container must be **stopped**:

```bash
lxc-btrfs-migrate rootfs-migrate <VMID> <TARGET-STORAGE>
lxc-btrfs-migrate rootfs-migrate 119 nvme_storage
```

Rollback:

```bash
lxc-btrfs-migrate rootfs-rollback <VMID>
```

### Bind mount migration

The container must initially be **running** so the mount point can be detected. The script then stops it for copying and switching:

```bash
lxc-btrfs-migrate bindmount-migrate <VMID> <MP-ID> <TARGET-STORAGE>
lxc-btrfs-migrate bindmount-migrate 119 mp0 nvme_storage
```

Rollback:

```bash
lxc-btrfs-migrate bindmount-rollback <VMID> <MP-ID>
```

## Migration process and rollback

- The target is created as a Proxmox-managed subvolume using `pvesm alloc --format subvol`.
- Data is copied with `rsync -aHAX --numeric-ids`, then source and target are compared using checksums via `rsync -aHAXnci --numeric-ids`.
- No sparse option is used. Temporary space can be on the order of the source data actually occupied; allow additional headroom for CoW/snapshot overhead.
- The rootfs container must already be stopped before migration starts. For bind mounts, the container is stopped before copying. Downtime includes copying, checksum verification, configuration switching and startup; duration depends on data size and storage performance.
- Original data is retained after a successful switch. The CT configuration is also saved under `/root/<VMID>.conf.before-...`.
- Rollback switches the configuration back to the original source. The new volume is initially retained.
- Cleanup deletes the inactive volume, state file and log only after inspection and explicit confirmation. Script rollback is no longer possible after cleanup.

## Shared bind mounts

Shared host paths are not migrated as a group. The script operates on one CT and one mount ID:

1. Stop every container using the path.
2. Migrate the path exactly once.
3. Manually update the other containers' mount configurations to reference the same new volume.
4. Decide backup and restore ownership before cleanup or deleting any container.

**Warning:** The new volume is allocated in the context of the CT used for migration. Multiple CT configurations can then reference the same volume. It may consequently appear in multiple container backups if `backup=1` is set on each reference. Do not delete the original owner CT or free its volume while other CTs depend on it. For permanently shared data, a deliberately managed Btrfs subvolume outside the CT-volume lifecycle may be more appropriate.

## State, logs and cleanup

State files and logs are stored under:

```text
/var/backup/lxc-migration/<VMID>-rootfs.conf
/var/backup/lxc-migration/<VMID>-rootfs.log
/var/backup/lxc-migration/<VMID>-<MP-ID>.conf
/var/backup/lxc-migration/<VMID>-<MP-ID>.log
```

State files are created with mode `0600`. Configuration backups are stored under `/root/`.

Clean up one bind mount migration:

```bash
lxc-btrfs-migrate bindmount-cleanup <VMID> <MP-ID>
```

Inspect and clean up all completed migrations for a CT:

```bash
lxc-btrfs-migrate cleanup <VMID>
```

Cleanup checks references in CT configurations and requires the word `LOESCHEN`. It permanently deletes inactive volumes and related state/log files. Ensure no external dependencies or snapshots still require the data.

## Limitations and known constraints

- **Unprivileged containers / UID-GID:** Data is copied using numeric IDs without mapping logic. Existing numeric ownership on the host source is preserved. For idmap configurations or non-standard UID/GID mappings, explicitly verify ownership before and after migration.
- **Mount-point options:** The existing option list is retained, and `backup=1` is set or enforced. The script does not interpret each option or validate compatibility with the target storage.
- **Nested mounts:** Nested mounts below the source path are not detected separately. Check before migration; rsync may otherwise copy their visible contents.
- **Snapshots:** Existing CT snapshots are not specifically detected or handled. Manually check snapshot dependencies before migration, rollback and cleanup.
- **Cluster / HA / replication:** The target is a local Btrfs storage volume. These scripts do not configure HA failover to another node or Proxmox replication. Do not migrate to storage unavailable on the target node.
- **Quota / size:** The target subvolume is allocated with size `0`. An existing `size=` mount-point option is retained as configuration text, but the script does not configure or verify a Btrfs quota for it.
- **Dry run:** There is no migration dry-run. Only `inventory` is read-only.

## Troubleshooting and interrupted runs

Inventory reports each container rootfs and mount point with statuses such as `OPEN_RAW`, `HOST_BTRFS_DIR`, `HOST_BTRFS_SUBVOL`, `EXTERNAL` or `UNKNOWN`. Example (illustrative):

```text
CTID  NAME       OBJECT  SOURCE                         STATUS
101   app        ROOTFS  local-lvm:                     OPEN_RAW
101   app        mp0     /srv/app-data                  HOST_BTRFS_DIR
102   database   ROOTFS  fast-btrfs:102/vm-102-disk-0   OK
```

Typical checks:

- **Target storage unavailable:** check the storage ID, activation and node assignment with `pvesm status`.
- **Target volume cannot be allocated:** check free space and storage configuration.
- **rsync or checksum verification fails:** do not clean up either copy; inspect the log and compare the data.
- **CT does not start after switching:** roll back to the original source and inspect the CT configuration.
- **Rollback reports a missing target reference:** the process may have been interrupted before the target volume was fully allocated or recorded. Manually reconcile the configuration, state file and actual volumes.

There is no automatic resume function. After an interruption, do not blindly rerun the migration command: first inspect the CT status, active configuration, state file, log, and source/target volumes. A new run could allocate another target volume or make a partially switched state harder to recover.

## Uninstallation

There is currently no uninstall command. Installation consists of `/usr/local/sbin/lxc-btrfs-migrate` and helpers under `/usr/local/lib/lxc-btrfs-migrate/`. After all migrations are complete and required state information has been saved, these program files can be removed manually. Migrated volumes and container data are not deleted.

## Technical background

- [Deutsch: Btrfs-CoW, RAW-Images, Subvolumes und Backup-Verhalten](docs/background.de.md)
- [English: Btrfs CoW, RAW images, subvolumes and backup behaviour](docs/background.en.md)

## License

MIT License. See [LICENSE](LICENSE).
