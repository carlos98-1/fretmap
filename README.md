# Fretmap

A Mac app that sits on top of Photo Booth and labels your guitar playing live.

**So far:** the overlay follows Photo Booth's window and labels your hands and fingers. The chord
listening, key finding and next-chord suggestions are built and tested in `FretmapCore`, and are
connected to the screen in the next step.

## Run it

Needs macOS 14 or later and Xcode 16 or later.

1. Open `Fretmap.xcodeproj`.
2. Press **Run** (⌘R). Photo Booth opens and a guitar icon appears in the menu bar.
3. Allow **Screen Recording** when asked, then quit Fretmap from the menu bar and press Run again.

macOS may forget the permission each time you rebuild. To stop that, choose your Apple ID (a free
one works) under the project's **Signing & Capabilities > Team**.

## Privacy

The app reads only Photo Booth's window. Nothing is sent anywhere.

## Credits

Chord shapes and the base of the chord recognition come from
[Guitar Coach](https://github.com/carlos98-1/guitar-coach), which is built on
[Ukulele Coach](https://github.com/Meleangel28/ukulele-coach) by Meleangel28 (MIT).
Font: DejaVu Sans Mono (licence in `Fretmap/Resources`).
