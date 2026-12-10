# Proxmox LXC Btrfs Migration

Scripts to migrate Proxmox VE LXC container root filesystems and bind mounts to Proxmox-managed Btrfs subvolumes.

The project also provides inventory and cleanup tools for managing the migration process.

## Features

- Inventory of LXC root filesystems and mount points
- Migration of container root filesystems to Proxmox-managed Btrfs subvolumes
- Migration of bind mounts to Proxmox-managed Btrfs subvolumes
- Separate rollback scripts for root filesystems and bind mounts
- Cleanup utilities
- Shared helper functions

## Requirements

- Proxmox VE
- Btrfs storage configured in Proxmox VE
- Root privileges
- Bash
- Proxmox utilities such as `pct` and `pvesm`
- Additional utilities used by the scripts, including `rsync`, `btrfs` and `findmnt`

## Installation

Install the scripts and helper directory under `/usr/local/sbin`:

```bash
install -d /usr/local/sbin/lxc-btrfs-migrate

install -m 0755 lxc-btrfs-* /usr/local/sbin/
install -m 0644 lxc-btrfs-migrate/common.sh \
    /usr/local/sbin/lxc-btrfs-migrate/common.sh
```

The executable scripts expect the shared helper at:

`/usr/local/sbin/lxc-btrfs-migrate/common.sh`

## Inventory

Show containers and mount points that still require migration or review:

```bash
lxc-btrfs-inventory
```

Show the complete inventory:

```bash
lxc-btrfs-inventory --all
```

Show help:

```bash
lxc-btrfs-inventory --help
```

The inventory is read-only.

## Root filesystem migration

Migrate a container root filesystem to a Proxmox-managed storage volume:

```bash
lxc-btrfs-rootfs-migrate <VMID> <TARGET-STORAGE>
```

Example:

```bash
lxc-btrfs-rootfs-migrate 119 nvme_storage
```

Rollback:

```bash
lxc-btrfs-rootfs-rollback <VMID>
```

Example:

```bash
lxc-btrfs-rootfs-rollback 119
```

## Bind mount migration

Migrate a container mount point to a Proxmox-managed storage volume:

```bash
lxc-btrfs-bindmount-migrate <VMID> <MP-ID> <TARGET-STORAGE>
```

Example:

```bash
lxc-btrfs-bindmount-migrate 119 mp0 nvme_storage
```

Rollback:

```bash
lxc-btrfs-bindmount-rollback <VMID> <MP-ID>
```

Example:

```bash
lxc-btrfs-bindmount-rollback 119 mp0
```

The bind mount cleanup utility accepts a container ID and mount point ID:

```bash
lxc-btrfs-bindmount-cleanup <VMID> <MP-ID>
```

## Shared bind mounts

Shared host directories used by multiple containers are **not migrated automatically as a group**.

Migrate a shared directory only once:

1. Stop all containers using the shared directory.
2. Select one container for the migration.
3. Migrate the shared directory once.
4. Update the mount configuration of the other containers to reference the new Proxmox-managed volume.
5. Start and verify the containers.

Do not migrate the same source directory independently for each container. This would create separate copies and break the shared-data arrangement.

## Cleanup

The project includes cleanup utilities:

```bash
lxc-btrfs-cleanup <VMID>
```

For bind mounts:

```bash
lxc-btrfs-bindmount-cleanup <VMID> <MP-ID>
```

Use cleanup only in the appropriate state of a completed migration. Check the script behavior before running it.

## Scripts

| Script | Purpose |
|---|---|
| `lxc-btrfs-inventory` | Read-only inventory |
| `lxc-btrfs-rootfs-migrate` | Root filesystem migration |
| `lxc-btrfs-rootfs-rollback` | Root filesystem rollback |
| `lxc-btrfs-bindmount-migrate` | Bind mount migration |
| `lxc-btrfs-bindmount-rollback` | Bind mount rollback |
| `lxc-btrfs-bindmount-cleanup` | Bind mount cleanup |
| `lxc-btrfs-cleanup` | Container cleanup |
| `lxc-btrfs-migrate/common.sh` | Shared helper functions |

## Notes

- The inventory script does not modify the system.
- Migration and rollback scripts require root privileges.
- Shared bind mounts require manual coordination.
- Always verify the resulting container configuration and data before cleanup.

## License

MIT License. See [LICENSE](LICENSE).
