# Proxmox LXC Btrfs-Migration

Skripts zur Migration von Proxmox-VE-LXC-Containern und deren Bind-Mounts auf von Proxmox verwaltete Btrfs-Subvolumes.

Das Projekt enthält außerdem Werkzeuge zur Bestandsaufnahme und Bereinigung.

## Funktionen

- Bestandsaufnahme von LXC-Root-Dateisystemen und Mountpoints
- Migration von Container-Root-Dateisystemen auf Proxmox-verwaltete Btrfs-Subvolumes
- Migration von Bind-Mounts auf Proxmox-verwaltete Btrfs-Subvolumes
- Separate Rollback-Skripte für Root-Dateisysteme und Bind-Mounts
- Bereinigungswerkzeuge
- Gemeinsame Hilfsfunktionen

## Voraussetzungen

- Proxmox VE
- In Proxmox eingerichteter Btrfs-Storage
- Root-Rechte
- Bash
- Proxmox-Werkzeuge wie `pct` und `pvesm`
- Weitere von den Skripten verwendete Werkzeuge, darunter `rsync`, `btrfs` und `findmnt`

## Installation

Die Skripte und das Hilfsverzeichnis werden unter `/usr/local/sbin` installiert:

```bash
install -d /usr/local/sbin/lxc-btrfs-migrate

install -m 0755 lxc-btrfs-* /usr/local/sbin/
install -m 0644 lxc-btrfs-migrate/common.sh \
    /usr/local/sbin/lxc-btrfs-migrate/common.sh
```

Die ausführbaren Skripte erwarten die gemeinsame Hilfsdatei unter:

`/usr/local/sbin/lxc-btrfs-migrate/common.sh`

## Bestandsaufnahme

Zeigt Container und Mountpoints, bei denen noch eine Migration oder Prüfung offen ist:

```bash
lxc-btrfs-inventory
```

Zeigt die vollständige Bestandsaufnahme:

```bash
lxc-btrfs-inventory --all
```

Hilfe anzeigen:

```bash
lxc-btrfs-inventory --help
```

Das Inventory-Skript arbeitet ausschließlich lesend und verändert das System nicht.

## Root-Dateisystem migrieren

Migration des Root-Dateisystems eines Containers auf einen von Proxmox verwalteten Storage:

```bash
lxc-btrfs-rootfs-migrate <VMID> <ZIEL-STORAGE>
```

Beispiel:

```bash
lxc-btrfs-rootfs-migrate 119 nvme_storage
```

Rollback:

```bash
lxc-btrfs-rootfs-rollback <VMID>
```

Beispiel:

```bash
lxc-btrfs-rootfs-rollback 119
```

## Bind-Mount migrieren

Migration eines Container-Mountpoints auf einen von Proxmox verwalteten Storage:

```bash
lxc-btrfs-bindmount-migrate <VMID> <MP-ID> <ZIEL-STORAGE>
```

Beispiel:

```bash
lxc-btrfs-bindmount-migrate 119 mp0 nvme_storage
```

Rollback:

```bash
lxc-btrfs-bindmount-rollback <VMID> <MP-ID>
```

Beispiel:

```bash
lxc-btrfs-bindmount-rollback 119 mp0
```

Das Cleanup-Skript für Bind-Mounts erwartet Container-ID und Mountpoint-ID:

```bash
lxc-btrfs-bindmount-cleanup <VMID> <MP-ID>
```

## Gemeinsame Bind-Mounts

Host-Verzeichnisse, die von mehreren Containern gemeinsam verwendet werden, werden **nicht automatisch als Gruppe migriert**.

Ein gemeinsam genutztes Verzeichnis darf nur einmal migriert werden:

1. Alle Container stoppen, die das Verzeichnis verwenden.
2. Einen Container für die Migration auswählen.
3. Das gemeinsame Verzeichnis genau einmal migrieren.
4. Die Mount-Konfigurationen der übrigen Container auf das neue, von Proxmox verwaltete Volume umstellen.
5. Container starten und Funktion prüfen.

Das gleiche Quellverzeichnis darf nicht für jeden Container separat migriert werden. Andernfalls entstehen getrennte Datenkopien und die gemeinsame Nutzung geht verloren.

## Bereinigung

Das Projekt enthält Bereinigungswerkzeuge:

```bash
lxc-btrfs-cleanup <VMID>
```

Für Bind-Mounts:

```bash
lxc-btrfs-bindmount-cleanup <VMID> <MP-ID>
```

Cleanup nur im dafür vorgesehenen Zustand einer abgeschlossenen Migration ausführen. Vor dem Aufruf das jeweilige Skriptverhalten prüfen.

## Skripte im Überblick

| Skript | Funktion |
|---|---|
| `lxc-btrfs-inventory` | Lesende Bestandsaufnahme |
| `lxc-btrfs-rootfs-migrate` | Migration des Root-Dateisystems |
| `lxc-btrfs-rootfs-rollback` | Rollback des Root-Dateisystems |
| `lxc-btrfs-bindmount-migrate` | Migration eines Bind-Mounts |
| `lxc-btrfs-bindmount-rollback` | Rollback eines Bind-Mounts |
| `lxc-btrfs-bindmount-cleanup` | Bereinigung eines Bind-Mounts |
| `lxc-btrfs-cleanup` | Container-Bereinigung |
| `lxc-btrfs-migrate/common.sh` | Gemeinsame Hilfsfunktionen |

## Hinweise

- Das Inventory-Skript verändert das System nicht.
- Migrations- und Rollback-Skripte benötigen Root-Rechte.
- Gemeinsam genutzte Bind-Mounts müssen manuell koordiniert werden.
- Vor einer Bereinigung die Container-Konfiguration und die Daten prüfen.

## Lizenz

MIT License. Siehe [LICENSE](LICENSE).
