#!/usr/bin/env bash

INSTALLER_VERSION="2026-12-10-4"
set -Eeuo pipefail

REPOSITORY="HomeLabSon/lxc-btrfs-migrate"
BRANCH="main"
BASE_URL="https://codeload.github.com/${REPOSITORY}/tar.gz/refs/heads/${BRANCH}"

INSTALL_DIR="/usr/local/lib/lxc-btrfs-migrate"
COMMAND_PATH="/usr/local/sbin/lxc-btrfs-migrate"
OLD_HELPER_DIR="/usr/local/sbin/lxc-btrfs-migrate"

SCRIPTS=(
    lib/lxc-btrfs-inventory
    lib/lxc-btrfs-rootfs-migrate
    lib/lxc-btrfs-rootfs-rollback
    lib/lxc-btrfs-bindmount-migrate
    lib/lxc-btrfs-bindmount-rollback
    lib/lxc-btrfs-bindmount-cleanup
    lib/lxc-btrfs-cleanup
)

### BEGIN fail ###
fail() {
    echo "FEHLER: $*" >&2
    exit 1
}
### END fail ###

### BEGIN main ###
main() {
    local archive script unexpected

    echo "Proxmox LXC Btrfs Migration – Installer ${INSTALLER_VERSION}"
    echo "Repository: ${REPOSITORY}"
    echo "Branch:     ${BRANCH}"
    echo
    TMPDIR_INSTALL=""

    [[ "$EUID" -eq 0 ]] ||
        fail "Installer muss als root ausgeführt werden."

    for cmd in curl tar install mktemp find; do
        command -v "$cmd" >/dev/null 2>&1 ||
            fail "Benötigtes Kommando fehlt: $cmd"
    done

    # Das bisherige Verzeichnis enthielt nur common.sh.
    # Andere Inhalte werden nicht entfernt.
    if [[ -L "$OLD_HELPER_DIR" ]]; then
        fail "Altes Hilfsverzeichnis ist ein Symlink: $OLD_HELPER_DIR"
    elif [[ -d "$OLD_HELPER_DIR" ]]; then
        unexpected="$(
            find "$OLD_HELPER_DIR" -mindepth 1 -maxdepth 1 \
                ! -name common.sh -print -quit
        )"
        [[ -z "$unexpected" ]] ||
            fail "Unerwarteter Inhalt im alten Hilfsverzeichnis: $unexpected"

        if [[ -e "$OLD_HELPER_DIR/common.sh" &&
              ! -f "$OLD_HELPER_DIR/common.sh" ]]; then
            fail "Alte common.sh ist keine reguläre Datei."
        fi
    elif [[ -e "$OLD_HELPER_DIR" && ! -f "$OLD_HELPER_DIR" ]]; then
        fail "Installationspfad ist weder reguläre Datei noch altes Hilfsverzeichnis: $OLD_HELPER_DIR"
    fi

    TMPDIR_INSTALL="$(mktemp -d)"
    trap '[[ -z "${TMPDIR_INSTALL:-}" ]] || rm -rf -- "$TMPDIR_INSTALL"' EXIT
    archive="$TMPDIR_INSTALL/source.tar.gz"

    echo "Lade ${REPOSITORY} (${BRANCH}) ..."
    curl -fsSL "$BASE_URL" -o "$archive" || fail "Download fehlgeschlagen."

    mkdir -p "$TMPDIR_INSTALL/source"
    tar -xzf "$archive" --strip-components=1 -C "$TMPDIR_INSTALL/source" ||
        fail "Archiv konnte nicht entpackt werden."

    for script in "${SCRIPTS[@]}"; do
        [[ -f "$TMPDIR_INSTALL/source/$script" ]] ||
            fail "Datei im Repository fehlt: $script"
    done

    [[ -f "$TMPDIR_INSTALL/source/lib/common.sh" ]] || fail "lib/common.sh fehlt."
    [[ -f "$TMPDIR_INSTALL/source/bin/lxc-btrfs-migrate" ]] || fail "Zentrales Kommando fehlt."

    echo "Installiere Programme ..."
    install -d -m 0755 "$INSTALL_DIR"

    for script in "${SCRIPTS[@]}"; do
        install -m 0755 "$TMPDIR_INSTALL/source/$script" "$INSTALL_DIR/${script##*/}"
    done

    install -m 0644 "$TMPDIR_INSTALL/source/lib/common.sh" "$INSTALL_DIR/common.sh"

    # Altes Helper-Verzeichnis entfernen, damit dort das neue zentrale Kommando installiert werden kann.
    if [[ -d "$OLD_HELPER_DIR" ]]; then
        rm -f -- "$OLD_HELPER_DIR/common.sh"
        rmdir -- "$OLD_HELPER_DIR"
    fi

    install -m 0755 "$TMPDIR_INSTALL/source/bin/lxc-btrfs-migrate" "$COMMAND_PATH"

    echo
    echo "Installation abgeschlossen."
    echo "Installer-Version: ${INSTALLER_VERSION}"
    echo "Kommando:  $COMMAND_PATH"
    echo "Programme: $INSTALL_DIR"
    echo
    "$COMMAND_PATH" help
}
### END main ###

main "$@"
