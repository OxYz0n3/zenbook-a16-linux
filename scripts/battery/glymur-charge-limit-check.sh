#!/bin/bash
# glymur-charge-limit-check.sh: show the battery charge limit state on the
# Zenbook A16. Read-only: it never writes a threshold or an nvmem cell.
# See patches/battery-charge-limit-20261216/README.md for the test plan.
set -u

BAT=/sys/class/power_supply/qcom-battmgr-bat
USB=/sys/class/power_supply/qcom-battmgr-usb

show() {
	local f=$1
	if [ -r "$f" ]; then
		printf '%-40s %s\n' "${f##*/}" "$(cat "$f" 2>/dev/null)"
	else
		printf '%-40s %s\n' "${f##*/}" "(missing)"
	fi
}

if [ ! -d "$BAT" ]; then
	echo "no $BAT: is qcom_battmgr loaded and the SOCCP GLINK edge up?" >&2
	exit 1
fi

echo "== battery"
for a in status capacity charge_now charge_full energy_now energy_full \
	 charge_control_start_threshold charge_control_end_threshold; do
	show "$BAT/$a"
done

echo "== charger"
show "$USB/online"

echo "== module parameter"
show /sys/module/qcom_battmgr/parameters/charge_end_threshold

echo "== kernel log"
dmesg 2>/dev/null | grep -E 'qcom_battmgr|charge limit|charge end threshold' | tail -n 10 \
	|| echo "(dmesg needs root)"

echo "== PMIC SDAM blocks visible to nvmem"
for d in /sys/bus/nvmem/devices/*; do
	[ -e "$d/nvmem" ] || continue
	case "$(readlink -f "$d/of_node" 2>/dev/null)" in
	*nvram@*) ;;
	*) continue ;;
	esac
	echo "-- ${d##*/} ($(basename "$(readlink -f "$d/of_node")"))"
	if [ -r "$d/nvmem" ]; then
		od -An -tx1 -v "$d/nvmem" | sed 's/^/   /'
	else
		echo "   (needs root)"
	fi
done
