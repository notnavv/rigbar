# RigBar

A native macOS app for controlling a **HyperX Alloy Origins Core** keyboard and a **Glorious Model O (wired)** mouse, as a Mac stand-in for HyperX NGENUITY and Glorious Core, neither of which runs on macOS.

It lives in the menu bar and has a full window, and the same binary doubles as a command-line tool (`rigctl`).

## Features

**Keyboard (Alloy Origins Core)**
- Per-key RGB streamed live from the Mac: Solid, Breathing, Spectrum, Wave, Gradient, Aurora, Plasma, Spiral, Fire, Rain, Scanner, Heartbeat, Starlight, plus Reactive and Ripple, which respond to typing.
- **Custom mode:** stack layers, each with its own pattern, color scheme, key group, blend mode, opacity, speed and size. Ten presets to start from.
- Key highlights, profiles, brightness, and Off / Onboard modes.
- Reconnects on its own after sleep or replugging.
- Turns the keyboard and mouse lights off while the Mac is locked, asleep or has its displays off (Settings → General).

**Mouse (Model O wired)**
- Lighting effects, colors, brightness and speed, written to the mouse's onboard memory. Changes save automatically.
- DPI stages (up to 6) with colors, lift-off distance and debounce.
- A reverse-scroll toggle that flips only the mouse wheel, leaving trackpad natural scrolling alone.
- One-click presets and profiles.

## Requirements

- macOS 26 or later; Swift 6.2 toolchain (Xcode 26)
- **Input Monitoring** permission (macOS treats the mouse's settings channel and typing effects as keyboard input)
- **Accessibility** permission, only for the reverse-scroll toggle

## Build

```bash
./scripts/build-app.sh            # builds build/RigBar.app
./scripts/build-app.sh --install  # also copies it to /Applications
```

macOS ties privacy permissions to an app's signature. With an ad-hoc signature, every rebuild counts as a new app and loses its permissions. To avoid that, create a self-signed **code signing** certificate named `RigBar Local Signing` in your login keychain (Keychain Access → Certificate Assistant → Create a Certificate). The build script uses it automatically when it's there.

## Device pictures

The window shows your keyboard and mouse as photos that light up with your settings. The product photos aren't included in this repo. To add your own:

```bash
swift scripts/make-device-art.swift <keyboard-photo> Assets keyboard --unlit
swift scripts/make-device-art.swift <mouse-photo> Assets mouse
```

The keyboard photo should be a top-down shot with the lights off. The key positions in `KeyboardRender` are tuned for one particular photo, so a different photo may need its geometry adjusted. Without the pictures the app works normally; it just doesn't draw the devices.

## Command line

```bash
bin/rigctl help
bin/rigctl mouse info
bin/rigctl mouse light breathing cyan --speed 2
bin/rigctl kb wave
```

While RigBar is running it keeps streaming keyboard colors, so set its keyboard effect to **Onboard** (or quit it) before using `rigctl kb` commands.

## Credits

The USB protocols come from [OpenRGB](https://codeberg.org/OpenRGB/OpenRGB)'s HyperX Alloy Origins Core and Sinowealth drivers. RigBar is an independent project, not affiliated with HP/HyperX or Glorious.
