# Night Pet

A small pixel cat for your Mac menu bar. It lives on top of your Dock, falls asleep when you turn your screens off, and in the morning tells you what your AI coding agents did overnight.

This is an early preview. It works on the author's Mac, but some parts are unfinished (see "Known limits" below).

![The Night Pet menu: a Good night button, the cat with its color picker, and the settings list](docs/menu.png)

## What it does

* A pixel cat walks along the top of your Dock. In a full screen app, where the Dock is hidden, it steps down to the bottom of the screen.
* You can pick its color, pattern and size, and give it a name. You can pet it and pick it up.
* The Good night button in the menu mutes your sound and turns your screens off. The cat curls up and sleeps.
* When the screens come back on after at least 20 minutes, the cat wakes up and shows a morning report: how long you were away, and what Claude Code and Codex did in that time, project by project, with git commits.
* The first launch walks you through waking the cat, picking its look, naming it and putting it on the Dock. Skip and Not now always work.

## Privacy

The morning report is read only and stays on your Mac. It reads:

* Claude Code session logs in `~/.claude/projects`
* Codex session logs in `~/.codex/sessions`
* `git log` in the folders those sessions worked in

Nothing is sent anywhere. The app also writes a small log of where the cat stands to `~/Library/Logs/NightPetPreview.log`.

## Requirements

* A Mac. Tested on macOS 27.2 with Swift 6.4.2. Older versions may work but have not been tried.
* The Xcode Command Line Tools (`xcode-select --install`), for `swiftc`. Xcode itself is not needed.
* Open at login needs macOS 13 or later.

## Build and run

```sh
git clone https://github.com/Hypic01/night-pet-app.git
cd night-pet-app
bash .design/night-pet/preview/build.sh
open "build/Night Pet Preview.app"
```

The build script compiles every Swift file in `.design/night-pet/preview/` into `build/Night Pet Preview.app`, copies the sprites and the font, and signs the app for your Mac only (ad hoc). There is no Xcode project.

The app has no Dock icon. Look for the cat in your menu bar. Click it to open the menu. Hold Option while you click to see testing tools.

The bundle id is `me.joon.nightpetpreview`. If you want your own build to keep separate settings, change it in `build.sh`.

## Self tests

The app can play its own flows by code and print PASS or FAIL lines. Run one at a time:

```sh
app="build/Night Pet Preview.app/Contents/MacOS/NightPetPreview"
NIGHTPET_ONBOARDTEST=dock "$app"     # also: edge, skip
NIGHTPET_REDUCE_MOTION=1 NIGHTPET_ONBOARDTEST=reduce "$app"
NIGHTPET_MENUTEST=1 "$app"
```

These use their own settings, so they never touch your cat. The menu test needs the menu bar to be visible, so run it on a normal desktop, not over a full screen app.

## Known limits

* **It uses a private macOS API.** The cat finds the Dock with `CoreDockGetRect`, an undocumented function inside macOS. Apple can change or remove it in any update. If macOS removes it, the cat stands on the bottom of the screen instead.
* The morning report window is a placeholder look. Its final design is not done.
* The cat counts the nights it sleeps, but it does not grow yet.
* The menu bar icon is scaled to 22 points, which is not a whole number multiple of the pixel art, so it can look slightly soft.
* The app is not notarized. You build it yourself, as above.

## How the repo is laid out

* `.design/night-pet/preview/`: the app. AppKit plus SwiftUI, one `swiftc` call, no Xcode project.
* `PetTokens`, in `.design/night-pet/preview/`: every color, size and font name the app uses.
* `.design/night-pet/preview/assets/cat2/`: the cat sprites, 10 coats by 4 patterns.
* `.design/night-pet/bodies/pet2.py`: the script that draws every cat sprite (needs Python 3 and Pillow). Run it from its own folder: `cd .design/night-pet/bodies && python3 pet2.py`. It rewrites `assets/cat2/`.
* `docs/`: the picture in this README.

## Contributing

Issues and pull requests are welcome. For anything bigger than a small fix, please open an issue first so we can talk about it.

Visual values (colors, sizes, fonts) live in `PetTokens`, in `.design/night-pet/preview/`. Please use those and do not add new ones anywhere else in the Swift code. If you think a new value is needed, open an issue with a picture.

Please run the self tests above before you send a pull request.

## License

The code is under the MIT License (see `LICENSE`).

The Silkscreen font in `.design/night-pet/preview/fonts/` is by The Silkscreen Project Authors and is under the SIL Open Font License 1.1 (see `OFL.txt` in the same folder).
