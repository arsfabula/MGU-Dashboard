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

## The 32 KB products: not published (measured §44)

A data field must fit the memory reserved for the `datafield` app type on every
product declared in `manifest.xml` — but that reserve is also the **runtime heap
budget**, and the VM itself takes a fixed slice before the app's first
allocation. Measured 2026-12-02 with throwaway probe fields on the Enduro
simulator (docs/HANDOFF-ANT-BRIDGE.md §44): a 918 B field starts; a 20 997 B one
loads then dies `Out Of Memory` on its first `println` — the VM had already taken
`32 768 − 20 997 = 11 771 B`. Our smallest build is 26 049 B code+data, so on a
32 768 B product the heap budget is negative: the simulator answers
`Failed loading application` and not one line of app code runs. No amount of
`excludeAnnotations` fixes that — the `Total:` line of `--build-stats` is a
**compile** gate, not an execution budget.

Decision (partner, 2026-12-02): every product whose `datafield` limit is 32 768 B
was **removed from `manifest.xml`** — `tools/remove-small-products.py` did it, and
`memory-gate.py --check` is now red while any such product is in the manifest.
Published products start at 65 536 B (fr645m), most are 131 072 or 262 144 B.

The two-variant machinery from §43 stays as insurance:

- `AntBridge.mc`, `AntChannel.mc`, `AntPages.mc` — classes, constants and their
  `(:test)` functions — carry the annotation `(:antx)`;
- `source/AntBridgeNo.mc` is `(:noantx)`: the same class name, the same calling
  surface, empty bodies, `isSupported()` false;
- `monkey.jungle` keeps the two apart: `base.excludeAnnotations = noantx`, and one
  `<product>.excludeAnnotations = antx` line per product that does not fit. Only one
  class named `AntBridge` exists in any given binary, so callers
  (`EbikeField`, `BleManager`) do not change.

Zero runtime cost, and if a small product ever returns to the manifest the
mechanism is already measured and proved. No published product currently carries
an `excludeAnnotations = antx` line; the marked block in the jungle is generated
by `tools/memory-gate.py` from the audit — never edit it by hand.

When a product does exclude the bridge, it loses: the ANT+ bridge, the device
journal (the `HB`/`TRY`/`OPEN` lines live inside the bridge — only the `APP`
marker remains, and it prints no `bridge=` field), and the « ANT+ Bridge » row of
the settings menu. BLE display, demo mode and `.FIT` developer fields are
untouched, as is the search screen. The `cfgBridge` property stays declared in
`resources/settings.xml`: it is still listed by the phone app on those watches and
does nothing there.

The publication proof is now one audit — every published product builds the
bridge:

```
# does everything we publish fit as configured? must report 0 over, 0 failures
python tools/memory-audit.py --out %TEMP%\gate.csv            # 114 products, ~15 min
python tools/memory-gate.py --audit %TEMP%\gate.csv --write   # regenerates the block
python tools/memory-gate.py --audit %TEMP%\gate.csv --check   # must be OK
```

`memory-audit.py` builds every product in the manifest and reports the `Total:` of
`--build-stats 0`, the same number the compiler quotes in “PRG generated exceeds the
memory limit of app type 'datafield' … N bytes used out of M available”.
`memory-gate.py` writes the marked block in the jungle from that measurement and
checks the manifest against the SDK table: **red** if any manifest product has a
`datafield` limit of 32 768 B or less (the §44 arithmetic — no exclusion list can
save those), and it flags products whose measured margin under the limit drops
below `VM_HEADROOM = 12 288 B` (the 11 771 B the VM was measured taking, plus
margin): those compile but will never run. Replay after any change of SDK, of
sources that moves the size, or of the product list; `--check` before submitting.
Never edit the block by hand.

If a per-product exclusion is ever reintroduced, the list must stay **measured,
not inferred** — the same sources reach 35 030 B on `fr55` and 25 408 B on
`instincte40mm` at the same 32 768 B limit, so the table alone is not the
measure. The counterfactual audit exists for that: `--bridge` writes a throwaway
`monkey.audit.jungle` (gitignored) with the per-product exclusion lines stripped,
keeping `base.excludeAnnotations = noantx` — without it both `AntBridge` variants
would compile together — and measures every product **with** the bridge. That is
the only way to know what a currently-excluded product would do.

Both variants must still compile, and note the trap: since the small products left
the manifest, `monkeyc` refuses `-d enduro` outright — “Target device id 'enduro'
is not enabled in the application manifest file” — so the no-bridge variant would
quietly stop being compiled by anything. `tools/ant-variant-compile-check.py`
keeps it proved: it writes a throwaway manifest (adds `enduro` + `fr55`, both
gitignored) and jungle, and runs the test build of both variants — `edge1060`
with the bridge, `enduro` without. Measured 2026-12-02 after the removal: with
bridge OK (196 988 B `.iq` tests), without bridge OK (152 012 B `.iq` tests). If
the no-variant run fails with “Undefined symbol ':AntBridge'”, an annotation is
missing somewhere in the `(:antx)` set — the test functions of those files must
be excluded with their classes. Measured 2026-12-02: `enduro` 34 867 B → 26 021 B
with the bridge excluded; Edge/epix/fenix7-and-up binaries unchanged.

One caution on parallelism: `memory-audit.py` chunks run **sequentially**, not as
parallel background jobs. Four concurrent `monkeyc` processes sharing `bin/gen`
produced spurious results (retries, and one real “Undefined symbol” failure that
passes alone); sizes measured in parallel happened to match the sequential audit,
but the sequential run is the proof of record.

## Local simulator

For the simulator, use `.iq` builds. The `.iq` files in `bin/` are for that
purpose. Expected failure, not a bug: this field never loads in the simulator of
a product whose `datafield` limit is 32 768 B — `Failed loading application`,
nothing printed (§44: the module cannot fit the execution budget there). Test the
field in the simulator of a published product (edgeexplore, edge1050, …).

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
