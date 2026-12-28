# Fujilink

<img src="brand/icon_1024.png" width="120" alt="Fujilink's icon: a fish on a plaque, sending a signal">

[![verify](https://github.com/cedarcreeks/Fujilink/actions/workflows/verify.yml/badge.svg)](https://github.com/cedarcreeks/Fujilink/actions/workflows/verify.yml)
[![downloads](https://img.shields.io/github/downloads/cedarcreeks/Fujilink/total?label=downloads&color=2f81f7)](https://github.com/cedarcreeks/Fujilink/releases)

Copies photos and films from a Fujifilm camera to a Mac, over the camera's own Wi-Fi. What XApp does on a phone.

**It only reads.** Fujilink cannot delete, rename, format, change a setting or a recipe, set the clock or touch the firmware:
it has no way of saying it. The orders it knows are a closed list of twelve, and before any byte reaches the camera a second,
separate list checks it again ([what it says to the camera](docs/PROTOCOL.md)). On the Mac it runs in macOS's sandbox, has no
account and never goes to the internet ([security](SECURITY.md)).

> **0.2, tried with one real camera**, an X-T30 II: photos and films arrive whole, at 2.7 MB/s (8 s a photo), which is what the
> camera's Wi-Fi gives.

<img src="docs/img/window.png" width="720" alt="The window with the photos on the card, five of them chosen">

## Install

macOS 13 or later, Apple Silicon or Intel.

1. Download [**Fujilink.dmg**](https://github.com/cedarcreeks/Fujilink/releases/latest/download/Fujilink.dmg), open it and drag
   **Fujilink** onto the **Applications** folder beside it.
2. The first time, macOS stops it (*"Fujilink" Not Opened*), because it is free and not registered with Apple: click **Done**,
   open **System Settings → Privacy & Security**, scroll down to the line about Fujilink and click **Open Anyway**. After that it
   opens like any other app.

## How to use it

1. On the camera: ▶ with a photo on the screen, MENU/OK, **WIRELESS COMMUNICATION** (in that menu, not in SET UP).
2. On the Mac: in the Wi-Fi menu, choose the network that starts with **FUJIFILM**.
3. In Fujilink: **Connect**, and OK on the camera if it asks.

Choose photos and press **Copy**, or press **Copy new** for everything that is not on the Mac yet. They go to
`Pictures/Fujilink`, all together and with the camera's names. The boxes **JPEG**, **RAF** and **Films** show or hide each kind;
what is hidden is neither chosen nor copied. A photo is checked before it gets its name, and nothing on the
Mac is ever replaced.

The camera's numbers go back to 0001 after 9999. When a different photo has a name that is already taken, its date is added:
`DSCF0001_2026-12-22.JPG`. To know which photos it already has, Fujilink does not trust the name: it notes on each copy (in an
attribute of the file, not in the photo) what the camera said of it.

**If the camera leaves in the middle** (it goes to sleep, or the Wi-Fi drops), Fujilink waits for it and goes on by itself: the photo that
was arriving continues where it was, and what you had chosen is still chosen, even if you have taken more photos meanwhile.

- While the Mac is on the camera's network it has no internet.
- For full-size photos, **RESIZE IMAGE FOR SMARTPHONE** must be off on the camera. Fujilink warns when a photo arrives smaller.
- The first time, macOS asks whether Fujilink may find devices on the local network. It needs a yes.

## Cameras

Written for the **X-T30 II**. Other X and GFX cameras with a button or menu for WIRELESS COMMUNICATION speak the same language,
with differences that the program detects. Those that pair with the phone over Bluetooth (X100VI, X-T30 III) hide their network and only
give its password to the phone: not yet.

| camera | JPEG | RAF | film |
|---|---|---|---|
| X-T30 II | yes, whole | no: it refuses | yes, whole (MP4) |

If you try yours, [say how it went](https://github.com/cedarcreeks/Fujilink/issues/new?template=camera.yml).

**RAF files.** The X-T30 II counts them and answers "access denied" when asked for one
([what was tried](docs/PROTOCOL.md)). It is the camera's own answer: no permission on the Mac changes it. Fujilink says how many
files the camera keeps; to copy them, a cable or a card reader. If your camera does give them over its Wi-Fi, Fujilink lists and
copies them.

## From the terminal

```bash
fujilink-cli look                # introduces itself, reads what the camera says of itself, and leaves
fujilink-cli list
fujilink-cli copy ~/Pictures/Trip
```

`--simulate` uses a camera that is not there, also with the window: `swift run Fujilink --simulate`. Every session leaves its log in `~/Library/Logs/Fujilink`.

## Building it

macOS 13 or later, with the Command Line Tools (`xcode-select --install`); Xcode is not needed, and there is nothing else to download.

```bash
git clone https://github.com/cedarcreeks/Fujilink.git && cd Fujilink
bash scripts/package.sh          # leaves it in build/Fujilink.app
bash scripts/verify.sh --app     # all the checks, about a minute
```

A change that adds an order to what the camera may hear needs a reason, its place in both lists and in `docs/PROTOCOL.md`, and
does not go in if the order writes.

MIT License. [Not affiliated with FUJIFILM](NOTICE.md), nor with other projects called FujiLink.
