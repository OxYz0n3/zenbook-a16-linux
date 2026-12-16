# Configurable battery charge limit (first version, not yet booted)

Goal: the Zenbook A16 stops charging at a chosen limit (such as 80%) on every boot, without a
userspace service, and ideally also while the laptop is powered off.

Apply `series` on top of the [stable queue](../stable/README.md)
(`v7.3.8` + 215 patches, tree `5bf78faaa54c`) and merge
[config.fragment](config.fragment) into the config. It is kept out of
`patches/stable/series` so the pinned tree identity and `replay.py` stay
valid until it has been booted.

Validation so far: the patch applies to `qcom_battmgr.c` and `Kconfig`
after `0059` and `0078`. **It has not been compiled or booted.**

## How charge limiting works on this laptop

There is no `asus-wmi` on this Arm laptop. The charge limit goes through the
Qualcomm battery manager firmware, not the ASUS EC:

```
sysfs charge_control_end_threshold
  -> qcom_battmgr (BATTMGR_CHG_CTRL_LIMIT_EN, opcode 0x48: enable, target_soc, delta_soc)
  -> pmic_glink over the SOCCP GLINK edge
  -> battery manager firmware, which drives the PMIC charger
```

`qcom-battmgr-bat` already exposes `charge_control_start_threshold` and
`charge_control_end_threshold` on the current kernels (glymur uses the
x1e80100 variant). The A16 EC driver has no charge-limit command.

### Where the value is stored

Upstream (`qcom_battmgr_charge_control_thresholds_init()`) only **reads** the
limit back at probe, from three PMIC SDAM nvmem cells on the `pmic-glink` node:
`charge_limit_en`, `charge_limit_end`, `charge_limit_delta`. On X1E these sit in
PMK8550 SDAM 15 (`0x7e00`) at offsets `0x73`, `0x75`, `0x76`. Linux never writes
them; the firmware does. Qualcomm (Fenglin Wu) says the values stay in that
nvmem until the battery is unplugged or drained, so SDAM, which the PMIC keeps
powered from the battery, is the persistent store.

On ASUS laptops that does not hold in practice: on the X1E Vivobook S15 the
values read 0 after every reboot, Windows to Linux and Linux to Linux. The
A16 is likely to behave the same way. The cause is unknown: UEFI may clear
it, or Windows may rewrite it on every boot.

The A16 device tree has no charge-limit SDAM cells, and `pmk8850.dtsi` only
describes SDAM 2. The glymur offsets are unknown, so this version does
**not** add nvmem cells. A wrong cell could make `qcom_battmgr` fail to probe
(`delta >= end` returns `-EINVAL`), which would take battery, Type-C and
DP alt-mode down with it.

## What the patch does

- Adds the `qcom_battmgr.charge_end_threshold` module parameter (55 to 100,
  0 = no limit). Its build-time default is
  `CONFIG_BATTERY_QCOM_BATTMGR_CHARGE_END_THRESHOLD`, 0 (no limit) in
  [config.fragment](config.fragment), so a kernel built with it charges
  normally until a limit is set.
- Sends that end threshold to the firmware every time the battery manager
  service comes up: at boot and after a SOCCP restart. Charging resumes 5%
  below it (75% for an 80% limit).
- Logs `charge limit set: stop at 80%, resume below 75%`.

## Changing the limit

| Where | How | Lasts |
|---|---|---|
| Running system | `echo 70 > /sys/module/qcom_battmgr/parameters/charge_end_threshold` | until reboot, applied at once |
| Every boot | `options qcom_battmgr charge_end_threshold=70` in `/etc/modprobe.d/`, then rebuild the initramfs (`qcom_battmgr` loads from it) | persistent |
| Every boot | `qcom_battmgr.charge_end_threshold=70` on the kernel command line | persistent |
| Build | `CONFIG_BATTERY_QCOM_BATTMGR_CHARGE_END_THRESHOLD` | default for that kernel |

`scripts/battery/glymur-charge-limit-set.sh 70` does the first two rows in one
step. Writing 0 at runtime lifts the limit at once (end threshold 100%). The
standard `charge_control_start_threshold` / `charge_control_end_threshold`
attributes still work for desktop tools such as GNOME, KDE and upower. They
take over until the parameter is written again, but they are not kept
across a reboot.

## Assumptions to check on the machine

1. The glymur battery manager accepts opcode `0x48` the same way X1E does.
   The sysfs attributes are already exposed, but nobody has recorded a write
   on the A16 yet (it was held under the "ask before EC writes" rule).
2. The limit holds while the laptop is **powered off**. When the SoC is off,
   the battery manager firmware is not running. Charging then depends on the
   PMIC and UEFI, which may or may not honour the SDAM value. Nothing in this
   patch can change that; it has to be measured.
3. The limit holds across sleep (s2idle). It should, since the firmware
   keeps running, but it has not been checked.

## Hardware test

`scripts/battery/glymur-charge-limit-check.sh` reads the current state and
writes nothing. Use it for each step:

1. Boot the kernel with the patch and `qcom_battmgr.charge_end_threshold=80`, at below 75% charge, on USB-C power.
   Expect the dmesg line, `charge_control_end_threshold = 80`, and charging.
2. Leave it on until it passes 80%. Expect `status` to go to
   `Not charging` at about 80%.
3. Off-state test: discharge to about 60%, shut down, leave it on the
   charger for long enough to pass 80% (about 1 to 2 hours), boot, and read
   the charge before the battery manager has run for long. Above 80% means
   the cap does not hold while off.
4. Dump the PMIC SDAM blocks before and after step 1 to find where the
   glymur firmware keeps the limit (`/sys/bus/nvmem/devices/*sdam*`, only
   those described in the DT are visible). If a block changes, it can be
   wired up with nvmem cells in a later version.
