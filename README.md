# Ember

![Ember going from daylight to yellow, red and deep red with keyboard shortcuts](docs/demo.gif)

Ember is a Mac menu bar app that works like the built-in Night Shift, but gives you more control and
goes all the way to red. It also replaces f.lux, with better red support and a blue light shift you
can set from partial to total.

## Install

Needs a Mac with Apple silicon and macOS 14 or later. It has only been tested on macOS 27.2.

1. Download the disk image from [Releases](https://github.com/maxbates/ember/releases/latest), open it
   and drag Ember to Applications.
2. Open Ember. It isn't signed with an Apple developer certificate yet, so macOS blocks it the first
   time. Click Done.
3. Go to System Settings > Privacy & Security, scroll down to the message about Ember, and click
   Open Anyway.
4. Click Ember's icon in the menu bar. If it's hidden behind the notch, open Ember again to show the panel.

To update, quit Ember, replace it in Applications, and open it again. Your settings carry over.

Ember never connects to the internet itself. It estimates sunrise and sunset from your time zone. If you want
exact times, click the arrow next to a sunset or sunrise time to use your Mac's location. That's the only
permission it can ask for, and the location stays on your Mac. To remove Ember, quit it and drag it to the Trash.

## Use

The left side picks a look, and the right side edits it.

- **Follow schedule** moves through four parts of the day: Day, Evening, Night and Late. Click one to
  preview and edit it. Each starts at a time you set, or a set time before or after sunset or sunrise.
- **The map** shows what white and every hue will look like from 2 PM to 10 AM. Drag a handle at the top
  to move a start, and the dot below it to set how long the fade takes, up to two hours.
- **Set points** are looks you can use at any time: daytime, yellow and red. Yellow and red are yours to
  change.
- **Warmth** runs from daylight through candlelight to pure red.
- **Blue light shift** moves blue light into greens, golds and reds. The strip shows every color above, and what it
  becomes below. At 100% nothing on screen is blue.
- **White level** makes white less bright, down to 60%, and mostly leaves dark colors alone.
- **Flip light screens to dark** works while blue light shift is on, and leaves screens alone that are
  already in dark mode.

Shortcuts, all with Control-Option-Command:

| Key | Action |
| --- | --- |
| E | Turn Ember off, or back on to the schedule |
| B | Blue light shift on or off |
| D | Daytime look |
| Y | Yellow set point |
| R | Red set point |
| [ and ] | Less warm, warmer |
| I | Flip light and dark |

Shortcuts change the screen until the next part of your schedule. Only the panel changes what's saved.

## Report a problem

Click **Report a problem** at the bottom of the panel. It opens a new GitHub issue in your browser with your
settings, the state of your displays and Ember's last actions filled in. Nothing is sent until you submit it,
and you can edit it first. Issues are public, so it leaves out your location and sun times.

Ember keeps at most 150 recent actions, in `~/Library/Application Support/io.github.maxbates.ember/history.json`.

## How it works

A click-through window on each display uses Core Animation's backdrop layer, the mechanism behind
macOS's translucent windows, to recolor everything below it.

The display's gamma tables give white its color, because they also reach the mouse pointer and the lock
screen. The filter does what they can't, which is moving light between colors.

The window lives in its own space in front of all desktops, so the color holds while you swipe
between them.

- **Warming** gives white the color of a glowing object, from 6500K to 1900K, then on to pure red.
  f.lux does this by turning down green and blue. Night Shift also moves light between the channels,
  so blue text turns gray instead of nearly black. Ember uses the same kind of formula (CAT02
  chromatic adaptation), checked against what Night Shift does on a MacBook display, and carries it
  on to red. A color table applies it. If macOS has no color table filter, Ember only turns down
  green and blue.
- **Blue light shift** gives each hue a new one without blue light, before the warming. Greens stay green.
  Cyan, blue and purple come back through olive, bronze and rust, and get darker, so they still look
  different from each other. Partial shift goes part of the way.

Build it with `./scripts/build-app.sh`, which needs only the Xcode command line tools.

`EmberCore` holds the color math and schedule, `Ember` the app, and `EmberCheck` the tests. The panel
sits above the filter and shifts its own colors to match the screen.

## Limits

- The backdrop layer and the front space are private APIs, so a macOS update could break them, and the App Store
  would reject them. If the backdrop layer disappears, the panel says so.
- Flipping light to dark also flips photos and videos.
- Turn off f.lux and Night Shift while using Ember, or the screen is tinted twice.
- On the lock screen white gets the right color, but other colors aren't shifted, so blue parts go dark.
- Close to pure red there is only one color left, so colors differ by brightness alone.
- The warming relies on gamma tables, like f.lux. Some displays and reportedly some M5 Macs ignore them.
- Screenshots and screen sharing show the original colors on purpose.
