#!/usr/bin/env bash
set -euo pipefail
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export TEST_DIR="$tmp"
fixture_https=https://snapshot.debian.org/file/fc337c73aa669eaa1e0f115ac4d397e144e52e2e
curl -fLsS --retry 2 --connect-timeout 15 --max-time 60 "$fixture_https" -o "$tmp/busybox.deb"
mkdir -p "$tmp/scripts" "$tmp/bin" "$tmp/tools" "$tmp/src/AmlImg/.git"
cp "$ROOT/scripts/"{fetch-kernel,bootstrap-tools}.sh "$tmp/scripts/"
printf 'test kernel source\n' | xz > "$tmp/kernel.tar.xz"
printf '%s  linux-7.3.7.tar.xz\n' "$(sha256sum "$tmp/kernel.tar.xz" | cut -d ' ' -f 1)" > "$tmp/sums"
touch "$tmp/tools/AmlImg"
chmod +x "$tmp/tools/AmlImg"

cat > "$tmp/bin/curl" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
while (($#)); do
    case "$1" in
        https://*) url=$1; shift ;;
        -o) out=$2; shift 2 ;;
        *) shift ;;
    esac
done
case "$url" in
    */sha256sums.asc)
        count=$(<"$TEST_DIR/count")
        echo "$((count+1))" > "$TEST_DIR/count"
        : > "$out"
        if ((count > 0)) && [[ ! -e "$TEST_DIR/never" ]]; then
            cp "$TEST_DIR/sums" "$out"
        fi
        ;;
    */linux-7.3.7.tar.xz)
        touch "$TEST_DIR/tar-requested"
        cp "$TEST_DIR/kernel.tar.xz" "$out"
        [[ ! -e "$TEST_DIR/bad-tar" ]] || printf 'corruption' >> "$out"
        ;;
    */linux-7.3.7.tar.sign)
        touch "$TEST_DIR/sign-requested" "$out"
        ;;
    https://deb.debian.org/*) exit 22 ;;
    https://snapshot.debian.org/file/fc337c73aa669eaa1e0f115ac4d397e144e52e2e)
        touch "$TEST_DIR/snapshot-requested"
        cp "$TEST_DIR/busybox.deb" "$out"
        [[ ! -e "$TEST_DIR/bad-deb" ]] || printf 'corruption' >> "$out"
        ;;
    *) exit 99 ;;
esac
MOCK
cat > "$tmp/bin/gpg" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
if [[ " $* " == *" --verify "* ]]; then
    cat >/dev/null
    printf '[GNUPG:] VALIDSIG %s\n' 647F28654894E3BD457199BE38DBBDC86092693E >&3
fi
MOCK
chmod +x "$tmp/bin/"{curl,gpg}
for name in sleep git go bc mcopy mdir mtype mmd mkimage dumpimage img2simg simg2img; do
    ln -s /bin/true "$tmp/bin/$name"
done
export PATH="$tmp/bin:$PATH"

echo 0 > "$tmp/count"
bash "$tmp/scripts/fetch-kernel.sh" 7.3.7
test "$(<"$tmp/count")" = 2
test -s "$tmp/logs/source-7.3.7.sha256"
test -f "$tmp/tar-requested"
test -f "$tmp/sign-requested"

rm "$tmp/tar-requested" "$tmp/sign-requested"
touch "$tmp/never"
echo 0 > "$tmp/count"
if bash "$tmp/scripts/fetch-kernel.sh" 7.3.7 "$tmp/never.tar.xz"; then
    echo "missing checksum was accepted" >&2
    exit 1
fi
test "$(<"$tmp/count")" = 4
test ! -e "$tmp/tar-requested"

rm "$tmp/never"
touch "$tmp/bad-tar"
if bash "$tmp/scripts/fetch-kernel.sh" 7.3.7 "$tmp/bad.tar.xz"; then
    echo "corrupted source archive was accepted" >&2
    exit 1
fi
test ! -e "$tmp/sign-requested"

touch "$tmp/bad-deb"
if bash "$tmp/scripts/bootstrap-tools.sh"; then
    echo "corrupted BusyBox package was accepted" >&2
    exit 1
fi
test ! -e "$tmp/tools/busybox/usr/bin/busybox"
rm "$tmp/bad-deb"
bash "$tmp/scripts/bootstrap-tools.sh"
test -f "$tmp/snapshot-requested"
test -x "$tmp/tools/busybox/usr/bin/busybox"
file "$tmp/tools/busybox/usr/bin/busybox" | grep -E 'ELF 32-bit.*ARM.*statically linked'
