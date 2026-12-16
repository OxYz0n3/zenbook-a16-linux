#!/bin/bash
# glymur-charge-limit-set.sh: set the Zenbook A16 battery charge limit.
#
#   glymur-charge-limit-set.sh 80     stop charging at 80%, resume below 75%
#   glymur-charge-limit-set.sh 0      no limit
#   glymur-charge-limit-set.sh        show the current setting
#
# Needs the qcom_battmgr patch in patches/battery-charge-limit-20261216.
# It applies the limit now through the module parameter, and keeps it for
# the next boots in modprobe.d. qcom_battmgr loads from the initramfs on
# this laptop, so rebuild the initramfs afterwards for the boot-time value
# to change. Until then the next boot uses the old value or the build default.
set -eu

PARAM=/sys/module/qcom_battmgr/parameters/charge_end_threshold
CONF=/etc/modprobe.d/zenbook-a16-charge-limit.conf

if [ $# -eq 0 ]; then
	printf 'now:       %s\n' "$(cat "$PARAM" 2>/dev/null || echo '(parameter missing: is the patched kernel running?)')"
	printf 'at boot:   %s\n' "$(sed -n 's/.*charge_end_threshold=\([0-9]*\).*/\1/p' "$CONF" 2>/dev/null || true)"
	exit 0
fi

limit=$1
case "$limit" in
''|*[!0-9]*) echo "usage: $0 [0 | 55-100]" >&2; exit 2 ;;
esac
if [ "$limit" -ne 0 ] && { [ "$limit" -lt 55 ] || [ "$limit" -gt 100 ]; }; then
	echo "limit must be 0 (no limit) or 55-100" >&2
	exit 2
fi
if [ "$(id -u)" -ne 0 ]; then
	echo "run as root" >&2
	exit 1
fi
if [ ! -w "$PARAM" ]; then
	echo "$PARAM is not writable: is the patched kernel running?" >&2
	exit 1
fi

echo "$limit" > "$PARAM"
printf '# Written by glymur-charge-limit-set.sh\noptions qcom_battmgr charge_end_threshold=%s\n' "$limit" > "$CONF"

echo "charge limit is now ${limit} (0 = none); saved in $CONF"
echo "rebuild the initramfs so the next boot uses it:"
echo "  Arch: mkinitcpio -P    Fedora: dracut -f    Ubuntu: update-initramfs -u"
