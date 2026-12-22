# Shadow-X live-draw screen firmware

A small patch for the keyboard's **screen chip** (firmware 1.07). It lets the Mac draw on the screen straight from RAM,
with no flash writes. The main chip, which runs the keys, is not touched.

**Status: tried on one real keyboard. It was installed in 27 seconds, at the first try, and the screen restarted and reports 0.48.
The live-drawing test (`livetest/livetest`) ran on it without errors. `restore` has so far run only in the emulator.**

The original firmware, the patched image and the built tools are not in the repository. [The main README](../README.md#setting-it-up)
says how to get the first and build the others.

| File | What it is |
|---|---|
| `patch/live_draw.s` | the patch source |
| `build.py` | builds `out/screen_v107_live.bin` from the vendor image and the patch |
| `screenfw` | the tool that installs the patch or restores 1.07. Source in `tool/`, built by `build_tool.sh` |
| `livetest/livetest` | a 45-second live-drawing test with speed measurements. Its sender, `tool/LiveScreen.swift`, is meant for the Mac app too |
| `run_tests.sh` | rebuilds and runs every offline test |
| `vendor/screen_v107.bin` | original 1.07 screen image, the one to restore (download it yourself) |
| `vendor/main_v108_DO_NOT_FLASH.bin` | main-chip image, for the emulator only. Older than the 1.09 on the keyboard (download it yourself) |

## What changes on the screen chip

416 bytes are added after the vendor image, three 4-byte spots in it are redirected (12 bytes) and one 6-byte spot is edited.
The bootloader and start-up code are unchanged. Addresses are real ones: file offset + `0x01000200`.

| Address | Vendor routine | In live mode |
|---|---|---|
| `0x010147DC` | page received | draws the page instead of writing it to flash |
| `0x01011A7C` | upload progress bar | no bar; leaves live mode after 10,000 ticks without a valid page |
| `0x0101274E` | upload finished | replies only; no picture record, no settings save |
| `0x01012856` | version reply | edited in place: always says 0.48, so the app can recognise the patch and the vendor app offers 1.07 again |

**None of the added code runs until the Mac asks for live drawing or uploads a picture.** Power-on, idling and everyday use run
only original instructions. So if the added code crashed on the real chip, unplugging the keyboard would bring back a screen
that starts as before, and `./screenfw restore` would work. `emulator/test_dormant.py` checks this, also with the added code
replaced by garbage. For the Mac app: after a crash and a replug, do not switch live drawing on again by itself.

26 single bytes in unused fillers and pictures are set as well. The screen's updater adds up bytes but does not count 64-byte
chunks, so a lost chunk of zeros would pass its check, and the screen would start shifted firmware. With these marks no
chunk is all zeros, and losing any one makes the updater refuse the image and stay in update mode. What they change on the
built-in screens: 17 black pixels of one icon become blue 1 of 31, and two dots appear in the top row of the logo.

## Installing and restoring

`status` and `install` have worked on the real keyboard. `restore` uses the same steps but has only run against the emulated one.

| Command | What it does |
|---|---|
| `./screenfw status` | shows both chip versions; changes nothing |
| `./screenfw install` | puts the patched firmware on the screen |
| `./screenfw restore` | puts the original 1.07 back |

`install` and `restore` ask you to type the command's name before they change anything, and take about a minute. The screen is
dark and the key lights are off meanwhile. Quit the Epomaker software and close its web configurator first, leave the keyboard
plugged in, and do not type on it until the tool says it is done.

The tool refuses to start unless both firmware files are exactly the known ones, the main chip has version 1.09 and the
screen has 1.07 or 0.48. It never sends anything to the main chip's own updater.

If it is interrupted (unplugged, Mac asleep, tool closed), the screen stays dark and waits for firmware, also after
unplugging. Plug the keyboard back in and run `install` or `restore` again. It can then take a minute and a half to start.

**If the screen freezes or stays dark after live drawing:** unplug the keyboard, plug it back in, and run `./screenfw restore`.

What the tool cannot fix: the screen enters update mode only through its running firmware. If firmware was accepted but did not
start, USB could not reach the screen any more. No confirmed way in through the chip's own pins was found either. The patched
image avoids the two likely causes (see above). What remains:

- A failing flash chip. After a write error the updater answers "refused" but still starts the firmware if the sum is right. The
  vendor's own updates have the same weakness. (So never send an image twice to have it compared: that makes it worse.)
- `restore` sends the vendor's file as it is, with its 26 chunks of zeros. The tool gives those long pauses and checks that
  the main chip counted every chunk.

## Protocol for the Mac app

USB feature reports, 64 bytes, byte 7 = `255 - (sum of bytes 0..6 & 255)`.

1. Read the version (`AD`). Go on only if it is `0x0048`. **On stock firmware the pages below would be written to flash.**
2. Send once: `A5 00 01 00 00 10 00 ck 'H' 'U' 'D' '1'` (length 4096, marker instead of a picture box).
3. Send pages with `25`: byte 1 slot 0, bytes 4-5 chunk number (LE), byte 6 data length, data from byte 8.
   Chunk n holds page bytes n*56 on; chunk 73 holds the last 8 and completes the page. Unused chunks in between can be skipped.

Page layout (4096 bytes): `'H' 'L'`, check u16, op, 0, data length u16, x, y, w, h, data. The check and data format are
described at the top of `patch/live_draw.s`; `emulator/link.py` has a working packer (`rects`, `page`, `packets`).
Op 0 draws, 1 leaves live mode, any other is a keep-alive.

Measured on the keyboard: one tick is 2.0 ms. Small changes (22 packets) ran at 6.2 frames a second and whole-screen ones (62 packets)
at 5.7, waiting for each frame to be drawn before sending the next. Most of that time is the 50-tick wait below.

The keyboard gives no sign that a page was drawn. A version question (`AD`) overtakes waiting pages, so its answer proves nothing
about them. Read that answer once, at least 150 ms after asking: a read before it has arrived loses it for good.

Pacing: the main chip waits for 50 ticks (100 ms) without a new page, then sends what is queued. Its queue holds 10 pages, so send
at most 8 and let them drain. Never stream while `screenfw` runs. It gives no error if a page is lost, so repaint the whole screen now and then.

## Key lights blink at every update

Seen on the keyboard: the key lights flicker faintly while the screen is updated. For every page, however little is in it, the
main chip sends 4096 bytes to the screen from its timer interrupt. That takes 20.5 ms, in which the lights are not refreshed. The
size is fixed in the main chip's code (`0x1024D7E` in 1.08), so only fewer updates help: use `LiveScreen.show`, which sends only
what changed (in separate parts if that saves pages) and nothing if nothing did, fit each update into one page, and avoid constant motion. `livetest --player` shows
what normal use looks like. Typing showed no problem at 6 updates a second.

Step 2 above also turns the lights off until 500 ticks (1 s) have passed without a page. If the app starts updating every second
right away, they stay off for good (seen on the keyboard, and gone with this pause). So wait 1.3 s after step 2 before the first page; `LiveScreen.begin` does.
After that the lights stay on at any pace.

The screen goes back to its own picture after 10,000 ticks (10 to 20 s) without a page. `LiveScreen.show` prevents that with an empty
page every 8 s, so even an unchanging screen causes one faint blink every 8 s. Call it at least once a second.

## Not known until it is tried on the keyboard

- The emulated main chip runs 1.08 code. The keyboard has 1.09.
- LCD timing, power and the real flash chip are only modelled.
