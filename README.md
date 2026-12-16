# Sage Dial — live clock wallpaper for Mac

**Sage Dial is a free, open-source live wallpaper for macOS. It turns your desktop background into a finely crafted analogue (or digital) clock** that sits behind your icons and windows, with themes, dial styles, weather and day/night looks.

![Sage Dial live wallpaper: a dark teal analogue clock as a Mac desktop background](docs/hero.png)

- **Desktop background, not a window.** The clock is drawn behind your desktop icons on every screen.
- **15 dial styles.** Classic, Fine, Minimal, Roman, Quarters, Pilot, Sector, California, Big Hour, Highlighted Hour, Day & Date, Astro, and three digital styles.
- **23 colours and 26 themes**, grouped by colour family. One click recolours the whole clock.
- **Every part is yours to change:** background, numbers, ticks, hour markers, hands, seconds hand, centre; hand shapes, marker shapes, round or square.
- **Looks and finishes:** flat or raised dial, a brushed "sunray" surface, or a quiet live-weather background (rain, snow, cloud, fog, stars).
- **Astro dial** with a day/night window, calendar, sun and moon positions, moon phase and optional temperature.
- **Day and night.** Follows macOS Dark Mode, or stays on the look you pick.
- **Private by default.** No account, no tracking. It uses the internet only if you switch on live weather or temperature.

## Wallpaper gallery

| | | |
|---|---|---|
| ![Astro dial on a square slate clock with small sub-dials](docs/gallery-astro.png) | ![Roman numerals on a warm brown desktop background](docs/gallery-roman.png) | ![Big stacked digital clock wallpaper in sage green](docs/gallery-digital.png) |
| ![Rain falling behind a dark teal clock, the live weather background](docs/gallery-weather.png) | ![Sunray finish on a navy clock at night](docs/gallery-sunray.png) | ![Minimal light clock wallpaper with needle hands](docs/gallery-minimal.png) |

## How do I install it?

You need macOS 26 or later, on an Apple or Intel Mac.

**Download:** get `Sage-Dial-app.zip` from this repository's Releases page, unzip it, move **Sage Dial.app** to Applications and open it. The app is signed and notarised by Apple. For the screensaver, double-click **Sage Dial.saver**.

**Or build it yourself:** it takes about a minute.

1. Install Apple's Command Line Tools (once): `xcode-select --install`
2. Download or clone this repository.
3. In Terminal, in the folder: `bash build.command`

The script builds **Sage Dial.app** (the live wallpaper, with a menu bar item) and **Sage Dial.saver** (a basic screensaver), then opens the app. Click **Sage Dial** in the menu bar, or choose **Open Settings Window…**, to change everything while you watch.

To remove it: quit from the menu bar and delete the app (and the folder, if you built it). Your normal wallpaper is untouched underneath.

## Does it use the internet?

Not unless you ask. Two optional features fetch the current weather from [Open-Meteo](https://open-meteo.com/): **Finish → Weather** and **Live Temperature** on the Astro dial. With both off, the app makes no network requests. Only the place's coordinates are sent.

## How does it know where I am?

Sunrise, sunset and weather follow your Mac's location. macOS asks for permission the first time; the clock keeps only a position rounded to about 1 km, on your Mac. It leaves the Mac only inside the weather lookup, and only while live weather or temperature is on. If you say no, or switch off **Use Mac Location**, the clock uses a fixed place: open `main.swift`, change `fallbackLatitude` and `fallbackLongitude` near the top (the default is Zagreb, Croatia), and run `bash build.command` again.

## How do I add my own colour or theme?

Colours live in one list, `const palette`, in `SageDial.html`. Add a line with a name and a hex value, add the name to a family in `colourGroups`, and rebuild. Themes are one line each in `Settings.themes` in `main.swift`.

## How is it different from other live wallpapers for Mac?

Most live-wallpaper apps for Mac play videos or show a web page. Sage Dial does one thing: a clock you can tune like a watch, drawn as crisp vector graphics at any screen size. It is a small project: one HTML page for the clock, two short Swift files, and a build script. No Xcode project and no dependencies.

## How it works

`SageDial.html` draws the clock (SVG, CSS and a little JavaScript). `main.swift` shows that page in a window placed just above the real wallpaper, adds the menu and the settings window (`Settings.html`), and keeps your choices. `saver.swift` shows the same page as a screensaver.

## Status and limits

- A personal project, tested on one Mac: macOS 27.3 with an Apple chip. It is built for macOS 26 and Intel Macs too, but not yet tested on them.
- The screensaver is basic: it has its own Options and does not yet have the newer dial styles, themes or settings.

## Credits and licence

- Code: MIT licence, see [LICENSE](LICENSE).
- Dial lettering: Syncopate, under the Apache License 2.0. Weather data: Open-Meteo. See [THIRD_PARTY.md](THIRD_PARTY.md).
- All dial designs are original to this project.
