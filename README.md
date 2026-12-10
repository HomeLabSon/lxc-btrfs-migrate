# Proxmox LXC Btrfs Migration

[Deutsch](README.de.md)

Scripts to migrate Proxmox VE LXC container root filesystems and bind mounts to Proxmox-managed Btrfs subvolumes.

The project also provides inventory and cleanup tools for managing the migration process.

## Why migrate?

### Root filesystem

The container root filesystem is already managed by Proxmox and included in normal `vzdump` backups. Migrating it to a native Btrfs subvolume is therefore not primarily about backup inclusion. It is about using the Btrfs storage backend and its native subvolume capabilities: snapshots, copy-on-write clones and storage-level management. This gives Proxmox a storage object it can handle directly instead of a raw disk image file.

[Read the technical details about Btrfs, copy-on-write and snapshots](#technical-details-btrfs-and-proxmox-storage).

### Bind mounts

A traditional bind mount points to an ordinary directory on the Proxmox host. Proxmox does not manage that directory as a storage volume, and **its contents are not included in `vzdump` backups**. They need a separate backup and restore process.

Migrating the data to a Proxmox-managed mount-point volume brings it under Proxmox storage management. Such a volume can be included in container backups by enabling `backup=1` for the mount point. During restore, Proxmox can recreate the managed volume as part of the container instead of relying on a manually prepared host directory.

[Read the technical details about managed mount points, Btrfs and backup behavior](#technical-details-btrfs-and-proxmox-storage).

## Technical details: Btrfs and Proxmox storage

### Copy-on-write (CoW)

Btrfs is a copy-on-write filesystem. When data is changed, Btrfs does not overwrite blocks that are still referenced by an existing snapshot. It writes the changed data to new blocks and updates the metadata to point to the new location. Unchanged data can continue to be shared.

This is the foundation for efficient snapshots and clones: creating a snapshot does not immediately duplicate all the data. Initially, the snapshot mainly adds metadata and references to existing extents. As either the original subvolume or a writable snapshot changes, new blocks are allocated only for the changed data. This can make snapshots and clones very space-efficient.

CoW does not mean that writes are free or that storage usage can never grow. Changed data needs additional space while snapshots still reference the old blocks. Long-lived snapshots can therefore retain blocks that would otherwise be freed. Snapshot retention and free-space monitoring remain important.

### Btrfs subvolumes and snapshots

A Btrfs subvolume is a separately addressable filesystem tree inside a Btrfs filesystem. It looks like a directory when mounted, but Btrfs can manage it as an independent unit. A snapshot is another subvolume that initially shares its data extents with the source.

Proxmox's Btrfs storage backend uses subvolumes for container storage and supports storage-level snapshot operations. This allows Proxmox to create and manage snapshots through its storage layer instead of treating the container data as an unmanaged host directory. The exact operations available depend on the configured storage type and Proxmox version.

### What this means for root filesystems

A root filesystem stored as a Proxmox-managed Btrfs subvolume is a native Btrfs storage object. Proxmox can use the storage backend's snapshot functionality for supported workflows. This is different from merely placing a RAW image file on a Btrfs filesystem: the filesystem underneath may still use CoW, but Proxmox does not manage the file itself as a container subvolume.

The root filesystem remains part of the regular container backup either way. The benefit of migration is native subvolume integration and the associated storage operations, not a change to the basic backup inclusion rule.

### What this means for bind mounts and backups

Proxmox distinguishes between unmanaged bind mounts and storage-backed mount points:

- **Bind mounts** reference host paths outside the Proxmox storage library. Their contents are not included in `vzdump` container backups.
- **Storage-backed mount points** reference volumes allocated and managed by Proxmox. They can be included in backups with `backup=1`. The option is per mount point and must be enabled deliberately when it is not already set.

For container backup mode `snapshot`, all included volumes must reside on storage that supports snapshots. The Btrfs backend provides this capability for its managed volumes. If a mount point is excluded with `backup=0`, its contents are not part of that container backup.

A Proxmox backup is still not a substitute for an independent backup strategy. Keep suitable backup retention and, where required, an additional off-node or off-site copy.

### Checksums and compression

Btrfs stores checksums for data and metadata. This helps detect corruption. Automatic repair (self-healing) requires another valid copy of the affected data, for example through a suitable redundant Btrfs profile; checksums alone can detect damage but cannot reconstruct missing or corrupted data.

Btrfs also supports transparent filesystem-level compression, for example with `compress=zstd`. Compression is not automatically enabled by simply creating a subvolume; it depends on the mount options and storage configuration. Its effectiveness depends on the data being stored.

## Features

- Inventory of LXC root filesystems and mount points
- Migration of container root filesystems to Proxmox-managed Btrfs subvolumes
- Migration of bind mounts to Proxmox-managed Btrfs subvolumes
- Separate rollback operations for root filesystems and bind mounts
- Cleanup utilities
- One central command-line interface

## Requirements

- Proxmox VE
- Btrfs storage configured in Proxmox VE
- Root privileges
- Bash
- Proxmox utilities such as `pct` and `pvesm`
- Additional utilities used by the scripts, including `rsync`, `btrfs` and `findmnt`

## Installation

Run the installer as root:

```bash
bash -c 'set -Eeuo pipefail; tmp="$(mktemp -d)"; trap '\''rm -rf -- "$tmp"'\'' EXIT; curl -fsSL "https://codeload.github.com/HomeLabSon/lxc-btrfs-migrate/tar.gz/refs/heads/main" | tar -xz --strip-components=1 -C "$tmp"; bash "$tmp/install.sh"'
```

The installer version and source branch are printed before installation. The installer downloads the current `main` branch and installs the command and its helper scripts. Re-running it updates the installed program files. Migration state files, logs, backups and container data are not changed.

## Usage

Show all available commands:

```bash
lxc-btrfs-migrate help
```

### Inventory

Show containers and mount points that still require migration or review:

```bash
lxc-btrfs-migrate inventory
```

Show the complete inventory:

```bash
lxc-btrfs-migrate inventory --all
```

The inventory is read-only.

### Root filesystem migration

Migrate a container root filesystem to a Proxmox-managed storage volume:

```bash
lxc-btrfs-migrate rootfs-migrate <VMID> <TARGET-STORAGE>
```

Example:

```bash
lxc-btrfs-migrate rootfs-migrate 119 nvme_storage
```

Rollback:

```bash
lxc-btrfs-migrate rootfs-rollback <VMID>
```

### Bind mount migration

Migrate a container mount point to a Proxmox-managed storage volume:

```bash
lxc-btrfs-migrate bindmount-migrate <VMID> <MP-ID> <TARGET-STORAGE>
```

Example:

```bash
lxc-btrfs-migrate bindmount-migrate 119 mp0 nvme_storage
```

Rollback:

```bash
lxc-btrfs-migrate bindmount-rollback <VMID> <MP-ID>
```

### Shared bind mounts

Shared host directories used by multiple containers are **not migrated automatically as a group**.

Migrate a shared directory only once:

1. Stop all containers using the shared directory.
2. Select one container for the migration.
3. Migrate the shared directory once.
4. Update the mount configuration of the other containers to reference the new Proxmox-managed volume.
5. Start and verify the containers.

Do not migrate the same source directory independently for each container. This would create separate copies and break the shared-data arrangement.

### Cleanup

Clean up a bind mount migration:

```bash
lxc-btrfs-migrate bindmount-cleanup <VMID> <MP-ID>
```

Clean up completed migrations for a container:

```bash
lxc-btrfs-migrate cleanup <VMID>
```

Cleanup permanently removes migration state and may delete obsolete volumes. Use it only after verifying the active configuration and data.

## Repository layout

```text
.
├── bin/
│   └── lxc-btrfs-migrate
├── lib/
│   ├── common.sh
│   └── lxc-btrfs-*
├── install.sh
├── README.md
├── README.de.md
└── LICENSE
```

The individual scripts in `lib/` are implementation details. Use the central command in `bin/` for normal operation.

## License

MIT License. See [LICENSE](LICENSE).
