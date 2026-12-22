# The Shadow HUD app

The Mac part of [Shadow HUD](../README.md): a menu bar app for the Epomaker Shadow-X's screen. It shows what is playing, your next event, the weather with the time and date, rain
warnings and a focus timer. It needs the live-draw screen firmware 0.48 (see `../firmware/README.md`) and never writes to flash.

    ./build.sh        builds "Shadow HUD.app"
    ./run_tests.sh    tests the app's code against the emulated keyboard (needs the firmware files, see ../README.md)
    ./test/ui.sh      tests the settings panel, which opens on the screen by itself for about 20 seconds

Click the symbol in the menu bar for the settings: a preview on the left, and tabs for faces, activities and the rest. Opening the app again
from the Finder shows the same in a window. The preview shows the same picture as the keyboard, but drawn with three times the detail; a GIF
is shown with the simpler colors the keyboard gets. The settings need macOS 26 or later (Liquid Glass, which only the settings use).

## Sleep

Before the Mac sleeps, the app gives the screen back to the keyboard, and it sends nothing until 3 seconds after the Mac is awake. It also notices
sleeps that nobody tells it about, by the time the Mac has spent asleep. This matters: during a sleep the screen may restart or lose its picture.
A page sent to a restarted screen is taken for a picture upload: it writes to flash, shows a white bar, and the screen hangs until it is
unplugged. The version question does not show whether a screen is still in live mode, so after any sleep live drawing starts over.

A screen that stops answering ends live drawing. If it answers again on the same USB connection, it was not frozen, and the app goes on by itself
(three times an hour at most). After unplugging it stays off until "Try Again".

## Faces

What the screen can show is called a face. **Activity faces** (focus timer, now playing, next event, rain warning) appear by themselves.
**Default faces** show when nothing else is going on: weather, clock, and your own photos and GIFs. A **face set** is one or more default faces;
several take turns, every 10 seconds to every hour. You can keep up to 8 sets and choose one.

A photo or GIF fills the screen (with a position) or is shown whole on its own soft colors. It can have complications: time, date and
temperature, small or large, in nine places. The app keeps its own copy in `~/Library/Application Support/local.hud.keyboard/Faces`: photos
smaller and without data such as the place, GIFs as they are (up to 60 MB). Up to 24 faces.

A GIF is not a film: the keyboard takes about 6 pages of 4 KB a second, and a whole picture needs up to 8. So `Squeeze.swift` leaves out small
differences until a step fits: 1 page for Smooth, 2 for Balanced, 4 (once a second) for Calm. The key lights flicker faintly all the time a GIF plays.

Focus timers: pick one of the timers, or add your own with +, with 1 to 180 minutes of focus and a break of 0 to 60 (0 is no break). Up to 11
are kept. Remove one with a right-click, or with the Remove button that shows under +.

The first line that applies wins. The key lights blink faintly at every update, and every 8 seconds when nothing changes.

| What happens | What the screen does |
|---|---|
| The focus timer runs | the minutes left, then the break, then "Break is over" for 10 seconds; one update a minute |
| Something plays | cover art on its own soft colors, title, artist, progress and time; one update a second. A title that is too long scrolls by after 5 seconds, then rests for 8; while it moves there are 5 to 6 updates a second, so the key lights flicker faintly (`wait`, `rest` and `speed` in `PlayerScreen.swift`) |
| Paused, stopped or finished | stays for 10 seconds with a pause sign |
| An event starts within 15 minutes | its title and "in 12 min", until 2 minutes after the start. Over a song or the focus timer it only appears for 10 seconds, 15 and 5 minutes before and at the start |
| Rain or snow is coming | a 10 second warning, half an hour ahead; on the weather screen "Rain in 20 min" takes the place of the high and low |
| None of these | the chosen face set; the weather face has a matching sky, the date and the time |
| Nothing at all to show (no face chosen, or only the weather without a city or older than 2 hours) | the keyboard's own picture |
| "On Keyboard" is off | the keyboard's own picture |
| Keyboard unplugged and plugged in again | starts again by itself |
| The screen stops answering | the app stops drawing. It goes on by itself if the screen answers again; after replugging, choose Try Again |
| The Mac sleeps | the screen goes back to its own picture; drawing starts again about 6 seconds after waking up |

Each time drawing starts, the key lights go off for about a second. Going from weather to a song and back does not start it again.

Only something seen playing is ever shown, so a video that was paused all along does not appear. Some players still say "playing" after
the end; the app then goes by the song's length. Without cover art, the player's icon is shown.

What is playing comes from macOS, through a small library of ours (`Sources/nowplaying.m`) that runs inside Apple's `/usr/bin/perl`,
because macOS 15.4 and later answer that question only for Apple's own programs. It uses a private part of macOS, so a macOS update
could break it. Works with any player that shows up in Control Center.

The weather comes from [Open-Meteo](https://open-meteo.com) (CC BY 4.0), every 15 minutes, in the Mac's temperature unit. Only the city
name, when searching, and its position rounded to about a kilometer are sent; the Mac's own location is never used. Nothing is asked
while no chosen face needs it and the rain warning is off, or while "On Keyboard" is off.

The weather icons are from Microsoft's [Fluent Emoji](https://github.com/microsoft/fluentui-emoji) (MIT, commit `1ffb34c752ec`); the license is
next to them in `Assets/weather-icons`. The skies and hills are drawn by the app.

Rain comes from the same forecast, in steps of 15 minutes. Those are real only for Europe and North America, elsewhere they are
estimated from hourly values.

Events come from the calendars in the Mac's Calendar app, after you turn on "Next Event" and allow it. All-day, canceled and
declined events are left out. Titles go to the keyboard and nowhere else. The app has no developer signature, so macOS may ask again
after every rebuild.

Before using the Epomaker web configurator in a browser, turn off "On Keyboard": the app cannot see it. It does notice the
Epomaker desktop software and stops drawing while that runs.

| File | What it is |
|---|---|
| `Sources/HUDApp.swift` | the menu bar symbol, the window, start and quit |
| `Sources/HUD.swift` | settings, and the thread that draws |
| `Sources/Faces.swift` | faces, sets, complications, and the copies of photos and GIFs |
| `Sources/FaceScreens.swift`, `Squeeze.swift` | draw the clock, photos and GIFs, and make GIFs small enough |
| `Sources/SettingsView.swift`, `FacesView.swift`, `Parts.swift`, `Preview.swift` | the settings, with the Faces tab and the preview |
| `Sources/MenuSymbol.swift` | the menu bar symbols |
| `Sources/GuardedLink.swift` | the USB connection, shared fairly with the firmware tool |
| `Sources/nowplaying.m`, `nowplaying.pl` | ask macOS what plays, twice a second |
| `Sources/NowPlaying.swift` | runs them and reads their answers |
| `Sources/PlayerScreen.swift` | draws the 96 x 160 picture |
| `Sources/Weather.swift`, `WeatherScreen.swift` | get the weather and draw it |
| `Assets/weather-icons` | the icons |
| `Sources/Drawing.swift` | text and picture drawing for all screens |
| `Sources/Calendar.swift`, `Focus.swift`, `Cards.swift` | events, the focus timer, and their screens |
| `Sources/Director.swift` | decides which screen shows |
| `Sources/KeyboardScreen.swift` | connects, keeps the screen up to date, recovers |
| `../firmware/tool/LiveScreen.swift` | sends pictures to the keyboard |
