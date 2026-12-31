# What Fujilink says to the camera

The camera makes its own Wi-Fi network and waits at `192.168.0.1`, port 55740. The conversation is PTP (the photo transfer
standard of the cameras' USB) in Fujifilm's own packets. Little-endian throughout. This is everything the program can say:

| order | what for | writes anything? |
|---|---|---|
| greeting (82 bytes) and goodbye (8 bytes) | introduces itself with a name; says it is leaving | no |
| `1002`, `1003` | opens and closes the session | no |
| `1015` read a property | only eleven: what it is waiting for, how many files, its versions | no |
| `1016` move a switch | only the six below | in the session, which ends with it |
| `1007`, `1008`, `100A` | the list of files; one file's details; its miniature | no |
| `101B` | a piece of a file, 1 MiB at most | no |
| `9050`, `9053`, `9054`, `9055` | opening the gallery of recent cameras: filters, dates, first photo | no |

| switch | values | what it does |
|---|---|---|
| `DF01` | 20, 11, 2 | which gallery is open: the current one, or those of earlier cameras |
| `DF01`, in PC AUTO SAVE | 3, 5 | the same switch, when the camera has said that it is in that function, and only then |
| `DF00` | 6 | what earlier cameras expect before their gallery |
| `DF22`, `DF25`, `DF28`; `DF23` in PC AUTO SAVE | the value the camera has just given | agrees on a version; any other value is refused |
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
- In the middle of a copy, a «no» about a file that the camera had told of is taken for leaving too: goodbye, and it knocks as
  above. An X-T30 II answered `200F` to the details of the eleventh photo, 28 ms after giving the tenth whole (31-12-2026), in a
  test in which it was to be switched off at that moment. Three refusals in a row, and it goes on to the next file.
- It does not knock again after an answer that makes no sense, when the camera refuses anything else, or when nobody presses OK on it.

## Over Bluetooth: asking for the Wi-Fi

Recent cameras hide their Wi-Fi and turn it on when a device that they know asks for it over Bluetooth. Only when the person presses the button,
and after telling them, Fujilink does this ([Bluetooth.swift](../Sources/FujilinkKit/Bluetooth.swift)):

1. It looks for a camera in PAIRING, by its maker's number (04D8). Its announcement says of which of two kinds it is.
2. Earlier ones (type 2): it writes back the four bytes that the camera announced. Later ones (type 1): macOS and the camera show a number, the
   person compares them, and Fujilink writes back the camera's identification with its last byte set to 20.
3. It writes its name, `Fujilink`. The camera keeps it, and the person can delete it in the camera's menu.
4. It reads the name of the network and its password, writes `03 00` (seeing the photos) in the word for functions, and waits for the
   camera to say that its Wi-Fi is on.
5. The person joins that network. Once the camera has been greeted over it, the Bluetooth connection ends.

| word | what is written |
|---|---|
| `aba356eb…` | the four bytes that the camera has announced |
| `f557d96b…` | the identification that the camera has just given, with its last byte set to 20 |
| `85b9163e…` | `Fujilink` and a zero |
| `600655e6…` | `03 00` |

Any other word, and any other value in these, is refused by a second list that looks at the bytes, like the one of the orders. The clock, the location,
the shutter, the copy of the settings and the firmware have words of their own, which are not there. Neither is the one with which the maker's own app identifies
itself: Fujilink does not say that it is that.

This has been tried only with a simulated camera. The steps are those that other people's programs follow with real ones: fujikit with an X100VI of the first kind,
fuji-bridge and furble with the second.

## When it is the camera that calls: PC AUTO SAVE

Cameras up to 2022 can join a Wi-Fi network and send their photos, RAF included, to a computer that they know. The camera and the Mac are
on the same network, which is not the camera's. While the person has asked to wait for a camera, and not otherwise, Fujilink listens in two
places, each by UDP and TCP: 51541 (a camera that knows this Mac) and 51542 (one that looks for a computer to know).

1. The camera shouts to the network `DISCOVER Fujilink HTTP/1.1` (`DISCOVER *` to know one), with its address and
   `SERVICE:PCAUTOSAVE/1.0`. A call that gives an address other than its own, that is for another computer or that comes from outside the
   Mac's own networks is not answered.
2. Fujilink goes to the camera's port 51540 and says `NOTIFY * HTTP/1.1`, with the camera's address and `IMPORTER: Fujilink`.
3. The camera comes to the Mac and says `IMPORT /guest` (`REGISTER *` the first time), and is told `HTTP/1.1 200 OK` (the first time, also
   `FOLDER: guest` and `ServiceName: PCAUTOSAVE/1.0`). A visitor from another address is not heard.
4. Fujilink opens the conversation of above at the camera's port 55740, with fewer orders: it agrees on version `DF23`, moves
   `DF01` and `D227`, and asks for the details and the pieces of files 1 to as many as the camera says. No list, no galleries, no miniatures.

These three texts are the only ones that can go out there, and a list written apart from them looks at the bytes before they do
([AutoSave.swift](../Sources/FujilinkKit/AutoSave.swift)). The camera is the one that keeps the name of the Mac, because the person tells it to,
and forgets it in the same menu (DELETE REGISTERED DESTINATION PC).

- `DF01`: 3 is the camera's own state, as in the other functions; other people's program for the same function says 5 to cameras that also give a
  version of the remote control. Fujilink says 3, and 5 only if the camera answers that it does not take 3.
- `D228` is the camera's account of what it has already sent. Nobody has published what it means, and Fujilink neither reads it nor writes it: the
  camera offers the same photos again the next time, and those that are on the Mac are not copied.

This has been tried with a simulated camera that calls as described, and not yet with a real one. Other people's program did receive RAF files
in this way [from an X-T30 II](https://github.com/nyaadesu/fuji-autosave-to-immich).

## By cable, or with the card in the Mac

Nothing of the above is said then. A camera in USB CARD READER mode, or a card, is read through macOS's ImageCaptureCore
([Connected.swift](../Sources/FujilinkKit/Connected.swift)), with four requests: open (which brings the list), a file's
miniature, a piece of a file, and close. Fujilink does not mount anything nor go through the card's folders. It opens what macOS takes for a
card, and what has Fujifilm's USB number (04CB).

- A card's clock is the camera's, without its zone, and to the even second; over Wi-Fi the camera says UTC. So a photo that came one way
  is known for the same the other way when its name and length are the same and the two moments are apart whole quarters of an hour, up to
  a day, give or take two seconds. Between two copies that came over Wi-Fi, only the same second will do.
- Taken out in the middle, Fujilink waits for it as for a camera that leaves the Wi-Fi, with the same three questions when it is back.
  A film is an exception: over Wi-Fi the camera says when it began, and the card has when it ended (8 s apart, for one of 7 s). With the
  same name and length, the same day is enough.
- macOS does not tell of films that it cannot open.
- It gives no miniature of a RAF (it says that the one inside, of 160 × 120, is not of the size that was asked for) nor of a film, and it does not say how
  long a film lasts. Fujilink reads both from the file ([Inside.swift](../Sources/FujilinkKit/Inside.swift)): 74 kB of a RAF, for the details of its
  preview; 35 kB of a film, for `mvhd` and for the miniature in Fujifilm's box, `moov/udta/MVTG`.

This is tried with a made-up card that macOS mounts and tells of as any other (`scripts/card_test.sh`), from the terminal, and it was tried on
31 December 2026 with an X-T30 II on its cable and 1,268 files: 859 JPEG, 31 RAF, 14 films and 364 that macOS gives without a length.

- The first list took 61 s: 33 in which the camera tells macOS of its files, one by one, and 28 in which macOS reads the first half megabyte of
  every photo. The first part happens once after plugging it in; later it takes less than a second. The second is not needed, and macOS leaves it out when the
  session is opened with `ICEnumerationPrioritizeSpeed`, a name that the framework exports and its headers do not mention: the list then took 0.8 s.
- Photos, films and a RAF came at 21 to 25 MB/s. One of the films had come over Wi-Fi at 2.5 MB/s, and the two copies are the same, byte for byte.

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
- How long it takes to tell of its files: 111 s for 873, one at a time (31-12-2026). Of them, 87 are the camera's time for the
  details, some 46 ms each for the first two hundred and some 110 for the others, and 18 the miniatures. So Fujilink remembers the last
  card, in the Mac's caches: names, dates and sizes in pixels, no pictures. Next time three files say whether it is the same card, as
  after a cut; if it is, only the new ones are missing, and the miniatures come as they are seen.
- It gives the Mac a different address each time (192.168.16.2, 192.168.84.2…), with the mask 255.255.0.0.
