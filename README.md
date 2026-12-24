# Innovation Screens

[![Build](https://github.com/JoelFernandez0306/churchfront-screens/actions/workflows/build.yml/badge.svg)](https://github.com/JoelFernandez0306/churchfront-screens/actions/workflows/build.yml)

A native Mac presentation app for churches: lyrics, scripture, sermon slides, media and announcements across every
screen in the room, the stage and the stream. It can be set up and run by talking to it through Claude.

Innovation Church's own version of [Churchfront Screens](https://github.com/Churchfront/churchfront-screens), made by
[Churchfront](https://churchfront.com) and changed for this church under the Apache 2.0 license. It shares its icon
style with the church's other apps (Innovation Video, Lyrics and Lighting).

## Download

The church's build is on this fork's [Releases page](https://github.com/JoelFernandez0306/churchfront-screens/releases/latest)
(`Innovation-Screens.zip`); see Church builds below for the first open. A copy installed as Churchfront Screens updates
itself and takes the new name on its next launch, and its library stays in Documents/Churchfront Screens.
It runs on Macs with Apple silicon (M1 or later), macOS 14 or later. Building from source is below.

## What it does

- **Services:** songs, sermons, scripture and announcements in a service order, with arrangements, chord charts and
  notes. The KJV Bible is built in.
- **Screens and looks:** any number of screens, each showing its own layers (media, slide, announcements, overlays,
  messages). A look decides what each screen shows, so the stream can get lower thirds while the room gets full
  screen lyrics. Canvases spread one picture across several LED walls.
- **Stage displays:** current and next slide, notes, clock and timers for the band and the pastor. Each
  item can be dragged and sized, with its own font, and its words placed anywhere inside its box (right-click it).
- **Outputs:** displays, Blackmagic DeckLink and UltraStudio devices (fill and key included), and NDI.
- **Show, Edit, Stream and Setup modes:** a simple panel of macros for volunteers on Sunday, a full editor during the
  week, a stream encoder, and one patch bay for video, audio, MIDI and network.
- **Following the band:** slides can follow a playback app, MIDI section markers, the guide track or the lead vocal.
- **Claude:** a connector lets Claude build a Sunday (songs, sermon slides from the pastor's notes, the service order,
  themes and graphics) and run the screens when asked. Every change can be undone.

## Requirements

- macOS 14 or later.
- To build: Xcode 26 or the matching Command Line Tools (Swift 6.2, macOS 26 SDK).
- Optional: Blackmagic Desktop Video for DeckLink output, and the NDI runtime from [ndi.video](https://ndi.video) (it comes with the free NDI SDK for Apple) for NDI. NDI® is a registered trademark of Vizrt NDI AB.

## Building

```sh
swift build                      # debug build, self-tests included
Tools/make_app.sh release        # makes "Release/Innovation Screens.app"
```

Blackmagic DeckLink output needs Blackmagic's Desktop Video SDK headers, which are not included. See
[`Vendor/DeckLinkSDK/README.md`](Vendor/DeckLinkSDK/README.md). Without them the app builds and runs, and DeckLink
screens report that output is not built in. NDI is loaded at run time from the shared NDI runtime when it is installed ([ndi.video](https://ndi.video)).

When developing, point the app at a throwaway library so it never touches a real one:

```sh
CUESCREENS_LIBRARY=/tmp/screens-test "$(swift build --show-bin-path)/CueScreens"
```

Run the regression self-tests with `Tools/dev/run_selftests.sh`. See [CONTRIBUTING.md](CONTRIBUTING.md) for more.

## Connecting Claude

The connector (`cuescreens-mcp`) is a small local server that forwards Claude's requests to the running app on the
same Mac. It never talks to other computers.

- **Claude desktop:** `Tools/make_mcpb.sh` builds `Connector/CueScreens.mcpb`. Open it to install the extension.
- **Claude Code or another MCP client:** build it with `swift build -c release --product cuescreens-mcp` and add the
  binary as a stdio server named `churchfront-screens`.

Deleting, starting a stream, and anything that would make a macro or slide send to a new device or web address ask
the operator in the app first.

## Working beside other apps

All of these are off until the operator turns them on in Setup.

- **Bringing songs over:** imports a church's own files: ProPresenter 7 and 6 presentations and libraries, Keynote,
  plain text, SongSelect lyrics, ChordPro and OpenLyrics. Planning Center Services plans can be imported too.
- **Switching from ProPresenter:** the Import sheet's "Import everything" brings a whole ProPresenter 7 library over in
  one step: every presentation in every library (lyrics, slides, notes, chords, arrangements, CCLI), every playlist,
  its props (as overlays), and the pictures, videos and sounds, copied into this library. Timers, messages and each playlist's arrangements come too when ProPresenter is open on this Mac with Network on. "Choose a folder" does the same from a copied
  ProPresenter folder, such as one on a USB drive. ProPresenter's files are only read, a backup of this library is made
  first, and running it again adds only what is new. Themes, looks, stage layouts and macros are not brought over.
- **Overlays:** pictures, videos or designs that sit over what a screen shows, such as a middle screen's cross or logo.
  They have a tab beside Macros under the screens in Show mode (Overlays opens first) and a tab in Edit mode. Press Add for a picture or video, a blank
  overlay, or the props from ProPresenter; click one to show it and again to take it
  off. The "Shows on" line picks the screens. Props are
  read from ProPresenter's own files, so videos play, trimmed and looped as they were there. Adding them again turns
  still pictures from an earlier import into the originals. Props with words, color effects or stretched pictures come
  over as ProPresenter's picture of them when it is open with Network on.
- **MIDI note map:** notes on one channel select playlists and items, fire slides, clear layers and run macros, with
  the velocity as the number. The default numbers follow the layout in ProPresenter's published MIDI settings.
- **Presentation API:** answers the documented requests of ProPresenter's published network API on a port of its own,
  so playback and show apps built for that API can drive Innovation Screens. It has no password, as that API has
  none: other computers reach it only when Setup > Network allows them.
- **Follow ProPresenter:** reads ProPresenter's live slide through its published API (read only) and shows the same
  slide here, for a stream or stage output beside ProPresenter.
- **Church website:** a church running its own planning site (the church-platform project) can pull each
  Sunday's plan, keys and ChordPro charts with a read-only key. See Settings, General, Church website.
- **Stream layouts:** the stream can show scripture in its own panel and a sermon slide's picture in a framed box
  beside the speaker, set per screen in a look so a room theme change never moves them.
- **Outputs:** right-click any screen's picture to edit how it looks, or add a screen like it (for two side screens
  that match while the middle one differs). Macros have a tab under the screens in Show mode. Right-click one there
  and choose Edit macro to change it.
- **Show on:** right-click a video to show it on all screens or only some, such as just the stage TV.
- **Slide editing:** drag a picture or video from Finder or the media bin onto a slide in Edit mode and it lands
  there as an object; corners resize it freely, and Edit media has a Custom width and height.
- **Chord editor:** right-click a song and choose Edit chords (or Open full editor in the slide editor's chord
  section) for a full-size chord sheet with the slides on the left. Click the words to add a chord, drag to move it,
  change key, or copy one verse's chords to the others. Changes save as you go; Done closes it.
- **Playlist headers:** drag a header in Service to move it with everything under it. Right-click the empty space
  below the playlist to add a header or placeholder, then type its name; drag a new header above the items it is for.
- **Slide show timer:** the seconds in each presentation's header, left of its settings button, make its slides change
  by themselves. Click it, type 10, and every slide stays up 10 seconds and goes around until you click something else.
  0 turns it off. One slide can still have its own time (Edit mode, "Moves on by itself after").
- **Scrolling a playlist:** the slides scroll freely through the whole playlist. The view follows the live slide when you
  click one or press Next. If you scroll away while a slide show runs, it stays where you put it.
- **Section macros:** right-click a playlist header to give its section a macro. It runs when you click an item in
  that section (or the header itself), and when the section's first slide goes live.
- **Edit a slide's picture:** right-click a slide (or the picture in Edit mode) and choose Edit picture to size
  it with Custom, without leaving Show mode.
- **Slide videos:** the live slide has a play bar for its video (pause, time left, drag to a time), and
  clicking the next slide ends a video slide's video.
- **Edit while the tracks run:** the slides follow the song the track app is playing, so someone can edit the
  announcements, add the sermon or fix another song during rehearsal and the room keeps the right lyrics.
- **Hover labels:** rest the pointer on any icon in the top bar (the clear buttons, previous and next, the panel
  buttons) to see what it does and its key.
- **Overlays for a middle screen:** drag pictures or videos onto the Overlays panel; a look that shows the Overlays
  layer only on the middle screen puts them there while the side screens keep the lyrics.
- **Sizing box:** Edit media shows the picture's outline with eight handles. Drag a corner to size it (it keeps
  its shape and grows from the opposite corner) or a side to stretch it; it stays on the slide.
- **Baptism Cue:** a switch in the left column, right under Churchfront Cues, that puts a phone's NDI camera on
  the side screens, with the live lyrics in a bar at the bottom. Press it again for back to normal: the slides, look
  and media underneath are never changed. Right-click it to pick the camera and screens, turn the words off, or change
  how they look. It reads the phone directly and only touches the screens picked, so OBS and the live stream stay with
  the video director. Needs the NDI runtime (see Requirements). Add more camera cues from the same menu.
- **Church builds:** the church's copy of this fork is a free download from the fork's
  [Releases page](https://github.com/JoelFernandez0306/churchfront-screens/releases/latest) (`Innovation-Screens.zip`),
  built by CI from main. It is not notarized, so the first open needs System Settings, Privacy and Security, Open
  Anyway. Later builds install from the app menu's Check for Updates (or Settings, General, Updates), or by
  themselves between 2 and 4 AM when nothing is on the screens. Updates keep the library (Documents/Innovation Screens, or Documents/Churchfront Screens on a Mac that already had it) and all
  settings; if macOS asks whether a new build may use the Documents folder, allow it, or the app warns that its
  looks and themes did not load.
- **Network control:** RossTalk, TCP, UDP, OSC and HTTP commands, and a web remote for phones.

## Project layout

| Folder | What |
|---|---|
| `Sources/CueScreens` | The app (SwiftUI and AppKit): Model, Engine, Render, Output, Control, Sync, Import, Assistant, UI. |
| `Sources/CueScreens/SelfTests` | Development self-tests, compiled into debug builds only. |
| `Sources/CueScreensMCP` | The Claude connector, a stdio MCP server that forwards to the app. |
| `Sources/NDIBridge` | NDI in and out, loaded at run time. |
| `Sources/DeckLinkBridge` | Blackmagic output, built when the SDK headers are present. |
| `Tools` | Build and packaging scripts, with developer helpers in `Tools/dev`. See [Tools/README.md](Tools/README.md). |

The module and executable are still named `CueScreens`, the app's working name during development.

## Contributing and security

Contributions are welcome: see [CONTRIBUTING.md](CONTRIBUTING.md). Please report security problems privately, as
described in [SECURITY.md](SECURITY.md). Changes are listed in [CHANGELOG.md](CHANGELOG.md).

## License

Apache 2.0. See [`LICENSE`](LICENSE) and [`NOTICE`](NOTICE). ProPresenter is a registered trademark of Renewed Vision,
LLC; Innovation Screens is not affiliated with Churchfront or Renewed Vision. Other product names
are trademarks of their owners and are used only to describe compatibility.
