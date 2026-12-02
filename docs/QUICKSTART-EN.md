# MGU Dashboard — Quick Start Guide

An **unofficial** Connect IQ data field for e-bikes (Pinion MGU motor): arc-shaped power gauge, Motor / Cadence / Assist band, Battery / Range band, bike name at the bottom. Connects automatically.

> Note: this data field uses the Sigma protocol to connect to your eBike. To enable it, the eBike must have been connected at least once to the FIT Maintenance Tool at a specialist shop or to the FIT E-Bike Control app.

## Install

- **Phone (recommended)**: Garmin Connect ▸ **Connect IQ Store** ▸ **MGU Dashboard** ▸ **Install** ▸ pick your watch.
- **Computer**: connect.garmin.com ▸ Connect IQ Store ▸ Install.

## Add to an activity

- **On the watch**: activity ▸ middle button ▸ **Data Screens** ▸ **Add** ▸ **Connect IQ** ▸ MGU Dashboard.
- **Phone**: Garmin Connect ▸ **More** ▸ activity ▸ **Data Screens** ▸ **Add** ▸ Connect IQ ▸ MGU Dashboard.

## Settings

Activity ▸ **Activity Settings** ▸ **Connect IQ Fields** ▸ **MGU Dashboard**.

- **Demo mode**: simulated data, no bike.
- **ANT+ Bridge**: re-emits the bike's data (power, cadence) as an ANT+ signal so the device records it in its own standard fields. **Off by default**; turn it on if you want those fields in your activity.
- **Labels**: each metric's name (on by default).
- **Metrics**: Motor, Cadence, Assist, Battery, Range — show or hide. The gauge is always shown.
- **FTP**: **Auto** by default, your Garmin profile FTP (else 200 W). The gauge scale is **2× FTP**; otherwise a manual value from 60 to 400 W.

## Recording

Continuous (power, cadence, assist, battery, range), plus summary and per lap, in Garmin Connect.

## Using two devices (with the ANT+ Bridge)

The ANT+ Bridge lets a first device connected to the MGU re-broadcast the data as wireless sensors to a second device (for example a bike computer), which records them in its native fields.

1. **Two supported devices**: both must be Garmin devices on the MGU Dashboard compatibility list.
2. **Install MGU Dashboard on only one of the two.** Observed: if both run the data field, both try to connect to the bike over Bluetooth at the same time and the connection becomes unstable. Let only one device stay connected to the bike; the ANT+ Bridge feeds the second one.
3. **Configure and start the data field**: add it to an activity's data screens, turn on the **ANT+ Bridge** (off by default) in **Settings ▸ Connect IQ Fields ▸ MGU Dashboard**, then start the activity.
4. **On the second device, pair the two sensors** re-broadcast by the first one: an e-bike **power** sensor (*bike power* type) and an **LEV** sensor (*light electric vehicle* type).
   - Note: power sensors are not supported on some entry-level Garmin devices (e.g. Edge Explore in the e-bike profile: the power sensor pairing is refused). In that case only the LEV sensor can be paired: battery and range are recorded, power and cadence are not.
5. **On the second device, start an activity and configure the native Garmin fields** you want to see (power, cadence, battery…): those two "sensors" feed them.

## Troubleshooting

- "Scanning…" all the time: move closer, motor on.
- "Waiting…": restart the activity or power-cycle the motor.
- No pairing: bike already paired, or forget it in the watch's Bluetooth settings.
- Data dropping out, unstable connections: does a second device have MGU Dashboard? The bike does not handle two Bluetooth connections at once — remove the data field from the second device (see "Using two devices").
- Needle pinned at the top: "Auto" FTP too low, pick a value.
- No bike, or white screen in the simulator: turn **Demo mode** on, then off.