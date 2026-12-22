#!/usr/bin/env bash
# Ejecutar sobre sysfs. En las pruebas se usa una carpeta temporal.
set -eu
drm=${1:-/sys/class/drm}
for dev in "$drm"/renderD*/device; do
    [[ -r "$dev/vendor" && "$(<"$dev/vendor")" == 0x8086 ]] || continue
    driver=$(readlink -f "$dev/driver") || continue
    case "${driver##*/}" in
        i915|xe) exit 0 ;;
    esac
done
exit 1
