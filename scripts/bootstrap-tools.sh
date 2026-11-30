#!/usr/bin/env bash
# Use distro-provided tools on Ubuntu/Arch; build pinned AmlImg and extract ARMHF busybox.
set -euo pipefail
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
mkdir -p "$ROOT/tools/localroot/usr/bin" "$ROOT/src" "$ROOT/logs"
for cmd in bc mcopy mdir mtype mmd mkimage dumpimage img2simg simg2img; do
    exe=$(command -v "$cmd" || true)
    [ -n "$exe" ] || { echo "missing host tool $cmd" >&2; exit 1; }
    ln -sfn "$exe" "$ROOT/tools/localroot/usr/bin/$cmd"
done
command -v go >/dev/null || { echo "Go compiler missing" >&2; exit 1; }
if [ ! -d "$ROOT/src/AmlImg/.git" ]; then
    git clone --filter=blob:none https://github.com/hzyitc/AmlImg.git "$ROOT/src/AmlImg"
fi
git -C "$ROOT/src/AmlImg" checkout -q 5ede4ed30b27c10187af5258f7e2f61f9ad71e1e
if [ ! -x "$ROOT/tools/AmlImg" ]; then
    ( cd "$ROOT/src/AmlImg" && go build -o "$ROOT/tools/AmlImg" . )
fi
if [ ! -x "$ROOT/tools/busybox/usr/bin/busybox" ]; then
    # A versioned file may disappear from the live Debian pool after a rebuild.
    # Keep a content-addressed Debian Snapshot fallback and verify either copy.
    url=https://deb.debian.org/debian/pool/main/b/busybox/busybox-static_1.38.0-3+b2_armhf.deb
    snapshot=https://snapshot.debian.org/file/fc337c73aa669eaa1e0f115ac4d397e144e52e2e
    digest=5302de36237da59555e86ed82c072fbf8ddd2af75d2129babcadd061e660b7c7
    work=$(mktemp -d "$ROOT/tools/busybox-download.XXXXXX")
    trap 'rm -rf "$work"' EXIT
    if ! curl -fLsS --retry 2 --connect-timeout 15 --max-time 60 "$url" -o "$work/busybox.deb"; then
        curl -fLsS --retry 2 --connect-timeout 15 --max-time 60 "$snapshot" -o "$work/busybox.deb"
    fi
    printf '%s  %s\n' "$digest" "$work/busybox.deb" | sha256sum -c -
    ( cd "$work" && ar p busybox.deb data.tar.xz | tar -xJf - )
    install -D -m 0755 "$work/usr/bin/busybox" "$ROOT/tools/busybox/usr/bin/busybox.new"
    mv "$ROOT/tools/busybox/usr/bin/busybox.new" "$ROOT/tools/busybox/usr/bin/busybox"
fi
[ -x "$ROOT/tools/busybox/usr/bin/busybox" ] || { echo "ARMHF busybox missing" >&2; exit 1; }
