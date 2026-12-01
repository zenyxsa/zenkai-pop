# The CPU & RAM pill's icons

The bar's CPU & RAM pill (Settings > Bar > CPU & RAM, `bar.resources`) shows the figures, each
with an icon and no word beside it, so the icon is the only thing that says which is which.
Its popup shows CPU and RAM on plates labelled CPU and RAM, and the temperature on its own
keycap.

| Figure | Icon | Material name |
|---|---|---|
| CPU % | a chip, always the same | `memory` |
| CPU °C | a thermometer (only on machines with a sensor) | `device_thermostat` |
| RAM % | a pie that fills as the memory does, in six steps | `clock_loader_10` … `clock_loader_90` |

The CPU/RAM rules are in `zenkaipop/modules/common/functions/LoadGlyphs.js` (`cpu()`,
`ram(pct)`), shared by `modules/zenkai/bar/ResourceIndicator.qml` (the pill, lying and
standing) and `ResourcePopup.qml` (the plates).

## Why this way round

It used to be the other way: CPU had the stepping pie and RAM the chip. Material's name for
the chip is `memory`, which is how it got to RAM, but the picture is a processor (the shell's
own `IconMap.js` maps it to `cpu` for the other icon set). A pie that fills reads as "how
full", which is the question for memory. With no words on the bar, "CPU 9 %, RAM 21 %" read
as the opposite (issue [#168](https://github.com/zenyxsa/zenkai-pop/issues/168)).

## The pie's steps

Material Symbols Rounded only has the `clock_loader` pie in six steps (10, 20, 40, 60, 80,
90), so the percent snaps to the closest one, with the switch at the midpoints 15, 30, 50,
70 and 85. Either icon turns red when its figure passes the alert threshold set in
Settings > Bar (85 % by default).

## The temperature

The thermometer sits right after the CPU figure it belongs to, in both the lying and the
standing pill, and reads whole degrees: `57°`. It is **not** a pie — a die temperature is not
a share of anything, so a filling pie would lie about it. It turns red at its own threshold
(Settings > Bar > CPU temp alert at, 85 °C by default, off at 0).

Where it comes from: `zenkaipop/scripts/system/cpu-temp.sh`, run by
`services/ResourceSource.qml` on the same 5 s timer as the `/proc` reads. The script walks
`/sys/class/hwmon` and picks, in order:

1. the `Package id 0` label on an Intel `coretemp` chip, or `Tctl` / `Tdie` on an AMD
   `k10temp` / `zenpower` chip — the label that stands for the whole die, rather than a
   core that happens to be a few degrees warmer;
2. otherwise the hottest reading of any of those CPU chips;
3. otherwise `acpitz`;
4. otherwise the hottest reading of any chip at all.

On a machine with no readable sensor (a VM, some ARM boards) the script prints nothing and
the pill simply drops the figure — no `0°` placeholder, and no `·` left dangling in the
hover tag.

`node zenkaipop/tests/resource-test/cpu_temp_test.js` exercises the script against fake
hwmon trees (each step of the order above) and checks both QML files.
`node zenkaipop/tests/resource-test/load_glyphs_test.js` checks the icon rules and the two
CPU/RAM pairings.
