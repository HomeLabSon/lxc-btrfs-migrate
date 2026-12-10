# Proxmox LXC Btrfs Migration

[Deutsch](README.de.md)

Scripts to migrate Proxmox VE LXC container root filesystems and bind mounts to Proxmox-managed Btrfs subvolumes.

The project also provides inventory and cleanup tools for managing the migration process.

## Why migrate?

LXC containers often use bind mounts to access data stored in directories on the Proxmox host. These paths are configured in the container, but they remain ordinary host directories outside Proxmox-managed storage.

This matters most for backups and restores:

- **Ordinary bind mounts are not included in vzdump backups.** Their contents need a separate backup and restore procedure.
- **Proxmox-managed mount-point volumes can be included in vzdump/PBS backups** by enabling the `backup=1` option for the mount point.
- **Restores become easier to manage.** Proxmox knows the volume and can recreate it as part of the container restore instead of relying on manually prepared host directories.
- **Btrfs subvolumes provide native Btrfs capabilities**, such as space-efficient copy-on-write storage and subvolume snapshots, where supported by the configured Proxmox storage and workflow.

The goal of this project is to move container data from unmanaged host paths to Proxmox-managed Btrfs subvolumes. This brings the data under Proxmox storage management and makes it possible to include eligible mount points in the regular vzdump/PBS backup workflow.

The root filesystem is already part of a normal container backup. Migrating it to a managed Btrfs subvolume is about using the native subvolume format and Btrfs capabilities, not about making the root filesystem visible to vzdump for the first time.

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
