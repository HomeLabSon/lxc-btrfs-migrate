# Technical background: Btrfs and Proxmox LXC

[Back to the English README](../README.md) · [Deutsche Version](background.de.md)

## RAW images on CoW storage

A RAW image is one large regular file that appears to the container as a block device. The guest filesystem manages its own blocks, metadata, journals and free space inside it. To the host filesystem, however, all of that is merely the content of a single file.

Btrfs uses copy-on-write by default. When file data changes, it is written to new extents and the file metadata is updated to reference them. This is useful for snapshots: the old version remains unchanged while the new version references different extents.

A RAW image combines two layers of filesystem management: the guest filesystem writes block changes to its virtual block device, while Btrfs sees writes to offsets within one large host file and applies its own CoW and extent management.

Depending on workload, extent layout, write size and snapshot use, this can cause significant disadvantages:

- **Write amplification and metadata overhead:** small, scattered guest writes can trigger additional CoW work at the host level.
- **Fragmentation:** repeated overwrites at different offsets can scatter the image's extents across the filesystem and reduce sequential I/O efficiency.
- **Snapshot-related space usage:** a snapshot can retain old extents of the RAW file even after the guest filesystem has overwritten or freed the corresponding blocks.
- **Hard-to-predict space usage:** free space inside the guest filesystem does not reliably indicate how many old extents Btrfs must retain for snapshots.

The impact depends on workload; RAW on Btrfs is not automatically slow or unusable in every case. For containers with sustained write activity, however, it is an unfavourable layering that should generally be avoided where possible.

### Why `chattr +C` is not an equivalent replacement

The NOCOW attribute can be set on a file before data is written. Disabling CoW for that file can reduce some fragmentation and write-amplification effects. However, NOCOW files do not receive regular Btrfs data checksums; compression is also unavailable and there are restrictions once a file already contains data. It is a deliberate trade-off, not a substitute for a native subvolume.

## Native Btrfs subvolumes

A Btrfs subvolume is an independent filesystem tree within a Btrfs filesystem. The container's files reside directly in this tree instead of being hidden as block contents inside one large RAW file.

Benefits:

- Btrfs manages the actual files and their extents directly.
- CoW and snapshots operate on the container's file and subvolume structure rather than on one large virtual disk file.
- Snapshots and clones can share unchanged extents and initially require little additional space.
- Proxmox's Btrfs storage backend manages container volumes as subvolumes and can apply storage operations directly to them.

CoW is not disabled. Active snapshots still retain old data extents, and workloads with heavy random writes can still cause fragmentation on native subvolumes. The benefit is that the data layout matches the way Btrfs works and the additional RAW-file layer is removed.

A container root filesystem is included in regular `vzdump` backups whether it is stored as a RAW volume or a subvolume, provided it is configured as the container rootfs. This rootfs migration is therefore not about adding rootfs data to backups for the first time; it is about native Btrfs management and avoiding the RAW-on-CoW layer.

## Bind mounts and backups

A traditional bind mount references a path on the Proxmox host. Proxmox knows the path as part of the mount configuration, but does not manage its data as a storage volume. Its contents are therefore not automatically included in the container backup and need a separate backup and restore strategy.

A storage-backed mount point references a volume allocated and managed through Proxmox storage. With `backup=1`, it can be included in the container backup. This option applies per mount point. With `backup=0`, the contents are excluded from that container backup.

The migration retains the existing option list and sets `backup=1`. This does not mean every mount-point option behaves identically on every storage: actual support depends on the Proxmox storage backend.

### Shared volumes

When a volume is referenced by multiple CT configurations, backup and lifecycle ownership must be decided deliberately. With `backup=1`, the same volume may be included in multiple CT backups. Restoring one CT does not automatically provide an application-consistent shared data set for all other CTs. The volume must not be deleted through its original owner CT while other CTs still use it.

For permanently shared data, a separately managed Btrfs subvolume outside the lifecycle of one CT volume may be a better architecture.

## Checksums and self-healing

Btrfs stores checksums for data and metadata and can therefore detect certain forms of corruption. Automatic repair requires another valid copy of the affected data, for example through a suitable redundant profile. Checksums alone cannot reconstruct damaged data.

## Compression

Btrfs supports transparent compression, for example with `compress=zstd`. It is not enabled merely by creating a subvolume; it depends on mount options and storage configuration. Savings depend on the data. Already compressed or encrypted data usually cannot be reduced much further.

## Official documentation

- [Proxmox VE – Btrfs Storage](https://pve.proxmox.com/pve-docs/chapter-pvesm.html#storage_btrfs)
- [Proxmox VE Administration Guide](https://pve.proxmox.com/pve-docs/)
- [Btrfs Documentation](https://btrfs.readthedocs.io/)
