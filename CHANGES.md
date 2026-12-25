# Changes from F4HWN v4.3

Modified by jawsome1 in 2026, starting from commit `fbcf26d` of
[armel/uv-k5-firmware-custom](https://github.com/armel/uv-k5-firmware-custom).
Changed source files carry a note at the top.

**Transmit limits**
- The default and FCC settings allow 144-148 and 420-450 MHz only.
- Removed "UNLOCK ALL" and the two 137-174 MHz options.
- Removed the per-channel setting that could bypass the limits.
- An unknown limit value now means no transmit.

**Features**
- Scan speed menu (`ScnSpd`): NORMAL, FAST and TURBO.
- `Login` menu for a 6-digit power-on code.
- Start screen with a sunburst that stays until a button is pressed.
- "Everyone" edition: spectrum view, FM broadcast radio, fast scan and login in one build.

**Tools**
- `package/`: guided Windows installer, settings file, channel list and readme.
- `utils/test-installer.ps1`: runs the installer against a simulated radio.
- `utils/make-package.ps1`: builds the zip.
