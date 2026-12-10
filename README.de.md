# Proxmox LXC Btrfs-Migration

[English](README.md)

Skripte zur Migration von Proxmox-VE-LXC-Containern und deren Bind-Mounts auf von Proxmox verwaltete Btrfs-Subvolumes.

Das Projekt enthält außerdem Werkzeuge zur Bestandsaufnahme und Bereinigung. Die Bedienung erfolgt über ein zentrales Kommando.

## Warum sollte man migrieren?

LXC-Container verwenden häufig Bind-Mounts, um auf Daten in Verzeichnissen des Proxmox-Hosts zuzugreifen. Diese Pfade sind zwar im Container konfiguriert, bleiben aber gewöhnliche Host-Verzeichnisse außerhalb des von Proxmox verwalteten Storages.

Das ist insbesondere bei Backups und Wiederherstellungen relevant:

- **Normale Bind-Mounts werden nicht in vzdump-Backups aufgenommen.** Für ihre Inhalte ist ein separates Backup- und Wiederherstellungsverfahren erforderlich.
- **Von Proxmox verwaltete Mountpoint-Volumes können in vzdump-/PBS-Backups aufgenommen werden.** Dazu muss für den jeweiligen Mountpoint die Option `backup=1` aktiviert sein.
- **Wiederherstellungen werden einfacher.** Proxmox kennt das Volume und kann es im Rahmen der Container-Wiederherstellung neu anlegen. Manuell vorbereitete Host-Verzeichnisse sind dafür nicht mehr erforderlich.
- **Btrfs-Subvolumes bieten native Btrfs-Funktionen**, beispielsweise platzsparendes Copy-on-Write und Subvolume-Snapshots, soweit diese vom eingerichteten Proxmox-Storage und dem jeweiligen Ablauf unterstützt werden.

Ziel dieses Projekts ist es, Containerdaten aus nicht von Proxmox verwalteten Host-Pfaden in Proxmox-verwaltete Btrfs-Subvolumes zu überführen. Damit unterliegen die Daten der Proxmox-Storage-Verwaltung und geeignete Mountpoints können in den regulären vzdump-/PBS-Backup-Ablauf aufgenommen werden.

Das Root-Dateisystem eines Containers ist bereits Bestandteil eines normalen Container-Backups. Seine Migration auf ein verwaltetes Btrfs-Subvolume dient daher der Nutzung des nativen Subvolume-Formats und der Btrfs-Funktionen – nicht dazu, das Root-Dateisystem erstmals für vzdump verfügbar zu machen.

## Funktionen

- Bestandsaufnahme von LXC-Root-Dateisystemen und Mountpoints
- Migration von Container-Root-Dateisystemen auf Proxmox-verwaltete Btrfs-Subvolumes
- Migration von Bind-Mounts auf Proxmox-verwaltete Btrfs-Subvolumes
- Separate Rollback-Funktionen für Root-Dateisysteme und Bind-Mounts
- Bereinigungswerkzeuge
- Zentrales Kommandozeilenprogramm

## Voraussetzungen

- Proxmox VE
- In Proxmox eingerichteter Btrfs-Storage
- Root-Rechte
- Bash
- Proxmox-Werkzeuge wie `pct` und `pvesm`
- Weitere verwendete Werkzeuge, darunter `rsync`, `btrfs` und `findmnt`

## Installation

Installer als root ausführen:

```bash
bash -c 'set -Eeuo pipefail; tmp="$(mktemp -d)"; trap '\''rm -rf -- "$tmp"'\'' EXIT; curl -fsSL "https://codeload.github.com/HomeLabSon/lxc-btrfs-migrate/tar.gz/refs/heads/main" | tar -xz --strip-components=1 -C "$tmp"; bash "$tmp/install.sh"'
```

Der Installer gibt seine Versionsnummer sowie Repository und Branch direkt beim Start aus. Er lädt den aktuellen Stand des Branches `main` herunter und installiert das zentrale Kommando samt Hilfsprogrammen. Ein erneuter Aufruf aktualisiert die Programmdateien. Migrationszustände, Protokolle, Backups und Containerdaten werden nicht verändert.

## Verwendung

Alle verfügbaren Befehle anzeigen:

```bash
lxc-btrfs-migrate help
```

### Bestandsaufnahme

Container und Mountpoints anzeigen, bei denen eine Migration oder Prüfung offen ist:

```bash
lxc-btrfs-migrate inventory
```

Vollständige Bestandsaufnahme:

```bash
lxc-btrfs-migrate inventory --all
```

Das Inventory arbeitet ausschließlich lesend.

### Root-Dateisystem migrieren

```bash
lxc-btrfs-migrate rootfs-migrate <VMID> <ZIEL-STORAGE>
```

Beispiel:

```bash
lxc-btrfs-migrate rootfs-migrate 119 nvme_storage
```

Rollback:

```bash
lxc-btrfs-migrate rootfs-rollback <VMID>
```

### Bind-Mount migrieren

```bash
lxc-btrfs-migrate bindmount-migrate <VMID> <MP-ID> <ZIEL-STORAGE>
```

Beispiel:

```bash
lxc-btrfs-migrate bindmount-migrate 119 mp0 nvme_storage
```

Rollback:

```bash
lxc-btrfs-migrate bindmount-rollback <VMID> <MP-ID>
```

### Gemeinsame Bind-Mounts

Host-Verzeichnisse, die von mehreren Containern gemeinsam verwendet werden, werden **nicht automatisch als Gruppe migriert**.

Ein gemeinsam genutztes Verzeichnis darf nur einmal migriert werden:

1. Alle Container stoppen, die das Verzeichnis verwenden.
2. Einen Container für die Migration auswählen.
3. Das gemeinsame Verzeichnis genau einmal migrieren.
4. Die Mount-Konfigurationen der übrigen Container auf das neue, von Proxmox verwaltete Volume umstellen.
5. Container starten und Funktion prüfen.

Das gleiche Quellverzeichnis darf nicht für jeden Container separat migriert werden. Andernfalls entstehen getrennte Datenkopien und die gemeinsame Nutzung geht verloren.

### Bereinigung

Bind-Mount-Migration bereinigen:

```bash
lxc-btrfs-migrate bindmount-cleanup <VMID> <MP-ID>
```

Abgeschlossene Migrationen eines Containers bereinigen:

```bash
lxc-btrfs-migrate cleanup <VMID>
```

Cleanup entfernt endgültig Migrationszustände und kann nicht mehr benötigte Volumes löschen. Erst nach Prüfung der aktiven Konfiguration und Daten ausführen.

## Repository-Struktur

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

Die einzelnen Skripte in `lib/` sind interne Implementierungsdetails. Für die normale Bedienung das zentrale Kommando in `bin/` verwenden.

## Lizenz

MIT License. Siehe [LICENSE](LICENSE).
