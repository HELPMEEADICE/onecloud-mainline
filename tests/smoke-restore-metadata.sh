#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/reference" "$tmp/staged"

# Model a firmware update that replaces a symlink with a regular file,
# as well as the reverse transition. Do not follow the staged symlink.
ln -s old-target "$tmp/reference/nvram.txt"
printf 'current firmware\n' > "$tmp/staged/nvram.txt"
printf 'old config\n' > "$tmp/reference/config"
printf 'current config\n' > "$tmp/staged/new-target"
ln -s new-target "$tmp/staged/config"
printf 'helper\n' > "$tmp/reference/helper"
cp "$tmp/reference/helper" "$tmp/staged/helper"
chmod 0644 "$tmp/staged/helper"

truncate -s 16M "$tmp/reference.img" "$tmp/staged.img"
mke2fs -q -t ext4 -F -d "$tmp/reference" "$tmp/reference.img"
mke2fs -q -t ext4 -F -d "$tmp/staged" "$tmp/staged.img"
debugfs -w -R 'sif /helper mode 0104755' "$tmp/reference.img"
debugfs -w -R 'sif /helper uid 123' "$tmp/reference.img"
debugfs -w -R 'sif /helper gid 456' "$tmp/reference.img"

before_regular=$(debugfs -R 'stat /nvram.txt' "$tmp/staged.img" 2>/dev/null)
before_link=$(debugfs -R 'stat /config' "$tmp/staged.img" 2>/dev/null)
ROOTFS_TREE="$tmp/staged" python3 "$ROOT/scripts/restore-metadata.py" "$tmp/reference.img" "$tmp/staged.img"
e2fsck -fn "$tmp/staged.img"

test "$before_regular" = "$(debugfs -R 'stat /nvram.txt' "$tmp/staged.img" 2>/dev/null)"
test "$before_link" = "$(debugfs -R 'stat /config' "$tmp/staged.img" 2>/dev/null)"
test "$(debugfs -R 'cat /nvram.txt' "$tmp/staged.img" 2>/dev/null)" = 'current firmware'
grep -F 'Fast link dest: "new-target"' <<< "$before_link"
helper=$(debugfs -R 'stat /helper' "$tmp/staged.img" 2>/dev/null)
grep -E 'Type: regular[[:space:]]+Mode: +04755' <<< "$helper"
grep -E 'User: +123 +Group: +456' <<< "$helper"
