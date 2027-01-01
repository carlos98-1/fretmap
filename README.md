<img src="design/icon.svg" width="128" alt="">

# Fretmap

A Mac app that sits on top of Photo Booth and labels your guitar playing live.

It names the chord you play (by sound, helped by where your fingers are), labels the strings, frets
and fingers, and draws a map of what to play next: sad, happy, tension or release.

## Install

Needs macOS 14 or later. In Terminal:

```bash
curl -fL https://github.com/carlos98-1/fretmap/releases/latest/download/Fretmap.zip -o /tmp/Fretmap.zip && mkdir -p ~/Applications && rm -rf ~/Applications/Fretmap.app && ditto -x -k /tmp/Fretmap.zip ~/Applications && open ~/Applications/Fretmap.app
```

The same command updates it; quit Fretmap first. The app isn't notarised by Apple, so a copy
downloaded with a browser will be blocked when you open it.

## Use it

1. Photo Booth opens and a small chord diagram icon appears in the menu bar.
2. Allow **Microphone** and **Screen Recording** when asked. Then quit Fretmap from its icon
   and open it again from `Applications` in your home folder.
3. Choose **Mark Neck…** from its icon. Show the whole neck up to the 12th fret. After 3
   seconds the picture freezes: click the four points it asks for.
4. Hold the neck inside the outline until the fret labels lock on. If they get lost later, hold it
   there again.

macOS forgets the permissions when the app is updated. If Fretmap is already ticked in Settings but
still asks, remove it from the list with the minus button and allow it again.

## Build it yourself

Open `Fretmap.xcodeproj` in Xcode 16 or later and press **Run**. Choose your Apple ID (a free one
works) under **Signing & Capabilities > Team** so macOS remembers the permissions between builds.

## In the menu

- **Feeling**: only suggest sad, happy, tension or release chords
- **Key**: worked out from what you play, or fixed by you
- **Strictness**: try Easy if chords aren't recognised, Strict if wrong ones appear
- **New Song**: forget the chords so far
- **Take Photo** and **Record**: saved with the labels to `Movies/Fretmap`. Photo Booth's own button
  saves without them.

The % on each line is how well a chord fits compared with the others shown.

## Privacy

The app reads Photo Booth's window and the microphone. Everything stays on your Mac, and nothing is
saved unless you take a photo or record.

## Credits

Chord shapes and the base of the chord recognition come from
[Guitar Coach](https://github.com/carlos98-1/guitar-coach), which is built on
[Ukulele Coach](https://github.com/Meleangel28/ukulele-coach) by Meleangel28 (MIT).
Font: DejaVu Sans Mono (licence in `Fretmap/Resources`).
