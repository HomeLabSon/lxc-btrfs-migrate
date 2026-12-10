# Proxmox LXC Btrfs-Migration

[English](README.md)

Skripte zur Migration von Proxmox-VE-LXC-Containern und deren Bind-Mounts auf von Proxmox verwaltete Btrfs-Subvolumes.

## Inhaltsverzeichnis

- [Warum migrieren?](#warum-migrieren)
  - [Root-Dateisystem](#root-dateisystem)
  - [Bind-Mounts](#bind-mounts)
- [Voraussetzungen und Projektstatus](#voraussetzungen-und-projektstatus)
- [Vorbereitung](#vorbereitung)
- [Installation](#installation)
- [Verwendung](#verwendung)
- [Migrationsablauf und Rollback](#migrationsablauf-und-rollback)
- [Gemeinsam genutzte Bind-Mounts](#gemeinsam-genutzte-bind-mounts)
- [Zustände, Logs und Bereinigung](#zustände-logs-und-bereinigung)
- [Grenzen und bekannte Einschränkungen](#grenzen-und-bekannte-einschränkungen)
- [Deinstallation](#deinstallation)
- [Technische Hintergründe](#technische-hintergründe)

## Warum migrieren?

### Root-Dateisystem

Ein RAW-Image auf Btrfs ist eine problematische Kombination: Das Gast-Dateisystem schreibt Blöcke innerhalb einer einzigen großen Datei, während Btrfs diese Datei selbst mit Copy-on-Write (CoW) verwaltet. Bei überschriebenen Bereichen müssen neue Extents angelegt werden; Snapshots können die alten Extents weiter festhalten. Je nach Schreibmuster führt das zu **Schreibverstärkung, starker Fragmentierung und unerwartetem Speicherverbrauch**. Das ist gerade bei dauerhaft schreibenden Containern ein erheblicher Nachteil.

Ein natives Btrfs-Subvolume beseitigt die zusätzliche RAW-Dateischicht. Die Containerdateien liegen direkt auf Btrfs und Proxmox kann das Subvolume über sein Storage-Backend verwalten. Das Rootfs wird auch vorher regulär von `vzdump` gesichert – der Grund für diese Migration ist, die ungünstige RAW-auf-CoW-Kombination zu vermeiden und die nativen Btrfs-Funktionen zu nutzen.

[Ausführliche Erklärung: RAW-Images auf CoW-Storage und native Subvolumes](docs/background.de.md#raw-images-auf-cow-storage).

### Bind-Mounts

Ein klassischer Bind-Mount zeigt auf ein gewöhnliches Verzeichnis des Proxmox-Hosts. Proxmox verwaltet diesen Pfad nicht als Volume; sein Inhalt wird **nicht automatisch in das Container-Backup mit `vzdump` aufgenommen**. Backup und Restore müssen dafür separat organisiert werden.

Ein Proxmox-verwaltetes Mountpoint-Volume kann dagegen mit `backup=1` in das Container-Backup aufgenommen und beim Restore als Volume wiederhergestellt werden.

[Ausführliche Erklärung: Mountpoints, Backup-Verhalten und Btrfs](docs/background.de.md#bind-mounts-und-backups).

## Voraussetzungen und Projektstatus

- Proxmox VE mit eingerichtetem Btrfs-Storage vom Typ `btrfs`.
- Root-Rechte und die Proxmox-Werkzeuge `pct`, `pvesm`.
- `bash`, `rsync`, `btrfs-progs`, `findmnt`; für Inventory zusätzlich `pveversion`.
- Ziel-Storage muss für Container-Volumes geeignet und auf dem jeweiligen Node verfügbar sein.

**Projektstatus:** Praktisch mit Proxmox VE 9.3.1 an Testcontainern erprobt. Keine Aussage über vollständige Kompatibilität mit allen PVE-Versionen oder Storage-Konfigurationen. Die offizielle Proxmox-Dokumentation führt Btrfs-Integration als *Technology Preview*; vor produktivem Einsatz die aktuelle [Proxmox-Btrfs-Dokumentation](https://pve.proxmox.com/pve-docs/chapter-pvesm.html#storage_btrfs) beachten.

## Vorbereitung

1. Ein aktuelles, getestetes Backup des Containers und der betroffenen Daten erstellen.
2. Prüfen, ob das Ziel-Storage ausreichend freien Platz für eine vollständige zusätzliche Datenkopie hat. Quelle und Ziel bleiben während der Migration parallel bestehen.
3. Container-Konfiguration und Mountpoints prüfen. Insbesondere gemeinsam genutzte Pfade, verschachtelte Mounts und unprivilegierte Container betrachten.
4. Im Cluster sicherstellen, dass das Storage auf dem Node verfügbar ist, auf dem der Container läuft. Dieses Btrfs-Storage ist kein Ersatz für clusterweite Replikation oder Shared Storage.

Es gibt keine allgemeine `--dry-run`-Funktion. Das Inventory arbeitet lesend.

## Installation

Installer als root ausführen:

```bash
bash -c 'set -Eeuo pipefail; tmp="$(mktemp -d)"; trap '\''rm -rf -- "$tmp"'\'' EXIT; curl -fsSL "https://codeload.github.com/HomeLabSon/lxc-btrfs-migrate/tar.gz/refs/heads/main" | tar -xz --strip-components=1 -C "$tmp"; bash "$tmp/install.sh"'
```

Der Installer lädt den aktuellen Stand von `main`. Für reproduzierbare Installationen sollte ein geprüfter Release-Tag verwendet werden, sobald einer veröffentlicht ist. Der Installer aktualisiert Programmdateien; Migrationszustände, Logs und Containerdaten bleiben unverändert.

## Verwendung

Alle Befehle anzeigen:

```bash
lxc-btrfs-migrate help
```

### Bestandsaufnahme

```bash
lxc-btrfs-migrate inventory
lxc-btrfs-migrate inventory --all
```

Ohne `--all` werden nur offene bzw. zu prüfende Einträge angezeigt. Inventory verändert keine Konfigurationen oder Volumes.

### Root-Dateisystem migrieren

Der Container muss **gestoppt** sein:

```bash
lxc-btrfs-migrate rootfs-migrate <VMID> <ZIEL-STORAGE>
lxc-btrfs-migrate rootfs-migrate 119 nvme_storage
```

Rollback:

```bash
lxc-btrfs-migrate rootfs-rollback <VMID>
```

### Bind-Mount migrieren

Der Container muss zur Erkennung des Mountpoints zunächst **laufen**. Das Skript stoppt ihn anschließend für Kopie und Umschaltung:

```bash
lxc-btrfs-migrate bindmount-migrate <VMID> <MP-ID> <ZIEL-STORAGE>
lxc-btrfs-migrate bindmount-migrate 119 mp0 nvme_storage
```

Rollback:

```bash
lxc-btrfs-migrate bindmount-rollback <VMID> <MP-ID>
```

## Migrationsablauf und Rollback

- Das Ziel wird als Proxmox-verwaltetes Subvolume mit `pvesm alloc --format subvol` angelegt.
- Kopiert wird mit `rsync -aHAX --numeric-ids`; anschließend vergleicht ein Prüflauf mit Prüfsummen (`rsync -aHAXnci --numeric-ids`) Quelle und Ziel.
- Es wird keine Sparse-Option verwendet. Der temporäre Platzbedarf kann daher in der Größenordnung der tatsächlich belegten Quelldaten liegen. CoW-/Snapshot-Overhead und Reserve zusätzlich einplanen.
- Beim Rootfs muss der Container bereits vor Beginn gestoppt sein. Beim Bind-Mount wird er vor dem Kopieren gestoppt. Die Downtime umfasst mindestens Kopie, Prüfsummenvergleich, Konfigurationsumschaltung und Start; sie hängt von Datenmenge und Storage-Leistung ab.
- Die ursprünglichen Daten bleiben nach erfolgreicher Umschaltung erhalten. Die CT-Konfiguration wird zusätzlich unter `/root/<VMID>.conf.before-...` gesichert.
- Rollback schaltet die Konfiguration auf die ursprüngliche Quelle zurück. Das neue Volume bleibt zunächst bestehen.
- Cleanup löscht nach Prüfung und ausdrücklicher Bestätigung das nicht mehr aktive Volume sowie Statusdatei und Log. Danach ist das Skript-Rollback nicht mehr möglich.

## Gemeinsam genutzte Bind-Mounts

Gemeinsam genutzte Host-Pfade werden nicht automatisch als Gruppe migriert. Das Skript arbeitet mit genau einem CT und einer Mount-ID:

1. Alle verwendenden Container stoppen.
2. Den Pfad genau einmal migrieren.
3. Die Mount-Konfigurationen der anderen Container manuell auf dasselbe neue Volume umstellen.
4. Backup- und Restore-Verantwortung festlegen, bevor Cleanup oder Löschen eines Containers erfolgt.

**Achtung:** Das neue Volume wird im Kontext des CT angelegt, über den migriert wurde. Mehrere CT-Konfigurationen können anschließend dasselbe Volume referenzieren. Damit kann das Volume in mehreren Container-Backups auftauchen, sofern bei allen Referenzen `backup=1` gesetzt ist. Den ursprünglichen Owner-CT nicht löschen oder dessen Volume freigeben, solange andere CTs davon abhängen. Bei dauerhaft gemeinsam genutzten Daten kann ein bewusst verwaltetes Btrfs-Subvolume außerhalb des CT-Volume-Lebenszyklus passender sein.

## Zustände, Logs und Bereinigung

Statusdateien und Logs liegen unter:

```text
/var/backup/lxc-migration/<VMID>-rootfs.conf
/var/backup/lxc-migration/<VMID>-rootfs.log
/var/backup/lxc-migration/<VMID>-<MP-ID>.conf
/var/backup/lxc-migration/<VMID>-<MP-ID>.log
```

Zustandsdateien werden mit Modus `0600` angelegt. Konfigurationssicherungen liegen unter `/root/`.

Einzelnen Bind-Mount bereinigen:

```bash
lxc-btrfs-migrate bindmount-cleanup <VMID> <MP-ID>
```

Alle abgeschlossenen Migrationen eines CT prüfen und bereinigen:

```bash
lxc-btrfs-migrate cleanup <VMID>
```

Cleanup prüft Referenzen in CT-Konfigurationen und verlangt die Eingabe von `LOESCHEN`. Es löscht endgültig nicht mehr aktive Volumes und die zugehörigen Zustände/Logs. Vorher sicherstellen, dass keine externen Abhängigkeiten oder Snapshots die Daten noch benötigen.

## Grenzen und bekannte Einschränkungen

- **Unprivilegierte Container / UID-GID:** Kopiert wird mit numerischen IDs und ohne Mapping-Logik. Die vorhandenen numerischen Eigentümer der Host-Quelle werden übernommen. Bei idmap-Konfigurationen oder abweichenden UID/GID-Mappings Ownership ausdrücklich prüfen.
- **Mountpoint-Optionen:** Die vorhandene Optionsliste wird übernommen; `backup=1` wird gesetzt bzw. erzwungen. Das Skript interpretiert die Optionen nicht fachlich und validiert ihre Kompatibilität mit dem Ziel-Storage nicht.
- **Verschachtelte Mounts:** Verschachtelte Mounts unterhalb des Quellpfads werden nicht gesondert erkannt. Vorher prüfen; rsync kann deren sichtbare Inhalte sonst mitkopieren.
- **Snapshots:** Vorhandene CT-Snapshots werden nicht gesondert erkannt oder behandelt. Snapshot-Abhängigkeiten vor Migration, Rollback und Cleanup manuell prüfen.
- **Cluster / HA / Replikation:** Das Ziel ist ein lokales Btrfs-Storage-Volume. HA-Failover auf einen anderen Node und Proxmox-Replikation werden nicht eingerichtet. Nicht auf ein Storage migrieren, das auf dem Ziel-Node nicht verfügbar ist.
- **Quota / Größe:** Das Ziel-Subvolume wird mit Größe `0` angelegt. Eine vorhandene Mountpoint-Option `size=` wird als Konfigurationstext übernommen, aber vom Skript nicht als Btrfs-Quota eingerichtet oder geprüft.
- **Dry-run:** Es gibt keinen Migrations-Dry-Run. Nur `inventory` arbeitet lesend.

## Fehlerdiagnose und Abbruch

Das Inventory zeigt pro Container Rootfs und Mountpoints mit Status wie `OPEN_RAW`, `HOST_BTRFS_DIR`, `HOST_BTRFS_SUBVOL`, `EXTERNAL` oder `UNKNOWN`. Beispiel (schematisch):

```text
CTID  NAME       OBJEKT  QUELLE                         STATUS
101   app        ROOTFS  local-lvm:                    OPEN_RAW
101   app        mp0     /srv/app-data                 HOST_BTRFS_DIR
102   database   ROOTFS  fast-btrfs:102/vm-102-disk-0  OK
```

Typische Prüfpunkte:

- **Ziel-Storage nicht verfügbar:** Storage-ID, Aktivierung und Node-Zuordnung mit `pvesm status` prüfen.
- **Ziel-Volume kann nicht angelegt werden:** freien Platz und Storage-Konfiguration prüfen.
- **rsync- oder Prüfsummenvergleich schlägt fehl:** Quelle und Ziel nicht bereinigen; Logdatei prüfen und Datenbestand vergleichen.
- **CT startet nach Umschaltung nicht:** Rollback auf die ursprüngliche Quelle ausführen und CT-Konfiguration prüfen.
- **Rollback meldet fehlenden Zielbezug:** Zustand kann vor dem vollständigen Anlegen bzw. Speichern des Ziel-Volumes unterbrochen worden sein. Konfiguration, Zustandsdatei und tatsächlich angelegte Volumes manuell abgleichen.

Die Skripte besitzen keine automatische Resume-Funktion. Nach einem Abbruch nicht blind denselben Migrationsbefehl erneut starten: zuerst CT-Status, aktive Konfiguration, Zustandsdatei, Log und Quell-/Ziel-Volume prüfen. Ein erneuter Lauf kann sonst ein zusätzliches Ziel-Volume anlegen oder einen bereits teilweise umgestellten Zustand verschärfen.

## Deinstallation

Es gibt derzeit keinen Deinstallationsbefehl. Installiert werden `/usr/local/sbin/lxc-btrfs-migrate` und Hilfsprogramme unter `/usr/local/lib/lxc-btrfs-migrate/`. Nach Abschluss aller Migrationen und Sicherung benötigter Zustandsinformationen können diese Programmdateien manuell entfernt werden. Migrierte Volumes und Containerdaten werden dadurch nicht gelöscht.

## Technische Hintergründe

- [Deutsch: Btrfs-CoW, RAW-Images, Subvolumes und Backup-Verhalten](docs/background.de.md)
- [English: Btrfs CoW, RAW images, subvolumes and backup behaviour](docs/background.en.md)

## Lizenz

MIT License. Siehe [LICENSE](LICENSE).
