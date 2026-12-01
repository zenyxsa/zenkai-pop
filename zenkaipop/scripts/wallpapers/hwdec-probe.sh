#!/bin/sh
# Detect /dev/dri/renderD* nodes and vainfo VAEntrypointVLD hardware decode support.
# Output lines are parsed by VideoHwdecMath.parseProbeLines():
#   vainfo=yes|no
#   node=/dev/dri/renderD128
#   probe=/dev/dri/renderD128\t0\tyes\tIntel iHD driver ...\t1.24

if command -v vainfo >/dev/null 2>&1; then
    echo "vainfo=yes"
    has_vainfo=1
else
    echo "vainfo=no"
    has_vainfo=0
fi

for dev in /dev/dri/renderD*; do
    [ -e "$dev" ] || continue
    echo "node=$dev"
    if [ "$has_vainfo" = 1 ]; then
        if command -v timeout >/dev/null 2>&1; then
            out=$(timeout 5 vainfo --display drm --device "$dev" 2>&1)
        else
            out=$(vainfo --display drm --device "$dev" 2>&1)
        fi
        rc=$?
        vld="no"
        printf '%s\n' "$out" | grep -q "VAEntrypointVLD" && vld="yes"
        driver=$(printf '%s\n' "$out" | sed -n 's/^[[:space:]]*vainfo:[[:space:]]*Driver version:[[:space:]]*//p' | head -n 1 | tr '\t\r' '  ')
        ver=$(printf '%s\n' "$out" | sed -n 's/^[[:space:]]*vainfo:[[:space:]]*VA-API version:[[:space:]]*//p' | awk '{print $1}' | head -n 1)
        printf 'probe=%s\t%s\t%s\t%s\t%s\n' "$dev" "$rc" "$vld" "$driver" "$ver"
    fi
done
