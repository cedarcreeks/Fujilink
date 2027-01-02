# Fujilink

<img src="brand/icon_1024.png" width="120" alt="Fujilink's icon: a fish on a plaque, sending a signal">

[![verify](https://github.com/cedarcreeks/Fujilink/actions/workflows/verify.yml/badge.svg)](https://github.com/cedarcreeks/Fujilink/actions/workflows/verify.yml)
[![downloads](https://img.shields.io/github/downloads/cedarcreeks/Fujilink/total?label=downloads&color=2f81f7)](https://github.com/cedarcreeks/Fujilink/releases)

[![Website: cedarcreeks.github.io/Fujilink](https://img.shields.io/badge/website-cedarcreeks.github.io%2FFujilink-8d4f2c?style=for-the-badge)](https://cedarcreeks.github.io/Fujilink/)
[![Web en español](https://img.shields.io/badge/web-en%20espa%C3%B1ol-8d4f2c?style=for-the-badge)](https://cedarcreeks.github.io/Fujilink/es/)

**[See it on its website](https://cedarcreeks.github.io/Fujilink/)**: a film of it working, pictures, how fast it is and what it works with.

Copies photos and films from a Fujifilm camera to a Mac, over the camera's own Wi-Fi: what XApp does on a phone. And also
with the camera on its cable or the card in the Mac, RAF files included.

**It only reads.** Fujilink cannot delete, rename, format, change a setting or a recipe, set the clock or touch the firmware:
it has no way of saying it. The orders it knows are a closed list of twelve, and before any byte reaches the camera a second,
separate list checks it again ([what it says to the camera](docs/PROTOCOL.md)). On the Mac it runs in macOS's sandbox, has no
account and never goes to the internet ([security](SECURITY.md)).

> **Tried with one real camera**, an X-T30 II: photos and films arrive whole, over its Wi-Fi at 2.7 MB/s (8 s a photo), which is what it
> gives, and by cable with the RAF files too. What is marked *not tried* below has passed its tests with cameras that are not real, and waits
> for somebody who has one.

<a href="https://cedarcreeks.github.io/Fujilink/"><picture><source srcset="docs/img/choosing_en_dark.webp" media="(prefers-color-scheme: dark)"><img src="docs/img/choosing_en.webp" width="720" alt="The window with the photos on the card, five of them chosen"></picture></a>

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

**By cable, or with the card in the Mac.** Connect the camera with **CONNECTION MODE** in **USB CARD READER** (in its menu's
CONNECTION SETTING or network and USB settings), or put the card in the Mac: a button with its name appears, and the rest is the same.
It is the fastest way, it needs no Wi-Fi, and the RAF files come too. **Copy new** knows what had come over Wi-Fi and
does not bring it again. Nothing is written on the card. A film that macOS cannot open, for instance one cut by an empty
battery, does not appear: look for it on the card with the Finder.

<picture><source srcset="docs/img/card_en_dark.webp" media="(prefers-color-scheme: dark)"><img src="docs/img/card_en.webp" width="720" alt="The same window by cable: every photo beside its RAF, three RAF files chosen, and two films with their length"></picture>

**Where you took them.** If your phone or watch kept the way you went, press **Add places…** and choose its GPX file: the photos that Fujilink has copied
to that folder get the place where you were when you took each one. In a JPEG it goes in some empty room that the camera leaves in the photo's notes: the length
of the file, the image and Fujifilm's own notes do not change. For RAF and HEIF it goes in a file beside the photo (`.xmp`), the kind that Lightroom and other
programs read with a RAW file (not tried yet with any of them).
Photos that already have a place are not touched, and neither is the camera, which does not need to be connected. It works with the camera's clock and time
zone: if the clock is wrong, the places will be too.

**If the camera leaves in the middle** (it goes to sleep, the Wi-Fi drops, or the cable comes out), Fujilink waits for it and goes on by itself: the photo that
was arriving continues where it was, and what you had chosen is still chosen, even if you have taken more photos meanwhile.

- The first time, over Wi-Fi, the camera tells of its files one by one: some two minutes for 900. Fujilink remembers the last card (names
  and dates, on your Mac), so the next time the list and its filters are there at once.
- While the Mac is on the camera's network it has no internet.
- For full-size photos, **RESIZE IMAGE FOR SMARTPHONE** must be off on the camera. Fujilink warns when a photo arrives smaller.
- The first time, macOS asks whether Fujilink may find devices on the local network. It needs a yes.

## Cameras

Written for the **X-T30 II**. Other X and GFX cameras with a button or menu for WIRELESS COMMUNICATION speak the same language,
with differences that the program detects. Those that pair with the phone over Bluetooth (X100VI, X-T30 III) hide their network and only
give its password to whom they know. *Cameras that pair by Bluetooth* pairs the Mac with them, asks them to turn it on and tells you
the network and the password; not tried with a real camera yet.

| camera | JPEG by Wi-Fi | film by Wi-Fi | RAF by Wi-Fi | by cable |
|---|---|---|---|---|
| X-T30 II | yes, whole | yes, whole (MP4) | no: it refuses | yes, RAF too |

If you try yours, [say how it went](https://github.com/cedarcreeks/Fujilink/issues/new?template=camera.yml).

**RAF files.** The X-T30 II counts them and answers "access denied" when asked for one
([what was tried](docs/PROTOCOL.md)). It is the camera's own answer: no permission on the Mac changes it. Fujilink says how many
files the camera keeps; to copy them, the cable or the card, which Fujilink also reads. If your camera does give them over its Wi-Fi, Fujilink lists and
copies them.

There is one way more (*not tried*). Cameras up to 2022 have **PC AUTO SAVE**, which sends the photos, RAF included, to a computer that is
on the same Wi-Fi network as the camera; at home, yours. In Fujilink, open *RAF by Wi-Fi, with the camera's PC AUTO SAVE* and press
**Wait for the camera**. The first time, the camera has to register the Mac, which is called *Fujilink*: SET UP → CONNECTION SETTING → PC
AUTO SAVE → PC AUTO SAVE SETTING. After that, ▶, MENU/OK, **PC AUTO SAVE**, and the photos appear, without miniatures.

## From the terminal

```bash
fujilink-cli look                # introduces itself, reads what the camera says of itself, and leaves
fujilink-cli list
fujilink-cli copy ~/Pictures/Trip
fujilink-cli cards                                       # the cards and cameras connected to the Mac
fujilink-cli copy ~/Pictures/Trip --card "X-T30 II"      # from one of them
fujilink-cli copy ~/Pictures/Trip --auto-save            # waits for a camera to send them (not tried)
```

`--simulate` uses a camera that is not there, also with the window: `swift run Fujilink --simulate`. Every session leaves its log in `~/Library/Logs/Fujilink`.

## Building it

macOS 13 or later, with the Command Line Tools (`xcode-select --install`); Xcode is not needed, and there is nothing else to download.

```bash
git clone https://github.com/cedarcreeks/Fujilink.git && cd Fujilink
bash scripts/package.sh          # leaves it in build/Fujilink.app
bash scripts/verify.sh --app     # all the checks, about a minute
bash scripts/card_test.sh        # a made-up card, read through macOS as a real one
```

A change that adds an order to what the camera may hear needs a reason, its place in both lists and in `docs/PROTOCOL.md`, and
does not go in if the order writes.

MIT License. [Not affiliated with FUJIFILM](NOTICE.md), nor with other projects called FujiLink.
