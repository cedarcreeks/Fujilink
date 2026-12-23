# Security

## Telling us about a problem

Use **Report a vulnerability**, in this repository's *Security* tab: it is private until there is a fix. If Fujilink has done
anything to a camera that it should not, that is always a security problem, whatever the cause: say so there.

## What it protects

**The camera.** Fujilink only reads. What it can say is a closed list of twelve orders, and a second list, written separately,
checks the finished bytes before the only place in the program that writes to the camera ([the two lists](docs/PROTOCOL.md)).
There is no order for deleting, formatting, uploading, taking photos, changing settings or recipes, the clock or the firmware.
The checks try the 65,536 order codes there can be, and a simulated camera that denounces anything else.

**The Mac.** The camera's network is open, so what answers might not be a camera. Everything that arrives is treated as hostile:

- names that could go to another folder are not used, lengths have a limit, and photos that say they are enormous are not opened;
- a file gets its name only once it is whole, and nothing on the Mac is ever replaced;
- the app runs in macOS's sandbox: it can go out to the network, write in Pictures, in the folder you choose and in its log, and
  nothing else.

**You.** No account, no internet, no statistics, no updates by itself: it talks to one address, the camera's. The log stays on the
Mac, and does not carry the camera's serial number or identifier, nor your user name. It does carry the names, dates and sizes of
the files, and the camera's model.

## What it does not protect

- Older cameras' Wi-Fi has no password: while it is on, someone near could join it and see the photos, with Fujilink or without it.
  Turn it off when you finish.
- The app is not notarized by Apple yet, so macOS cannot tell you who built it. Until it is, compare the
  download's SHA-256 with the one in its release, or build it yourself from this code.
- The program in the terminal (`fujilink-cli`) does not run in the sandbox: it can write wherever you can.
