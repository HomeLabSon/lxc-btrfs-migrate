# Proxmox LXC Btrfs-Migration

[English](README.md)

Skripte zur Migration von Proxmox-VE-LXC-Containern und deren Bind-Mounts auf von Proxmox verwaltete Btrfs-Subvolumes.

Das Projekt enthält außerdem Werkzeuge zur Bestandsaufnahme und Bereinigung. Die Bedienung erfolgt über ein zentrales Kommando.

## Warum sollte man migrieren?

### Root-Dateisystem

Das Root-Dateisystem eines Containers wird bereits von Proxmox verwaltet und ist Bestandteil normaler `vzdump`-Backups. Bei seiner Migration auf ein natives Btrfs-Subvolume geht es daher nicht in erster Linie darum, es überhaupt erst in Backups aufzunehmen. Der Vorteil liegt in der Nutzung des Btrfs-Storage-Backends und seiner nativen Subvolume-Funktionen: Snapshots, Copy-on-Write-Klone und Storage-Verwaltung. Proxmox kann damit direkt ein natives Storage-Objekt verwalten, statt lediglich eine RAW-Image-Datei.

[Zu den technischen Hintergründen von Btrfs, Copy-on-Write und Snapshots](#technische-hintergruende-btrfs-und-proxmox-storage).

### Bind-Mounts

Ein herkömmlicher Bind-Mount verweist auf ein gewöhnliches Verzeichnis auf dem Proxmox-Host. Proxmox verwaltet dieses Verzeichnis nicht als Storage-Volume und **nimmt dessen Inhalt nicht in `vzdump`-Backups auf**. Dafür ist ein separates Backup- und Wiederherstellungsverfahren erforderlich.

Durch die Migration auf ein von Proxmox verwaltetes Mountpoint-Volume werden die Daten Teil der Proxmox-Storage-Verwaltung. Ein solches Volume kann mit der Option `backup=1` in Container-Backups aufgenommen werden. Bei einer Wiederherstellung kann Proxmox das verwaltete Volume zusammen mit dem Container neu anlegen, statt ein manuell vorbereitetes Host-Verzeichnis vorauszusetzen.

[Zu den technischen Hintergründen verwalteter Mountpoints, Btrfs und des Backup-Verhaltens](#technische-hintergruende-btrfs-und-proxmox-storage).

## Technische Hintergründe: Btrfs und Proxmox-Storage

### Copy-on-Write (CoW)

Btrfs ist ein Copy-on-Write-Dateisystem. Werden Daten verändert, überschreibt Btrfs nicht die Blöcke, auf die ein bestehender Snapshot noch verweist. Stattdessen schreibt es die geänderten Daten in neue Blöcke und aktualisiert die Metadaten entsprechend. Unveränderte Daten können weiterhin gemeinsam genutzt werden.

Das ist die Grundlage für effiziente Snapshots und Klone: Beim Erstellen eines Snapshots werden nicht sofort sämtliche Daten kopiert. Zunächst entstehen hauptsächlich zusätzliche Metadaten und Referenzen auf bereits vorhandene Datenbereiche. Erst wenn das ursprüngliche Subvolume oder ein beschreibbarer Snapshot verändert wird, benötigt Btrfs neue Blöcke für die geänderten Daten. Dadurch können Snapshots und Klone sehr wenig zusätzlichen Speicherplatz benötigen.

CoW bedeutet allerdings nicht, dass Schreibvorgänge kostenlos sind oder der Speicherbedarf grundsätzlich nicht wächst. Geänderte Daten benötigen zusätzlichen Platz, solange Snapshots die alten Blöcke weiterhin referenzieren. Langlebige Snapshots können daher Speicherplatz belegen, der ohne sie bereits freigegeben werden könnte. Aufbewahrungsfristen und freier Speicherplatz müssen weiterhin überwacht werden.

### Btrfs-Subvolumes und Snapshots

Ein Btrfs-Subvolume ist ein eigenständig adressierbarer Dateisystembaum innerhalb eines Btrfs-Dateisystems. Es sieht beim Einhängen wie ein gewöhnliches Verzeichnis aus, kann von Btrfs aber als eigenständige Einheit verwaltet werden. Ein Snapshot ist ein weiteres Subvolume, das seine Datenbereiche zunächst mit dem Ausgangs-Subvolume gemeinsam nutzt.

Das Btrfs-Storage-Backend von Proxmox verwendet Subvolumes für Container-Storage und unterstützt Storage-Snapshot-Operationen. Proxmox kann Snapshots dadurch über seine Storage-Schicht erstellen und verwalten, statt die Containerdaten nur als nicht verwaltetes Host-Verzeichnis zu behandeln. Welche Operationen konkret verfügbar sind, hängt vom eingerichteten Storage-Typ und der Proxmox-Version ab.

### Was bedeutet das für Root-Dateisysteme?

Ein als Proxmox-verwaltetes Btrfs-Subvolume gespeichertes Root-Dateisystem ist ein natives Btrfs-Storage-Objekt. Proxmox kann für unterstützte Abläufe die Snapshot-Funktionen des Storage-Backends nutzen. Das unterscheidet sich davon, lediglich eine RAW-Image-Datei auf einem Btrfs-Dateisystem abzulegen: Das darunterliegende Dateisystem kann zwar ebenfalls CoW verwenden, Proxmox verwaltet die Datei selbst aber nicht als Container-Subvolume.

Das Root-Dateisystem bleibt in beiden Fällen Bestandteil des regulären Container-Backups. Der Nutzen der Migration ist die native Subvolume-Integration samt den zugehörigen Storage-Funktionen – nicht eine Änderung der grundsätzlichen Backup-Regel.

### Was bedeutet das für Bind-Mounts und Backups?

Proxmox unterscheidet zwischen nicht verwalteten Bind-Mounts und Storage-basierten Mountpoints:

- **Bind-Mounts** verweisen auf Host-Pfade außerhalb der Proxmox-Storage-Verwaltung. Ihre Inhalte werden nicht in Container-Backups mit `vzdump` aufgenommen.
- **Storage-basierte Mountpoints** verweisen auf Volumes, die von Proxmox angelegt und verwaltet werden. Sie können mit `backup=1` in Backups aufgenommen werden. Die Option gilt pro Mountpoint und muss ausdrücklich aktiviert sein, sofern sie nicht bereits gesetzt ist.

Beim Container-Backup-Modus `snapshot` müssen alle eingeschlossenen Volumes auf einem Storage liegen, das Snapshots unterstützt. Das Btrfs-Backend stellt diese Funktion für seine verwalteten Volumes bereit. Wird ein Mountpoint mit `backup=0` ausgeschlossen, sind seine Daten nicht Bestandteil dieses Container-Backups.

Ein Proxmox-Backup ersetzt weiterhin keine unabhängige Backup-Strategie. Sinnvolle Aufbewahrungsfristen und – falls erforderlich – eine zusätzliche Kopie außerhalb des Proxmox-Hosts oder an einem anderen Standort bleiben wichtig.

### Prüfsummen und Kompression

Btrfs speichert Prüfsummen für Daten und Metadaten. Damit lassen sich Beschädigungen erkennen. Eine automatische Reparatur (Self-Healing) setzt eine weitere gültige Datenkopie voraus, beispielsweise durch ein geeignetes redundantes Btrfs-Profil. Prüfsummen allein können Schäden erkennen, aber verlorene oder beschädigte Daten nicht rekonstruieren.

Btrfs unterstützt außerdem transparente Kompression auf Dateisystemebene, beispielsweise mit `compress=zstd`. Durch das bloße Anlegen eines Subvolumes wird Kompression nicht automatisch aktiviert; sie hängt von den Mount-Optionen und der Storage-Konfiguration ab. Wie viel Speicherplatz sich einsparen lässt, hängt von den gespeicherten Daten ab.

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
