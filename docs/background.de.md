# Technische Hintergründe: Btrfs und Proxmox-LXC

[Zurück zur deutschen README](../README.de.md) · [English version](background.en.md)

## RAW-Images auf CoW-Storage

Ein RAW-Image ist eine große reguläre Datei, die aus Sicht des Containers ein Blockgerät darstellt. Das Gast-Dateisystem verwaltet darin eigene Blöcke, Metadaten, Journale und freie Bereiche. Für das Host-Dateisystem ist das alles jedoch nur der Inhalt einer einzelnen Datei.

Btrfs arbeitet standardmäßig mit Copy-on-Write. Werden Datenbereiche einer Datei geändert, werden sie als neue Extents geschrieben und anschließend in den Dateimetadaten referenziert. Das ist für Snapshots sinnvoll: Die alte Version bleibt unverändert erhalten, während die neue Version andere Extents referenziert.

Bei einem RAW-Image treffen zwei Ebenen von Dateisystemverwaltung aufeinander: Das Gast-Dateisystem schreibt Blockänderungen in sein virtuelles Blockgerät; Btrfs sieht Schreibzugriffe auf Offsets innerhalb einer einzigen großen Host-Datei und wendet darauf seine CoW- und Extent-Verwaltung an.

Je nach Workload, Extent-Layout, Schreibgröße und Snapshot-Nutzung kann das erhebliche Nachteile haben:

- **Schreibverstärkung und Metadatenaufwand:** Kleine, verteilte Schreibzugriffe des Gasts können zusätzliche CoW-Arbeit auf Host-Ebene auslösen.
- **Fragmentierung:** Häufiges Überschreiben unterschiedlicher Bereiche kann die Extents des Images über das Dateisystem verteilen und zusammenhängende I/O-Zugriffe verschlechtern.
- **Snapshot-bedingter Speicherverbrauch:** Ein Snapshot kann alte Extents der RAW-Datei festhalten, obwohl das Gast-Dateisystem die entsprechenden Blöcke längst überschrieben oder freigegeben hat.
- **Schwer nachvollziehbarer Platzbedarf:** Freier Platz innerhalb des Gast-Dateisystems sagt nicht zuverlässig aus, wie viele alte Extents Btrfs wegen Snapshots noch vorhalten muss.

Die Stärke der Effekte ist workloadabhängig; RAW auf Btrfs ist nicht in jedem Fall automatisch langsam oder unbrauchbar. Für dauerhaft schreibende Container ist es aber eine ungünstige Schichtung, die man nach Möglichkeit vermeiden sollte.

### Warum `chattr +C` kein gleichwertiger Ersatz ist

Das NOCOW-Attribut kann für eine Datei vor dem Schreiben gesetzt werden. Damit wird CoW für diese Datei deaktiviert, was bestimmte Fragmentierungs- und Schreibverstärkungseffekte reduzieren kann. NOCOW-Dateien erhalten allerdings keine regulären Btrfs-Datenprüfsummen; außerdem gelten Einschränkungen für Kompression und bereits beschriebene Dateien. Es ist ein gezielter Kompromiss und kein Ersatz für ein natives Subvolume.

## Native Btrfs-Subvolumes

Ein Btrfs-Subvolume ist ein eigener Dateisystembaum innerhalb eines Btrfs-Dateisystems. Die Containerdateien liegen direkt in diesem Baum und nicht verborgen als Blockinhalt einer großen RAW-Datei.

Vorteile:

- Btrfs verwaltet die tatsächlichen Dateien und deren Extents direkt.
- CoW und Snapshots wirken auf die Datei- und Subvolume-Struktur des Containers statt auf eine große virtuelle Festplattendatei.
- Snapshots und Klone können unveränderte Extents gemeinsam nutzen und benötigen anfangs wenig zusätzlichen Platz.
- Das Proxmox-Btrfs-Storage-Backend verwaltet Container-Volumes als Subvolumes und kann Storage-Funktionen direkt darauf anwenden.

CoW wird dadurch nicht abgeschaltet. Aktive Snapshots halten weiterhin alte Datenbereiche fest, und stark zufällige Schreiblasten können auch bei nativen Subvolumes Fragmentierung verursachen. Der Vorteil besteht darin, dass die Datenstruktur zur Arbeitsweise von Btrfs passt und die zusätzliche RAW-Dateischicht entfällt.

Das Root-Dateisystem eines Containers wird sowohl als RAW-Volume als auch als Subvolume regulär von `vzdump` berücksichtigt, sofern es als Container-Rootfs konfiguriert ist. Die Rootfs-Migration zielt daher nicht auf eine erstmalige Backup-Aufnahme, sondern auf native Btrfs-Verwaltung und die Vermeidung der RAW-auf-CoW-Schicht.

## Bind-Mounts und Backups

Ein klassischer Bind-Mount verweist auf einen Pfad des Proxmox-Hosts. Proxmox kennt den Pfad als Mount-Konfiguration, verwaltet dessen Daten aber nicht als eigenes Storage-Volume. Der Inhalt wird deshalb nicht automatisch in das Container-Backup aufgenommen und benötigt eine eigene Backup- und Restore-Strategie.

Ein Storage-basierter Mountpoint verweist dagegen auf ein Volume, das über Proxmox-Storage angelegt und verwaltet wird. Mit `backup=1` kann es in das Container-Backup aufgenommen werden. Diese Option gilt pro Mountpoint. Bei `backup=0` bleibt der Inhalt aus diesem Container-Backup ausgeschlossen.

Die Migration übernimmt die vorhandene Optionsliste und setzt `backup=1`. Das bedeutet nicht, dass jede beliebige Mountpoint-Option auf jedem Storage dieselbe Wirkung hat: Die konkrete Unterstützung hängt vom Proxmox-Storage-Backend ab.

### Gemeinsam genutzte Volumes

Wird ein Volume in mehreren CT-Konfigurationen referenziert, müssen Backup- und Lebenszyklus-Verantwortung bewusst festgelegt werden. Bei `backup=1` kann dasselbe Volume in mehreren CT-Backups enthalten sein. Ein Restore eines CT stellt nicht automatisch eine anwendungsweit konsistente gemeinsame Datenbasis für alle anderen CTs her. Das Volume darf auch nicht über den ursprünglichen Owner-CT gelöscht werden, solange andere CTs es verwenden.

Für dauerhaft gemeinsam genutzte Daten kann ein separat verwaltetes Btrfs-Subvolume außerhalb des Lebenszyklus eines einzelnen CT-Volumes die bessere Architektur sein.

## Prüfsummen und Self-Healing

Btrfs speichert Prüfsummen für Daten und Metadaten und kann dadurch Beschädigungen erkennen. Eine automatische Reparatur benötigt eine weitere gültige Kopie der betroffenen Daten, etwa durch ein geeignetes redundantes Profil. Prüfsummen allein können beschädigte Daten nicht rekonstruieren.

## Kompression

Btrfs unterstützt transparente Kompression, beispielsweise mit `compress=zstd`. Sie wird nicht allein durch das Anlegen eines Subvolumes aktiviert, sondern hängt von Mount-Optionen und Storage-Konfiguration ab. Der mögliche Gewinn ist abhängig vom Inhalt; bereits komprimierte oder verschlüsselte Daten lassen sich meist kaum weiter verkleinern.

## Offizielle Dokumentation

- [Proxmox VE – Btrfs Storage](https://pve.proxmox.com/pve-docs/chapter-pvesm.html#storage_btrfs)
- [Proxmox VE Administration Guide](https://pve.proxmox.com/pve-docs/)
- [Btrfs Documentation](https://btrfs.readthedocs.io/)
