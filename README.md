# UV-K5 / UV-K6 "Everyone" firmware by jawsome1

Custom firmware for the Quansheng UV-K5, UV-K5(8) and UV-K6, with an easy Windows installer.
Based on [F4HWN's firmware v4.3](https://github.com/armel/uv-k5-firmware-custom).

> **Not for the UV-K5 V3 or UV-K1.** They use different hardware.
> Changing firmware is at your own risk. There is no warranty. Tested on one UV-K6 with Windows 11.

## What it does
- Spectrum view and FM broadcast radio in one build
- Faster scanning, with three speeds
- Channel names instead of frequencies
- Optional 6-digit login at power on
- Your name or callsign on the start screen
- Channel list for the Tulsa, Oklahoma area: ham repeaters, space station, weather, aircraft, marine, CB, FRS/GMRS, MURS and HF from 18 MHz (listening)

## Transmitting
It transmits only on the 2 meter (144-148 MHz) and 70 cm (420-450 MHz) US ham bands, and the
installer leaves transmit **off** until you turn it on. You need an amateur radio licence to use it.
Everything else is listen only. Please don't ask for a version that transmits elsewhere.

Outside the US, check your own band limits first. Rules about listening differ too, and it's up to you to follow them.

## Install
1. Download `UV-K5-Easy-Install.zip` from the Releases page.
2. Unzip it, open `READ ME.html` and follow the steps.

You need a Windows PC and a two-pin USB programming cable. The installer saves a backup first.

## Build it yourself
Run the "Build Firmware" workflow on GitHub, or with Docker:

    BASE=alpine:3.22 ./compile-with-docker.sh everyone

## Credits and licence
This builds on work by [F4HWN (armel)](https://github.com/armel/uv-k5-firmware-custom),
[egzumer](https://github.com/egzumer/uv-k5-firmware-custom),
[DualTachyon](https://github.com/DualTachyon/uv-k5-firmware) and many others.
Licensed under the [Apache License 2.0](LICENSE). See [CHANGES.md](CHANGES.md) for what is different here.

This is a hobby project. It isn't connected to or endorsed by Quansheng, F4HWN, or any agency or club in the channel list.
