# What Fujilink says to the camera

The camera makes its own Wi-Fi network and waits at `192.168.0.1`, port 55740. The conversation is PTP (the photo transfer
standard of the cameras' USB) in Fujifilm's own packets. Little-endian throughout. This is everything the program can say:

| order | what for | writes anything? |
|---|---|---|
| greeting (82 bytes) and goodbye (8 bytes) | introduces itself with a name; says it is leaving | no |
| `1002`, `1003` | opens and closes the session | no |
| `1015` read a property | only ten: what it is waiting for, how many files, its versions | no |
| `1016` move a switch | only the five below | in the session, which ends with it |
| `1007`, `1008`, `100A` | the list of files; one file's details; its miniature | no |
| `101B` | a piece of a file, 1 MiB at most | no |
| `9050`, `9053`, `9054`, `9055` | opening the gallery of recent cameras: filters, dates, first photo | no |

| switch | values | what it does |
|---|---|---|
| `DF01` | 20, 11, 2 | which gallery is open: the current one, or those of earlier cameras |
| `DF00` | 6 | what earlier cameras expect before their gallery |
| `DF22`, `DF25`, `DF28` | the value the camera has just given | agrees on a version; any other value is refused |
| `D226` | 0, 2 | whether photos come whole or reduced |
| `D227` | 0, 1 | whether the details give the real length |

Not in the list, and so impossible: deleting (`100B`), formatting (`100F`), sending a file (`100C`, `100D`), taking a photo
(`100E`), the clock (`5011`), settings and recipes, firmware. `101C` and `1018` appear in other programs and are left out: they
are not needed for copying.

## The two lists

`Order` ([Orders.swift](../Sources/FujilinkKit/Orders.swift)) is a closed enumeration: there is no way to build an order with a
number of one's own. `Firewall`, in the same file, does not use it: it reads the finished bytes, with its own numbers, and
refuses what it does not know, whatever part of the program they come from. The checks go through all 65,536 order codes and property codes, 20,000 random or damaged packets,
and every order the program can build; and one place only in the program writes to the socket (`scripts/verify.sh` counts them).

## If something goes wrong

- The camera says no, or something not understood: Fujilink stops, says goodbye and writes the bytes in its log. It does not try
  other things, except the other gallery when the camera's versions leave a doubt.
- The connection breaks by itself (the camera goes to sleep, or the Mac leaves its network): Fujilink says goodbye if it still can,
  and knocks again, first after a second and then more and more apart, up to every ten seconds, for ten minutes at most and only
  while the Mac is on a camera's network. Each time it is a new conversation, with the same orders as the first. When the camera
  answers, three files that it had told of (the newest, the oldest and one in the middle) say whether the card is the same; with more
  photos on it, all the others have moved the same number of places. The file that was half done goes on from the byte where it was,
  after checking that the last 511 bytes are the same, and every file is compared with the one that was chosen before copying it. If
  the card is not the same, nothing is copied until the person says so. Three cuts at the same byte, and it goes on to the next file; the
  same with that one, and it stops.
- It does not knock again after an answer that makes no sense, when the camera refuses, or when nobody presses OK on it.

## What a real camera said

First tests, on 23 December 2026: an X-T30 II with 587 files. It connected, showed the card and copied a photo whole: 17 MB in 7.8 s.

- It did not ask for OK, and it opened the current gallery (20).
- Its list begins with the newest day, and the newest files have the lowest numbers. The dates of the two ends of the list decide
  the order, in case another camera does the opposite.
- With `D226` = 2 and `D227` = 1, a photo's details (`1008`) take 0.6 s and its miniature (`100A`) 0.02 s. The program asked for
  the details twice per photo. Now it browses with both switches off, which takes 0.12 s, and asks once; the length is only asked
  for when copying.
- The details say how the camera was held (`Orientation:8`, with EXIF's numbers), and the miniature comes lying down. Copying
  writes both in the log, the camera's and the file's own, to compare them.
- The time in the details has no time zone and is UTC: `20261222T141429` for a photo that says 16:14:29 +02:00 inside. The copy
  gets the photo's.
- How fast, in nine copies (152 pieces of 1 MiB): the radio gives 2.7 MB/s and no more. Of the 8.0 s that a 17 MB photo takes,
  6.4 are that, 0.65 the details with the length, 0.65 the wait for the first piece and 0.27 the 17 ms before each of the others.
  Tried, and not kept: making macOS confirm every second packet, 3 % slower (415 ms a piece and not 403, p 0.002).
- The orientation in the details is the one inside the photo in the eight photos copied (three at 8, five at 1).
- It lists 581 JPG and 6 MP4, and no RAF, while saying that the card has 950 files (`D222`); its owner shoots RAW + JPEG.
- **The RAF files, asked for** (four sessions, only with the orders above). JPEGs and films have the first numbers, 1 to 588, and
  the 363 after them are refused: `200F`, access denied, for the eight asked for between 589 and 951, in the current gallery and in the one
  of earlier cameras (`DF01` = 11, twelve asked for), and also with the switches as for copying. A number past the end, 952, gets
  another answer: `2009`, no such file. With `DF01` = 2 the card opens and every number asked for gets `2009`. Its list of files
  (`1007`) is not available in any of the three. Asking for the
  content itself, without its details or with those of a JPEG before it, gets `200F` too, and its miniature `2010`, there is none
  (number 589, two more sessions, galleries 20 and 11; a JPEG asked for in the same way arrives). So this camera keeps its RAFs in this mode,
  and no order here changes it.
- It gives the Mac a different address each time (192.168.16.2, 192.168.84.2…), with the mask 255.255.0.0.
