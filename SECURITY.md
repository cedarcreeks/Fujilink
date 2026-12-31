# Security

## Telling us about a problem

Use **Report a vulnerability**, in this repository's *Security* tab: it is private until there is a fix. If Fujilink has done
anything to a camera that it should not, that is always a security problem, whatever the cause: say so there.

## What it protects

**The camera.** Fujilink only reads. What it can say is a closed list of twelve orders, and a second list, written separately,
checks the finished bytes before the only place in the program that writes to the camera ([the two lists](docs/PROTOCOL.md)).
Over Bluetooth, which is only for asking recent cameras to turn
their Wi-Fi on and only when you press the button, it can write four things, one of which stays on the camera: the name of this Mac.
There is no order for deleting, formatting, uploading, taking photos, changing settings or recipes, the clock or the firmware.
The checks try the 65,536 order codes there can be, and a simulated camera that denounces anything else.

By cable, or with the card in the Mac, it is macOS that talks to them, through the interface that Image Capture uses. That interface
can delete and rename. Fujilink makes four requests to it, all in one file: open, miniature, read, close. The checks fail
if any other appears in the code, and a mounted card is compared byte by byte before and after copying it.

**The Mac.** The camera's network is open, so what answers might not be a camera. Everything that arrives is treated as hostile:

- names that could go to another folder are not used, lengths have a limit, and photos that say they are enormous are not opened;
- a file gets its name only once it is whole, and nothing on the Mac is ever replaced. Only if you ask for it, with **Add places…**, a copy made by Fujilink
  changes: the place is written in room that the camera left empty, read again, and put back as it was if it does not read well;
- the app runs in macOS's sandbox: it can go out to the network, be called from it, use Bluetooth if you say yes to macOS, use USB devices, write in Pictures, in the folder you choose and in
  its log, and nothing else. The one for USB is what macOS asks for to see a camera or a card; Fujilink opens only cards and Fujifilm's
  cameras, not telephones nor anything else. The one for being called is for cameras that send their photos (PC AUTO SAVE):
  Fujilink listens only while you have asked it to wait for one, answers only what has the shape of a camera's call and comes from the same
  network, and with three fixed texts.

**You.** No account, no internet, no statistics, no updates by itself: it talks to one address, the camera's, and by cable to none. The list of the last card (names, dates and sizes, no pictures) stays in the Mac's
caches, so that the camera need not tell of it again. The log stays on the
Mac, and does not carry the camera's serial number or identifier, nor your user name. It does carry the names, dates and sizes of
the files, and the camera's model.

## What it does not protect

- Older cameras' Wi-Fi has no password: while it is on, someone near could join it and see the photos, with Fujilink or without it.
  Turn it off when you finish.
- The app is not notarized by Apple yet, so macOS cannot tell you who built it. Until it is, compare the
  download's SHA-256 with the one in its release, or build it yourself from this code.
- The program in the terminal (`fujilink-cli`) does not run in the sandbox: it can write wherever you can.
