# Shadow HUD

A custom display for the **Epomaker Shadow-X** keyboard.

The Shadow-X has a small 96 x 160 color screen that normally shows a clock and a few stored pictures. Shadow HUD turns it into a live
display for your Mac: the song that is playing, the weather, your next event, a focus timer, or your own photos and GIFs.

<p align="center">
  <img src="docs/images/now-playing.png" width="15%" alt="Now playing">
  <img src="docs/images/weather.png" width="15%" alt="Weather">
  <img src="docs/images/next-event.png" width="15%" alt="Next event">
  <img src="docs/images/focus-timer.png" width="15%" alt="Focus timer">
  <img src="docs/images/rain-warning.png" width="15%" alt="Rain warning">
  <img src="docs/images/photo.png" width="15%" alt="A photo with the time and date">
</p>
<p align="center"><sub>Now playing, weather, next event, focus timer, rain warning, and a photo. Drawn by the app, with made-up sample data.</sub></p>

It has two parts:

- **A Mac app** that lives in the menu bar, decides what to show and sends it to the keyboard over USB.
- **A small patch for the keyboard's screen firmware**, so the Mac can draw straight to the screen. The original firmware can only
  store pictures in flash memory, which is slow and wears the memory out. The patch draws from RAM and writes nothing to flash.

> [!WARNING]
> This is an unofficial hobby project, not made or supported by Epomaker. It replaces the firmware of the keyboard's screen. That has
> worked on one real keyboard, but it could leave your screen unusable, and it may affect your warranty. Read
> [firmware/README.md](firmware/README.md) before you install anything. You do this at your own risk.

## What it shows

| Face | When |
|---|---|
| Focus timer | while it runs: minutes left, then the break |
| Now playing | cover art, title, artist and progress, from any player that shows up in Control Center |
| Next event | from 15 minutes before it starts, from the Mac's calendars (off until you allow it) |
| Rain warning | half an hour before rain or snow |
| Weather | when nothing else is going on, with a sky that matches, the date and the time |
| Clock, photos and GIFs | the same, alone or taking turns, with the time, date or temperature on top if you like |

Everything is set in a panel in the menu bar, with a live preview of the keyboard's screen. [app/README.md](app/README.md) has the details.

<p align="center">
  <img src="docs/images/settings.png" width="526" alt="The settings panel, with a preview of the keyboard's screen and the faces to choose from">
</p>

## What you need

- An Epomaker Shadow-X connected **by USB cable**, with main firmware **1.09** and screen firmware **1.07**. The tools check this and
  refuse any other version.
- A Mac with macOS 26 or later.
- Apple's command line tools (`xcode-select --install`), and Python 3 to build the patch and run the tests.

## Setting it up

### 1. Get the original firmware

It is Epomaker's, so it is not in this repository. The patch is built from it, and you need it to go back to the original screen.
Download the package `938_v108_oledv107` from the keyboard maker's update server and unpack it into `firmware/vendor`:

```bash
cd firmware
mkdir -p vendor
curl -o vendor/938_v108_oledv107.zip https://api2.rongyuan.tech:3816/download/fw_upgrade_file/938_v108_oledv107
unzip vendor/938_v108_oledv107.zip -d vendor
mv vendor/firmwareOledFile.bin vendor/screen_v107.bin
mv vendor/firmwareFile.bin vendor/main_v108_DO_NOT_FLASH.bin
shasum -a 256 vendor/*.bin
```

The checksums must be exactly these:

| File | What it is | SHA-256 |
|---|---|---|
| `screen_v107.bin` | the screen's original firmware | `5dae12b5c7303d94bd3d99a20aaf01b37edc22eeef6b790a58ea96deaaa0e3a1` |
| `main_v108_DO_NOT_FLASH.bin` | the main chip's firmware, only for the tests. It is older than 1.09, so never put it on a keyboard | `fa881248ff438ce07c86249421c7d78109c1079ffd5986ceb4843c762d3463ce` |

### 2. Build and install the patch

Still in `firmware`. The tests run on an emulated keyboard and never touch the real one.

```bash
python3 -I build.py      # makes out/screen_v107_live.bin
./build_tool.sh          # makes the install tool, screenfw
./run_tests.sh           # optional, takes about four minutes
./screenfw status        # shows both versions, changes nothing
./screenfw install       # asks before it changes anything
```

Close the Epomaker software and its web configurator first. The screen then reports version 0.48. `./screenfw restore` puts the original
1.07 back; so far that has only been tried on the emulated keyboard.

### 3. Build and open the app

```bash
cd ../app
./build.sh
open "Shadow HUD.app"
```

Click its symbol in the menu bar, and choose a city if you want the weather.

## Good to know

- The key lights flicker faintly each time the screen is updated. The keyboard's main chip causes this, so the app sends as little as it can.
- Turn off "On Keyboard" in the app before you use Epomaker's web configurator.
- What is playing is read through a private part of macOS, so a macOS update could break it.

## Privacy

There is no account and no tracking. Song titles, events and photos go to your keyboard and nowhere else. Only the weather uses the
internet: the city you type and its rounded position are sent to [Open-Meteo](https://open-meteo.com). The Mac's own location is never used.

## What is in here

| Folder | What it is |
|---|---|
| [`app`](app) | the Mac app, in Swift |
| [`firmware/patch`](firmware/patch), `build.py` | the patch for the screen chip, in ARM assembly, and the script that builds it |
| [`firmware/tool`](firmware/tool) | `screenfw`, which installs and restores, and the code that sends pictures |
| [`firmware/emulator`](firmware/emulator) | an emulator of the keyboard's two chips, for testing without a keyboard |
| [`firmware/livetest`](firmware/livetest) | a 45-second drawing test for the real keyboard |

## Credits

Weather data by [Open-Meteo](https://open-meteo.com) (CC BY 4.0). Weather icons from Microsoft's
[Fluent Emoji](https://github.com/microsoft/fluentui-emoji) ([MIT](app/Assets/weather-icons/LICENSE)). Epomaker and Shadow-X are names of
their owner, who has nothing to do with this project.
