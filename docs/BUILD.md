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
