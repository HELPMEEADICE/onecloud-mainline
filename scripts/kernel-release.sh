# SPDX-License-Identifier: GPL-2.0-only
# Keep the kernel's runtime release separate from the upstream tarball/tag version.
onecloud_kernel_release() {
    case ${1#*.} in
        *.*) printf '%s-onecloud\n' "$1" ;;
        *)   printf '%s.0-onecloud\n' "$1" ;;
    esac
}
