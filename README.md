# Ember

![Ember going from daylight to yellow, red and ember with keyboard shortcuts](docs/demo.gif)

Ember is a Mac menu bar app that works like the built-in Night Shift, but gives you more control and
goes all the way to red. It also replaces f.lux, with better red support and a blue light filter you
can set from partial to total.

## Install

Needs a Mac with Apple silicon and macOS 14 or later. It has only been tested on macOS 27.2.

1. Download the disk image from [Releases](https://github.com/maxbates/ember/releases/latest), open it
   and drag Ember to Applications.
2. Open Ember. It isn't signed with an Apple developer certificate yet, so macOS blocks it the first
   time. Click Done.
3. Go to System Settings > Privacy & Security, scroll down to the message about Ember, and click
   Open Anyway.
4. Click the ring in the menu bar. If it's hidden behind the notch, open Ember again to show the panel.

Ember asks for no permissions and never connects to the internet. To remove it, quit it and drag it to
the Trash.

## Use

- **The ring** is your day, noon at the top, painted with the color the screen will have. Drag the
  dots to change when day, evening and night start.
- **The middle** says what the screen is doing now. Click it to turn Ember on or off.
- **Day, Evening, Night** pick what the color bar edits, and preview it on screen.
- **Follow schedule** changes the color at those times. Turned off, one color stays on all day.
- **The color bar** runs from daylight through candlelight to pure red.
- **E, R and Y** under the bar are fixed points. Click one to use it, drag it to set it. Nothing else
  moves them.
- **Hue range** sets how far apart filtered colors stay, from a single hue to red through gold.
- **Filter blue light** remaps colors into reds and golds, at any warmth. Without it, colors are only
  warmed, and blue text gets hard to read as the screen gets redder.
- **Strength** sets how much the filter takes out. At 100% nothing on screen is blue. At 50%, colors
  are halfway between warmed and filtered.
- **Flip light screens to dark** works while the filter is on. It follows macOS dark mode until you
  change it.

Shortcuts, all with Control-Option-Command. With a schedule on, changes to the color last until the
next part of the day.

| Key | Action |
| --- | --- |
| E | Ember point: deep red, blue light filtered |
| R | Red point: lighter red, blue light filtered |
| Y | Yellow point: warmed only |
| T | Filter blue light on or off |
| [ and ] | Redder, cooler |
| I | Flip light and dark |

Pressing E, R or Y while already at that point turns Ember off.

## How it works

A click-through window on each display uses Core Animation's backdrop layer, the mechanism behind
macOS's translucent windows, to run color matrices on everything below it.

The display's gamma tables do as much of the warming as they can, because they also reach the mouse
pointer and the lock screen. The filter only adds what they can't do, which is moving hues around.

The window lives in its own space in front of all desktops, so the color holds while you swipe
between them.

- **Warming** scales red, green and blue by the color of a glowing object, from 6500K to 1900K, then
  on to pure red. This is a white point shift, the same kind of change Night Shift makes.
- **Filtering blue light** remaps colors: lightness becomes red, and hue is squeezed between red and gold.
  Blue text stays readable because its lightness is kept instead of being thrown away.
  At partial strength, the filtered screen is laid over the warmed one.

Build it with `./scripts/build-app.sh`, which needs only the Xcode command line tools.

`EmberCore` holds the color math and schedule, `Ember` the app, and `EmberCheck` the tests. The panel
sits above the filter and shifts its own colors to match the screen.

## Limits

- The backdrop layer and the front space are private APIs, so a macOS update could break them, and the App Store
  would reject them. If the backdrop layer disappears, the panel says so.
- Flipping light to dark also flips photos and videos.
- Turn off f.lux and Night Shift while using Ember, or the screen is tinted twice.
- The lock screen is warmed but not remapped, so blue parts of it go dark. The pointer is a little
  yellower than white is while blue light is filtered.
- The warming relies on gamma tables, like f.lux. Some displays and reportedly some M5 Macs ignore them.
- Screenshots and screen sharing show the original colors on purpose.
