#!/bin/sh

# Helper for ResourceSource.qml: the CPU's current temperature, in °C.
#
#   cpu-temp.sh            one integer on stdout, e.g. "51"
#
# Prints nothing at all (and exits 0) when the machine has no readable CPU
# sensor — a VM, some ARM boards, or a kernel without hwmon. Callers show
# "--" in that case instead of a fake 0°C.
#
# Readings come from /sys/class/hwmon (millidegrees Celsius). The chips that
# actually carry the CPU die are looked at first, in this order:
#
#   coretemp   Intel (tempN_label: "Package id 0", "Core 0", …)
#   k10temp   AMD Zen/Ryzen (tempN_label: "Tctl", "Tccd1", …)
#   zenpower  AMD via the out-of-tree zenpower module (same labels)
#
# Inside a CPU chip the package/die label wins over the individual cores —
# the cores are always a few degrees cooler and none of them stands for the
# whole socket. If no label matches, the hottest reading of that chip is used.
#
# Failing that: acpitz (ACPI thermal zones) and finally the hottest reading
# of any hwmon chip at all, which is what catches laptops whose CPU only
# shows up through the platform driver.

set -u

hwmon_root="${HWMON_ROOT:-/sys/class/hwmon}"

# The highest tempN_input of every chip whose `name` is one of the arguments.
# With no arguments: every chip. Prints nothing when nothing was readable.
hottest_of() {
    wanted="$*"
    best=""
    for chip in "$hwmon_root"/hwmon*; do
        [ -d "$chip" ] || continue
        [ -r "$chip/name" ] || continue
        name=$(cat "$chip/name" 2>/dev/null) || continue
        if [ -n "$wanted" ]; then
            found=0
            for w in $wanted; do
                [ "$name" = "$w" ] && found=1
            done
            [ "$found" = "1" ] || continue
        fi
        for f in "$chip"/temp*_input; do
            [ -r "$f" ] || continue
            v=$(cat "$f" 2>/dev/null) || continue
            case "$v" in ''|*[!0-9]*) continue ;; esac
            if [ -z "$best" ] || [ "$v" -gt "$best" ]; then
                best="$v"
            fi
        done
    done
    [ -n "$best" ] && printf '%s\n' "$best"
}

# The tempN_input of the CPU chip whose label is exactly "$1" ("Package id 0",
# "Tctl", …). Only looks at CPU chips — a matching label on the NVMe would be
# nonsense. Prints nothing and returns 1 when no chip has that label.
labeled_of() {
    want="$1"
    for chip in "$hwmon_root"/hwmon*; do
        [ -d "$chip" ] || continue
        [ -r "$chip/name" ] || continue
        name=$(cat "$chip/name" 2>/dev/null) || continue
        case "$name" in
            coretemp|k10temp|zenpower) ;;
            *) continue ;;
        esac
        for label in "$chip"/temp*_label; do
            [ -r "$label" ] || continue
            lab=$(cat "$label" 2>/dev/null) || continue
            [ "$lab" = "$want" ] || continue
            input="${label%_label}_input"
            [ -r "$input" ] || continue
            v=$(cat "$input" 2>/dev/null) || continue
            case "$v" in ''|*[!0-9]*) continue ;; esac
            printf '%s\n' "$v"
            return 0
        done
    done
    return 1
}

milli=""
milli=$(labeled_of "Package id 0")
[ -n "$milli" ] || milli=$(labeled_of "Tctl")
[ -n "$milli" ] || milli=$(labeled_of "Tdie")
[ -n "$milli" ] || milli=$(hottest_of coretemp k10temp zenpower)
[ -n "$milli" ] || milli=$(hottest_of acpitz)
[ -n "$milli" ] || milli=$(hottest_of)

[ -n "$milli" ] || exit 0

# Millidegrees -> whole degrees, rounded (51000 -> 51, 51500 -> 52).
awk -v m="$milli" 'BEGIN { printf "%d\n", (m + 500) / 1000 }'
exit 0
