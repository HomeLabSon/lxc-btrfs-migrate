#!/usr/bin/env bash

### BEGIN fail ###
fail() {
    echo "FEHLER: $*" >&2
    exit 1
}
### END fail ###

### BEGIN require_commands ###
require_commands() {
    local cmd

    for cmd in "$@"; do
        command -v "$cmd" >/dev/null ||
            fail "Fehlender Befehl: $cmd"
    done
}
### END require_commands ###

### BEGIN create_target_subvolume ###
create_target_subvolume() {
    local storage="$1"
    local vmid="$2"
    local volumes index disk volid

    volumes="$(pvesm list "$storage" --vmid "$vmid")" ||
        fail "Storage konnte nicht abgefragt werden."

    index=1
    while :; do
        disk="vm-${vmid}-disk-${index}"
        volid="${storage}:${vmid}/${disk}.subvol"

        if ! grep -Fq "$volid" <<< "$volumes"; then
            break
        fi

        ((index += 1))
    done

    echo "Lege Ziel-Subvolume an: $volid"

    pvesm alloc "$storage" "$vmid" "$disk" 0 --format subvol ||
        fail "Ziel-Subvolume konnte nicht angelegt werden."

    TARGET_VOLID="$volid"
    TARGET="$(pvesm path "$TARGET_VOLID")" ||
        fail "Zielpfad konnte nicht ermittelt werden."

    [[ -d "$TARGET" ]] || fail "Zielverzeichnis fehlt: $TARGET"

    btrfs subvolume show "$TARGET" >/dev/null 2>&1 ||
        fail "Ziel ist kein Btrfs-Subvolume: $TARGET"

    [[ -z "$(find "$TARGET" -mindepth 1 -maxdepth 1 -print -quit)" ]] ||
        fail "Zielverzeichnis ist nicht leer: $TARGET"

    echo "Ziel-Volume: $TARGET_VOLID"
    echo "Zielpfad:   $TARGET"
}
### END create_target_subvolume ###

### BEGIN copy_and_verify ###
copy_and_verify() {
    local source="$1"
    local target="$2"
    local differences
    local mounts mountpoint relative
    local -a rsync_excludes=()

    [[ -d "$source" ]] || fail "Quelle fehlt: $source"
    [[ -d "$target" ]] || fail "Ziel fehlt: $target"

    echo
    echo "========== Verschachtelte Mounts erkennen =========="

    mounts="$(findmnt --raw --noheadings --submounts \
        --output TARGET --target "$source")" ||
        fail "Mountpoints konnten nicht ermittelt werden."

    while IFS= read -r mountpoint; do
        printf -v mountpoint '%b' "$mountpoint"

        [[ "$mountpoint" == "$source/"* ]] || continue

        relative="${mountpoint#"$source"/}"
        [[ -n "$relative" ]] || continue

        if [[ "$relative" == *'*'* ||
              "$relative" == *'?'* ||
              "$relative" == *'['* ||
              "$relative" == *']'* ||
              "$relative" == *'\\'* ]]; then
            fail "Nicht unterstütztes Sonderzeichen im Mountpoint: $mountpoint"
        fi

        echo "Mount-Inhalt wird ausgeschlossen: $relative"
        rsync_excludes+=(--exclude="/${relative}/*")
    done <<< "$mounts"

    echo
    echo "========== Daten kopieren =========="

    rsync -aHAX --numeric-ids --info=progress2 --stats \
        "${rsync_excludes[@]}" \
        "$source/" "$target/" ||
        fail "rsync-Kopiervorgang fehlgeschlagen."

    chown --reference="$source" "$target"
    chmod --reference="$source" "$target"

    echo
    echo "========== Prüfsummenvergleich =========="

    if ! differences="$(rsync -aHAXnci --numeric-ids \
        "${rsync_excludes[@]}" "$source/" "$target/")"; then
        fail "rsync-Verifikation fehlgeschlagen."
    fi

    if [[ -n "$differences" ]]; then
        printf '%s\\n' "$differences"
        fail "Quelle und Ziel unterscheiden sich."
    fi

    echo "OK: Quelle und Ziel sind identisch."
}
### END copy_and_verify ###

### BEGIN backup_config ###
backup_config() {
    local cfg="$1"
    local vmid="$2"
    local description="$3"

    BACKUP="/root/${vmid}.conf.before-${description}.$(date +%Y%m%d-%H%M%S)"
    cp -a "$cfg" "$BACKUP"
    echo "Konfigurationssicherung: $BACKUP"
}
### END backup_config ###

### BEGIN start_migration_log ###
start_migration_log() {
    local logfile="$1"

    mkdir -p "$(dirname "$logfile")" ||
        fail "Logverzeichnis konnte nicht angelegt werden."

    touch "$logfile" ||
        fail "Logdatei konnte nicht angelegt werden: $logfile"

    chmod 0600 "$logfile"

    exec > >(tee -a "$logfile") 2>&1

    echo
    echo "========== Migration gestartet: $(date '+%F %T') =========="
    echo "Protokoll: $logfile"
}
### END start_migration_log ###

### BEGIN log_message ###
log_message() {
    echo "[$(date '+%F %T')] $*"
}
### END log_message ###
