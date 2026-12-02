# Build

## Side-load on device

For direct sideloading to a watch, the file MUST be a `.prg` produced by the
"build for device" flow — NOT a `.iq` file. The `.iq` cannot be used for
sideloading.

Example:

```
monkeyc -d <device> -f monkey.jungle -o <app>.prg -y developer_key.der -w
```

Builds are **throwaway artifacts** — a `.prg` is only useful for sideloading on a
watch, a `.iq` only for the local simulator. Write them to a scratch folder (for
example `%TEMP%\opencode\`): `*.prg`, `*.iq` and `bin/` are already ignored by
`.gitignore`, so no build output is ever committed, and no `.prg` on disk is a
reference for anything.

A `.prg` carries the resource set of the device it was built for, so **it only
starts on that device**: measured on 2026-11-27, a `.prg` built with
`-d epix2pro51mm` was sideloaded onto the Edge and the field simply never
started — no error anywhere, only the journal left by the previous run on the
device. The sideloaded campaign build is `-d edgeexplore` (the device that hosts
the field); the epix only receives ANT+ and records, it does not run the field.

Build with the SDK referenced in `docs/HANDOFF-NOUVELLE-SESSION.md` §1 (currently
`connectiq-sdk-win-9.3.0-2026-10-20-95888f262`). Measured sizes only compare at
the same SDK version — changing SDK shifts them (~200 B here).

## Two binaries: the 32 KB products

A data field must fit the memory reserved for the `datafield` app type on every
product declared in `manifest.xml`. That reserve is 32 768 B on 22 of them (enduro,
fenix6, fr55, fr245, instinct2*, venus*, legacy*, vivoactive3m/4/4s, d2air,
fenixchronos, …) and the published field measured **34 867 B** there. So those
products compile a build **without the ANT+ block**:

- `AntBridge.mc`, `AntChannel.mc`, `AntPages.mc` — classes, constants and their
  `(:test)` functions — carry the annotation `(:antx)`;
- `source/AntBridgeNo.mc` is `(:noantx)`: the same class name, the same calling
  surface, empty bodies, `isSupported()` false;
- `monkey.jungle` keeps the two apart: `base.excludeAnnotations = noantx`, and one
  `<product>.excludeAnnotations = antx` line per product that does not fit. Only one
  class named `AntBridge` exists in any given binary, so callers
  (`EbikeField`, `BleManager`) do not change.

What a 32 KB product therefore loses: the ANT+ bridge, the device journal (the
`HB`/`TRY`/`OPEN` lines live inside the bridge — only the `APP` marker remains, and
it prints no `bridge=` field), and the « ANT+ Bridge » row of the settings menu.
BLE display, demo mode and `.FIT` developer fields are untouched, as is the search
screen. The `cfgBridge` property stays declared in `resources/settings.xml`: it is
still listed by the phone app on those watches and does nothing there.

The list of excluded products is **measured, not inferred**. The SDK's own table
(`com/garmin/monkeybrains/devices/devices.xml` in `monkeybrains.jar`) gives the
limit per product, but the same sources reach 35 030 B on `fr55` and 25 408 B on
`instincte40mm` at the same 32 768 B limit — so a table-based rule would strip the
bridge from three products that fit. Two audits, two questions — and they are not
interchangeable: an audit of the shipped configuration cannot justify the block,
because an excluded product is small *by construction*. What the block answers is
the counterfactual, “would this product fit **with** the bridge”, and only
`--bridge` measures that:

```
# 1. which products would NOT fit with the bridge — this is what the block lists
python tools/memory-audit.py --bridge --out %TEMP%\gate-bridge.csv        # ~15 min
python tools/memory-gate.py --audit %TEMP%\gate-bridge.csv --write --today 2026-12-02
python tools/memory-gate.py --audit %TEMP%\gate-bridge.csv --check

# 2. does everything we publish fit as configured? must report 0 over, 0 failures
python tools/memory-audit.py --out %TEMP%\gate.csv
```

`--bridge` writes a throwaway `monkey.audit.jungle` (gitignored) with the
per-product lines stripped, keeping `base.excludeAnnotations = noantx` — without it
both `AntBridge` variants would compile together. Cheaper form of the same proof,
used when only the sources changed: run 2 over all products (any product that would
fail *with* the bridge shows up there as DEPASSE), plus `--bridge --only <the
excluded ids>` to confirm each still needs its exclusion.

`memory-audit.py` builds every product in the manifest and reports the `Total:` of
`--build-stats 0`, the same number the compiler quotes in “PRG generated exceeds the
memory limit of app type 'datafield' … N bytes used out of M available”.
`memory-gate.py` writes the marked block in the jungle from that measurement, and
lists as a comment the products whose limit is small but which still fit — they keep
their bridge and are where the room will run out first. Replay both after any change
of SDK, of sources that moves the size, or of the product list; `--check` before
submitting. Never edit the block by hand.

Both variants must compile: `-d edge1060 -t -l 2` (bridge variant, full test code)
and `-d enduro -t -l 2` (excluded variant). If the second one fails with
“Undefined symbol ':AntBridge'”, an annotation is missing somewhere in the
`(:antx)` set — the test functions of those files must be excluded with their
classes. Measured 2026-12-02: `enduro` 34 867 B → 26 021 B; Edge/epix/fenix7-and-up
binaries unchanged.

## Local simulator

For the simulator, use `.iq` builds. The `.iq` files in `bin/` are for that
purpose.

`monkeydo` does not start the simulator: start `bin\simulator.exe`, wait ~25 s,
then run it. And for a **data field**, the simulator needs an activity session
already running with the field on screen: measured on 2026-11-27, pushing a data
field to a freshly started simulator hung for more than 10 minutes and produced
no output at all, while the same push against a simulator with an activity
started ran immediately. Until that session exists, the simulator keeps executing
the program it installed earlier, so test results and journal lines describe that
older build — check with a marker only the new build can print (a renamed test,
or a value of a changed constant in a log line) before believing a `PASSED`.

What the simulator's ANT layer does and does not show: it opens channels and runs
the page builders, so `TRY`/`OPEN` lines, page bytes and the emitted values are
real; it never reports a transmission confirmation or a receive event
(`ack=0 rf=0 rd=0` on every line), so it says nothing about what a receiver
hears.

Bench H (docs/HANDOFF-ANT-BRIDGE.md section 19) runs the field in demo mode with the bridge
alive. On an Edge Explore a data field's options menu never opens (re-measured 2026-11-28) and
the Garmin Connect Mobile app-settings editor does not list a sideloaded app (measured
2026-11-28), so bench builds ship **demo mode as the default** (`cfgDemo` default true, to be
restored to false at the strip commit - section 19.3). No toggle needs touching: ride ~3 min
with the bike unpowered - demo feeds the model, the draw pump (`onIdleBeat`) feeds the bridge,
no BLE is involved.
The device journal (`E:\GARMIN\Apps\LOGS\MGUDASH.TXT`) is never created by the runtime: the
SDK's Testing-and-Debugging page is explicit - "These log files are not automatically created,
so they must be manually created on the device and named to match the name of the app's
corresponding PRG file." After every sideload create it empty
(`New-Item -ItemType File E:\GARMIN\Apps\LOGS\MGUDASH.TXT`); to zero it, truncate
(`Clear-Content`), never delete - deleting silently loses the whole ride's journal (the two
bench-G rides of 2026-11-28 have no journal left: never written, or destroyed by a later
sideload's `Remove-Item` - the zero command was not logged either time). Absence of the file
is also the intended production state: without it `System.println` writes nothing, so a
released install leaves no stray log file behind - do not add file creation to the app itself.
It rotates at ~5 kB, roughly **4 minutes** of
HB lines: mount the Edge (`E:`) immediately after the test, before anything else writes to the
journal. Measured 2026-11-28: after a rotation the fresh TXT received one line and then went
silent while the field kept running (the .FIT proves the stream continued) - rotation can dry
up the flow, so never plan a ride that reaches rotation.
