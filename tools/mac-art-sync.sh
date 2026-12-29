#!/bin/bash
# macOS only. Install as the desktop user, not with sudo.
set -eu
umask 077
label=io.palcraft.art-sync
host=10.10.10.2
remote=root@$host
repo=/jialiangc/bigdata/prjs/pal-craft
root="$HOME/PalCraft/Art"
agent="$HOME/Library/LaunchAgents/$label.plist"
bin="$HOME/Library/Application Support/PalCraft/mac-art-sync.sh"
log="$HOME/Library/Logs/$label.log"
domain="gui/$(id -u)"

fail() { echo "$*" >&2; exit 1; }
[ "$(uname -s)" = Darwin ] && [ "$(id -u)" != 0 ] || fail "Run this on your Mac without sudo."

sync_art() {
    # Never fall back to the Mac's default route when the VPN is down.
    iface=$(/sbin/route -n get "$host" 2>/dev/null | awk '/interface:/{print $2}')
    case "$iface" in utun[0-9]*|wg[0-9]*) ;; *) return 0 ;; esac
    [ ! -L "$root" ] && [ -f "$root/.palcraft-mirror" ] || fail "Not a managed directory: $root"
    for folder in Latest Originals; do
        [ ! -L "$root/$folder" ] || fail "Refusing symlink: $folder"
    done
    transport="/usr/bin/ssh -o HostName=$host -o ProxyCommand=none -o BatchMode=yes -o StrictHostKeyChecking=yes -o ConnectTimeout=8 -o ServerAliveInterval=15 -o ServerAliveCountMax=2"
    # Keep the last complete review available until a new batch arrives.
    stage=$(mktemp -d "$root/.incoming.XXXXXX")
    trap 'rm -rf "$stage"' EXIT
    latest="$remote:/srv/pal-craft-references/Latest"
    /usr/bin/rsync -rt -e "$transport" "$latest/.palcraft-batch" "$stage/before"
    if ! cmp -s "$stage/before" "$root/Latest/.palcraft-batch" || [ ! -s "$root/Latest/index.html" ]; then
        mkdir "$stage/files"
        /usr/bin/rsync -rt -e "$transport" "$latest/" "$stage/files/"
        /usr/bin/rsync -rt -e "$transport" "$latest/.palcraft-batch" "$stage/after"
        [ -s "$stage/files/index.html" ] && cmp -s "$stage/before" "$stage/files/.palcraft-batch" \
            && cmp -s "$stage/before" "$stage/after" || fail "Batch changed during download; retrying next minute"
        /usr/bin/rsync -rtI --delete --exclude='.palcraft-batch' "$stage/files/" "$root/Latest/"
        mv -f "$stage/after" "$root/Latest/.palcraft-batch"
    fi
    /usr/bin/rsync -rt --delete -e "$transport" --include='*/' --include='*.png' --exclude='*' \
        "$remote:$repo/art_raw/" "$root/Originals/"
    date '+%Y-%m-%d %H:%M:%S %Z' > "$root/.last-success"
}

case "${1:-install}" in
    install)
        [ ! -L "$root" ] || fail "Refusing symlink: $root"
        if [ ! -e "$root" ]; then
            mkdir -p "$root"
            touch "$root/.palcraft-mirror"
        fi
        [ -f "$root/.palcraft-mirror" ] || fail "Move your existing $root aside first."
        mkdir -p "$(dirname "$agent")" "$(dirname "$bin")" "$(dirname "$log")"
        launchctl bootout "$domain/$label" 2>/dev/null || true
        if [ ! "$0" -ef "$bin" ]; then /usr/bin/install -m 700 "$0" "$bin"; fi
        /usr/bin/plutil -create xml1 "$agent"
        /usr/bin/plutil -insert Label -string "$label" "$agent"
        /usr/bin/plutil -insert ProgramArguments -xml '<array/>' "$agent"
        /usr/bin/plutil -insert ProgramArguments.0 -string "$bin" "$agent"
        /usr/bin/plutil -insert ProgramArguments.1 -string sync "$agent"
        /usr/bin/plutil -insert RunAtLoad -bool YES "$agent"
        /usr/bin/plutil -insert StartInterval -integer 60 "$agent"
        /usr/bin/plutil -insert StandardErrorPath -string "$log" "$agent"
        launchctl bootstrap "$domain" "$agent"
        echo "Auto-sync every minute over WireGuard: $root (managed mirror, not a backup)"
        echo "Last success: $root/.last-success   Errors: $log"
        ;;
    sync) sync_art ;;
    uninstall)
        launchctl bootout "$domain/$label" 2>/dev/null || true
        rm -f "$agent" "$bin"
        echo "Sync stopped; local artwork kept."
        ;;
    *) fail "Usage: $0 [install|sync|uninstall]" ;;
esac
