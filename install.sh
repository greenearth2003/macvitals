#!/bin/sh
# Installs or updates MacVitals.app in ~/Applications and the macvitals command in ~/.local/bin.
# Everything stays inside the home folder, so it needs no administrator password.
#
#   curl -fsSL https://raw.githubusercontent.com/greenearth2003/macvitals/main/install.sh | sh
#
# Set MACVITALS_VERSION, for example to v2.2.1, to install that release instead of the latest.
set -eu

REPO=greenearth2003/macvitals
APP_DIR="$HOME/Applications"
BIN_DIR="$HOME/.local/bin"

fail() {
    echo "install.sh: $*" >&2
    exit 1
}

# Called on the last line, so that a download that breaks off halfway runs nothing.
main() {
    [ "$(uname -s)" = Darwin ] || fail "MacVitals only runs on macOS"
    # Not uname -m, which says x86_64 in a terminal running under Rosetta.
    [ "$(sysctl -n hw.optional.arm64 2>/dev/null)" = 1 ] || fail "MacVitals needs Apple silicon"
    [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 14 ] || fail "MacVitals needs macOS 14 or later"
    if pgrep -x -U "$(id -u)" MacVitals >/dev/null; then fail "MacVitals is running: quit it, then run this again"; fi

    version="${MACVITALS_VERSION:-latest}"
    case "$version" in
        latest) url="https://github.com/$REPO/releases/latest/download" ;;
        v[0-9]*) url="https://github.com/$REPO/releases/download/$version" ;;
        *) fail "MACVITALS_VERSION must look like v2.2.1" ;;
    esac

    tmp="$(mktemp -d)"
    trap 'rm -rf "$tmp"' EXIT
    trap 'exit 1' HUP INT TERM
    cd "$tmp"

    echo "Downloading MacVitals ($version)"
    for file in MacVitals-arm64.zip macvitals-cli-arm64.tar.gz SHA256SUMS; do
        curl -fsSL --retry 3 --retry-all-errors --proto '=https' --tlsv1.2 -o "$file" "$url/$file" || fail "could not download $url/$file"
    done
    shasum -a 256 -c SHA256SUMS || fail "a checksum does not match, nothing was installed"

    # Unpack and check everything before touching what is installed.
    mkdir new
    ditto -xk MacVitals-arm64.zip new
    tar -xzf macvitals-cli-arm64.tar.gz -C new macvitals
    codesign --verify --strict new/MacVitals.app || fail "the app is damaged, nothing was installed"

    mkdir -p "$APP_DIR" "$BIN_DIR"
    rm -rf "$APP_DIR/MacVitals.app"
    ditto new/MacVitals.app "$APP_DIR/MacVitals.app"
    install -m 755 new/macvitals "$BIN_DIR/macvitals"

    echo "Installed $APP_DIR/MacVitals.app and $BIN_DIR/macvitals"
    case ":$PATH:" in
        *":$BIN_DIR:"*) ;;
        *) echo "To run macvitals by name, add ~/.local/bin to your PATH. The README says how." ;;
    esac
    open "$APP_DIR/MacVitals.app" || echo "Open MacVitals from ~/Applications to start it."
}

main "$@"
