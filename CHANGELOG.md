# Changelog

All notable changes to Innovation Screens are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## Unreleased

### Added
- Slides follow Innovation Lyrics' spontaneous mode: as a part is counted in, its first slide goes up and stays until
  the part starts, then its slides follow the triggers each time it repeats. While the band holds, the last words stay.
- Church website: a song the library doesn't have gets its slides from the words kept on the website. Send song words
  to the website (Settings, General) saves this library's words there, for songs that have none, and so does making a
  playlist. The result says what each song used and what is missing.
- A big slide editor that fills the window: the slides on the left, the slide as large as it fits in the middle, and every
  option in tabs on the right (Object, Slide, Build, Actions, Media, All slides). Pictures and videos can be dragged from
  the Media tab or Finder onto the slide, or beside it. It replaces the full editor that was behind More. Compact keeps
  the smaller editor with the service, monitors and outputs around it.
- Edit overlay opens the same big editor for overlays, with every overlay on the left to go from one to the next. A
  picture or video on an overlay can now be cropped and adjusted there, and Undo works.
- A song's author, publisher, year and CCLI number can be changed in the editor, under All slides.
- Any slide can be dragged anywhere in the slide editor, in its own section or into another, in the slide list, the
  compact editor's strip and the chord editor. A line shows where it lands, holding near an edge scrolls, and "Move to" in a
  slide's right-click menu sends it to a section.
- Slide name in a slide's right-click menu: make it a Verse, Chorus, Bridge and so on, or type a name, without opening
  Edit mode. It changes that slide, or its whole section, and never the order the slides play in.
- A Playlists tab beside Service and Library, holding every playlist (they were a section of the Library). Drag a
  playlist, or click it and press Up or Down, to put the most used ones at the top. The order is separate from the
  numbers MIDI and remotes use, which stay newest first.
- Import from Planning Center in a playlist's right-click menu: pick a service and its worship songs are added to that
  playlist, in the plan's keys. Songs already there are not added twice.
- A how-to guide with pictures of every part of the app, in the README and as a PDF in `guide`. The pictures and the PDF
  are made again with the scripts in `Tools/guide`.
- An NDI output can use its name exactly as typed, without "Innovation Screens" in front, so OBS finds it under the name
  another app used. It is a switch under the NDI name in Screen Setup, off unless turned on.
- Blackmagic DeckLink and UltraStudio outputs work in the released app, which was built without them until now. An
  output that is unplugged or in use by another app is tried again until it opens.
- A screen can be set to a projector that is off: Screen setup remembers the displays it has seen, and a display it
  has never seen can be typed by name. The picture goes there once the display is on.

### Changed
- The name of the project this app started from is gone from the app, the Claude connector and the docs. The apps it can
  work with are now called Custom Tools Cues, Lights and Tracks, and the slide link is Custom Tools Sync; the link itself,
  its port and its messages are the same, so Innovation Lyrics keeps working. The library folder, settings, keys, macOS
  permissions and updates carry on as they were. `LICENSE` and `NOTICE` keep the original copyright, as the license requires.
- The updater finds new builds by the repository's number, so renaming the repository on GitHub doesn't stop updates.
- Play from the top in Innovation Lyrics takes the screen for its song at once: the service section's header macro runs and pre-service slides come down (or the song's blank opening slide goes up), instead of waiting for the song's first trigger.
- Scrolling, or picking another item, while the slides change by themselves (Innovation Lyrics, MIDI, following
  ProPresenter or the singer) leaves the view there, and it is still there after editing. A Back to live button at the
  bottom of the slides goes back to the live one.
- The app opens on the service that was open when it was last used, instead of always the next one coming up.
- Planning Center songs are matched to the library by CCLI number first, then by title.
- One adjustment box everywhere: the theme editor, the slide and overlay editor, Edit media, stage layouts and canvas
  screens all have the same box with eight dots. The side or corner being pulled follows the pointer and the opposite
  one stays exactly where it is, also for a turned object. Dots at the edge of the slide stay fully in reach. The
  theme, stage and canvas boxes used to have one corner only.
- Dragging a box is smoother: the library is saved once, when the drag ends, instead of at every step, and stage items
  and canvas screens no longer shake or move in steps. A screen that is live takes the new size when the drag ends.
- The church's copy is now called Innovation Screens, with the icon the church's apps share. A copy installed under
  the earlier name updates as usual and renames itself on its next launch. Its library in Documents stays where it is
  and stays in use. NDI outputs are now named "Innovation Screens ..." instead of
  the earlier name, so pick them again in OBS or other receivers.

### Fixed
- Just before a loop or a NEXT jump in Innovation Lyrics, the first line of the section that would have followed no
  longer shows for a moment. The section that really comes next is up instead.
- A plan from the church website no longer fills the slide area with rows of headings: an item with no slides is a
  placeholder to drop slides on, and only the plan's own headings are headers.
- A slide show that goes around shows every slide on a screen whose look has Announcements but not Slide, such as the
  stream in the Pre-service look. Only slides whose picture is the slide's media changed there; one with a picture or
  words placed on the slide left the picture before it up.
- Clicking a slide in the compact editor's strip could quit the app when the song had just lost a section. The editor's slide
  lists, the arrangement, the words being typed on a slide and the stage layout editor now follow the item itself, not
  its place in the list.
- A slide trigger from Innovation Lyrics stays on its slide when the song's slides are added, removed or moved here,
  even while it plays. They went by number, so removing an extra chorus put up the slide two before the right one.
  Each slide sent to Lyrics now carries a ref (the slide and which time it comes round), Lyrics sends it back with
  each trigger, and a changed arrangement is sent to Lyrics again within a second.
- Disable slide and Delete slide (and Command-X and Delete on the slide grid) change only the slide that was picked. They
  used to change it every time the arrangement sings its section, so one click could take out every chorus.
- A song number from Innovation Lyrics counts only the songs of the current playlist, the way Lyrics numbers its set.
  A playlist that opens with a header (such as "Worship" from a Planning Center import) gave no song for song 1.
- A Mac without the shared NDI runtime no longer just reads "NDI isn't installed", which was confusing where another app
  already sends NDI from its own copy. Screen Setup, camera cues and Video in now say why it is needed and link straight
  to NDI's installer, and NDI outputs start by themselves once it is installed.
- "Import everything" from ProPresenter brings over what it used to miss. Importing again now updates presentations that
  changed in ProPresenter (new before-service pictures, for example) and keeps the ones changed here. Pictures and
  videos placed on a slide come over, as do those put straight in a playlist, those kept only in ProPresenter's media
  bins, and library folders that are links to another place. A playlist already here gets the songs and media it
  lacked. With two ProPresenter libraries on a Mac, the one used last is read, the Import window says which it is, and
  the report names the other. HEIF, AVIF and JFIF pictures come in. The whole report is saved in the library folder as
  "ProPresenter import report.txt", with any presentation ProPresenter lists that is not here.
- Every screen moves to the slide that was clicked. Now and then a screen (the stream, the stage or a side screen)
  stayed on the last slide's words.
- Scrolling a playlist's slides no longer springs back or gets stuck partway, which left the sidebar as the only way
  to move to another section.
- A slide show changing slides by itself no longer pulls the view back while you scroll through other songs. Clicking
  a slide or pressing Next follows the live slide again.
- The macro editor in Settings no longer starts under the window's title bar, which cut off the search field, the
  macro's name, color and Run it now, and the top of the list of steps to add.
- Words with chords above them follow the stage item's text position; they always sat at the top left.
- A lower third with no accent or no word build, and a picture box with no border, stay that way after a relaunch;
  they came back with the default ones.
- A look's stream settings (the scripture lower third and the sermon picture box) are kept when the library is
  read again; they were dropped at every launch, so they seemed to vanish after an update.
- Installing an update no longer stops at the Quit question, so an overnight install finishes by itself.
- When the library's settings file can't be read at launch (for example, macOS has not yet allowed a new build to
  use the Documents folder), the app says so instead of quietly starting on the starting looks and themes.

### Added
- Slide triggers from Innovation Lyrics: a song's triggers (a slide number at each time in the track, made on Lyrics'
  Triggers screen) arrive with its map and time the song's slides, replacing the timing from its sections, so the
  slides follow the track through loops and jumps. A song number from Lyrics picks the same numbered item of the
  current playlist when that item is a presentation, the way a playback app's song number picks a playlist item.
  Lyrics can ask for a song's slides (number, group and words) to show on its Triggers screen.
- A self-test that plays Innovation Lyrics' side of Custom Tools Sync over a real connection to the sync port and
  checks that the song's slides follow its playhead, jumps and stop.
- ProPresenter's props come over as what they are made of: videos play (trimmed and looped as in ProPresenter), and
  pictures keep their place, size and see-through background. They are read from the workspace's own props file, so
  ProPresenter needn't be open. Importing props again replaces the still pictures an earlier import made; overlays
  changed since are left alone.
- Slide show timer: the seconds in every presentation's header, left of its settings button, rotate all its slides
  without setting each one. It starts counting right away when the presentation is live, and 0 turns it off.
- Dragging a playlist header moves its whole section, and it lands between other sections. A header with nothing under
  it goes exactly where it is dropped. Right-click the empty space below a playlist to add a header or placeholder,
  with its name ready to type.
- Overlays in Show mode: Overlays and Macros are two tabs under the screens, Overlays first, with an Add button for a picture or video, a blank overlay, or the
  props from ProPresenter. The "Shows on" line is now a menu that picks which screens show overlays, in this look or
  in every look. It can be locked or hidden in Customize Show mode.
- ProPresenter's props come over as overlays, in Import everything or from the Overlays section, through its published
  network API. A prop named like a file in the media bin uses that file; any other comes over as a still picture.
- Stage layouts: choose where an item's words sit inside its box (top, middle or bottom, and left, center or right),
  and its font, weight and capitals, beside the canvas or by right-clicking the item. The right-click menu also has
  size, color, duplicate, front, back and delete.
- Import everything from ProPresenter (Import sheet, Switching from ProPresenter): all libraries, playlists and media
  in one step, with progress and a list of what to check. Songs with one name in two libraries both come in, the
  second named for its library, and playlists point at the right one. Playlists that share a name both come in.
  Media is copied without holding up the app and never fills the disk. Timers, messages and playlist arrangements come
  from ProPresenter's published network API when it is open. A folder copied from another computer works too.
- Importing a folder also reads ProPresenter 6 files in it.
- Right-click a macro in Show mode and choose Edit macro to open it in the macro editor.
- A full-size chord editor. Right-click a song (its slides, or its name in Service or the Library) and choose Edit
  chords: the song's slides move to the left and the whole song opens as one chord sheet in the middle. Click the
  words to add a chord, drag chords to move them, pick a chord once and place it many times, copy a verse's chords
  to the other verses, change key, and fix chords whose slide has new words. Done goes back. The small chord section in
  the slide editor stays, with an Open full editor button.
- Camera cues, starting with the Baptism Cue: a switch right under Custom Tools Cues puts a phone's NDI camera (or any
  camera) on chosen screens, and pressing it again gives them back. The screens change only once a picture is
  arriving, the live words can show in a bar of their own over it, and slides, tracks and macros carry on underneath.
  Screens that may feed the stream are left out unless picked, and are marked in the editor. Right-click to edit.
- Church website: the church's own service planning site as a plan source (Settings, General, Church website, and
  a Church website section in the Import sheet). A plan becomes a playlist: songs match the library by CCLI number,
  then title, or are built from the site's ChordPro chart; each song gets the week's key and, when it has no chords
  yet, the site's chords. Read only, https only, with the site's address and key in the keychain. The assistant
  gets a read-only `church_plan` tool; the connection itself stays the operator's.
- Stream layouts, set per screen in a look and kept apart from the room's themes: a scripture lower third (the new
  Scripture panel starter: taller, wraps the verse over up to five lines, reference small on its own line), and a
  sermon picture box, so a picture on a sermon slide shows in a framed box in an upper corner, or on one side, while the
  speaker stays in view through the key. Videos stay full screen.
- Lower thirds can keep the last line small below (a scripture's reference) and wrap the first line over more lines
  before shrinking (maxLines).
- Sermon notes with marks: read_document with marks returns colored text and highlights (Word, RTF, OpenDocument,
  Google Docs, PDF highlights) so "make slides from anything in red or highlighted" works. The assistant also keeps
  scripture slides short enough for the stream.
- Church builds and updates: the fork's CI zips a release app on every run and publishes it as a GitHub release
  (tagged build-<date stamp>) from main. Settings, General, Updates checks that page, notes a new build in the
  activity log, and installs it only when the operator presses Install and nothing is on the screens: it downloads,
  checks the app's identifier and signature, quits, swaps the app in place and opens it again. The app menu has
  Check for Updates, and a waiting build installs by itself between 2 and 4 AM when nothing is on the screens.
- Outputs: right-click a screen's picture to edit how it looks in the live look (the Looks window scrolls to its
  card), open Screen Setup, add a new screen, or add a screen like it (a copy with the same settings in every look
  and its own output off, for side screens that show the same thing). The Outputs header has the same Add menu.
- The macros sit open under the screens in Show mode (they still fold from their header), and macro buttons keep
  each word whole.
- Scripture placement: a "Scripture, left side" starter (a tall panel down the left, beside the speaker), Edit
  buttons beside a look's lower-third pickers, and taller lower thirds (height up to 1000).
- Section macros: right-click a playlist header, Macro, to pick the macro its section runs (Walk-in for
  Pre-service, Service for Worship). It runs once when the first slide from that section goes live, before the
  slide, and the header shows its name.
- Playlist headers and placeholders have Rename on their right-click menu; a placeholder also has Add slides, which
  puts a new presentation of the chosen type in its place, named after it, and opens it for typing.
- The theme editor's Preview picker turns into a menu when the pane is narrow, so the name and the Default theme
  for chips are no longer cut off at the left.
- Show on: a video or picture's right-click menu (media bin and slides) picks the screens it shows on: as the look
  decides, all screens, or any screens by name, stage screens included. The sound still plays. A video picked for a
  stage screen plays there over the stage layout, so people on stage can follow it while the room sees the words.
- Edit mode's slide list: the whole row picks the slide, a slide with only a picture or video is named after it
  instead of "(empty)", and its right-click menu has Actions too.
- Pictures and videos on a slide resize freely from any corner (Shift or the lock keeps their shape), the picture
  stretching to the box. Edit media has a Custom size: width and height set apart, with a corner to drag.
- Clicking a playlist item runs its section's macro right away (once per section), so the look changes as soon as
  the operator moves to Pre-service or Worship, not at its first slide. Clicking the header runs it again.
- Edit picture or Edit video on a slide's right-click menu in Show mode opens Edit media (with Custom size) for
  the picture dropped on the slide, or for any picture or video placed on it. In Edit mode, right-click a placed
  picture or video for the same, or right-click the slide's full-screen picture to edit it, make it a movable
  object, or remove it.
- The live slide shows a play bar when its video plays (a video slide or a video placed on the slide): play or
  pause, time gone and time left, and a bar to drag to another time, without going to the outputs.
- Clicking another slide while a video slide's video plays ends the video and takes the new slide. A video behind
  words (a background) and media played from the media bin stay as before.
- Lyrics stay on the song being played while the operator works elsewhere. A connected track app (Booth Tracks
  names its song in every message) always leads its own song's slides, whatever is open. In Edit mode, MIDI section
  markers, guide-track calls and MIDI map triggers act on the song on the screens, not the one being edited, and a
  newly cued song no longer swaps out the slides someone is editing or the announcements they have open.
- The top bar's icons say what they do when the pointer rests on them (Clear overlays, Clear video and pictures,
  Stop audio, Next playlist item and the rest, with their keys). The Mac's own tooltips don't show in that bar, so
  the app draws its own label under the icon.
- Overlays panel, for a middle screen that shows something of its own: drag a picture or video onto the panel to
  make an overlay, right-click one to edit, duplicate or delete it, and the panel says which screens the current
  look shows overlays on. The overlay on screen stays highlighted.
- Editing a video on a slide: the preview no longer leaves trails of old frames around a picture that doesn't
  fill the frame (the same fix reaches the screens), and the sizing box with its corner shows for every fit, so
  dragging the corner switches to Custom. Top bar icons show one hover label instead of two.
- A slide's right-click Edit opens the editor on that slide, not the one last edited in that presentation.
- Installing an update reopens the app. The installer waited for every process from the old copy, including the
  screens engine, which stays up after the app quits, so it waited for ever. It now waits for the app (a minute at
  most), stops the engine and its guard, swaps the app and opens it, and writes each step to
  ~/Library/Logs/CueScreens/Update.log.
- Edit media's sizing box has eight handles, as on the slide editor's canvas: a corner keeps the picture's shape
  and grows from the opposite corner, a side moves only that edge, and a picture on the slide can't be pulled or
  moved past its edges. It replaces the single round corner, which grew the picture from its centre.
- Edit mode's canvas takes drops: a picture or video from Finder or the media bin becomes an object centred where it
  is dropped (and goes in the media bin), a sound becomes the slide's audio.
- A slide's right-click menu has Actions: remove any action, or add a macro, look, stage layout, overlay, timer,
  music or clear.

## 0.2.0 - 2026-12-01

### Added
- MIDI note map: notes select playlists and items, fire slides, clear layers and run macros.
- Presentation API: answers the requests documented for ProPresenter's network API on a port of its own, so
  playback and show apps built for that API can drive the app.
- Follow ProPresenter: shows the slide ProPresenter has live, read through its published API.
- `Tools/dev/run_selftests.sh`, contributor docs and a CI build.

### Changed
- Self-tests are compiled into debug builds only.
- The app's folders and NDI outputs use its name: a new library goes in the app's folder in Documents, recordings in
  its folder in Movies, and NDI outputs appear as the app's name and the output's. A Mac with an existing
  CueScreens folder keeps using it, so no library or recording moves. NDI receivers set up for "CueScreens <name>"
  need to pick the new source name once.
- NDI loads only the shared NDI runtime (installed from ndi.video; it comes with the free NDI SDK for Apple), not
  copies inside NDI's own apps. A Mac with only NDI Tools needs the runtime installed once. Screen Setup links to
  ndi.video next to the NDI output.
- The Chord Charts folder is the folder last picked a chart from, or Documents/Chord Charts, instead of a fixed
  company folder.
- The packaged app and the Claude connector include LICENSE and NOTICE; Settings, About opens them. NOTICE gives the
  KJV text's source and says it isn't public domain in the United Kingdom.
- CI runs the main self-test suite on every pull request.
- Release builds no longer carry the path of the folder they were built in.

### Security
- The new integrations are off in a new library, reach other computers only through Setup > Network, and can't be
  switched on by the Claude connector.
- The web remote keeps its password for the open tab only, not in the browser for good, and an address that gets the
  password wrong five times in a minute is refused for a minute.
- Custom Tools Sync over UDP carries only playback position (song, section, transport). Cue and command messages,
  which act on the screens, need a TCP connection, since a UDP sender's address can be faked.
- Apps found on the network by Bonjour (Custom Tools Sync playback apps, Custom Tools Tracks show feeds) are judged by
  the address they reach, against Setup > Network, before anything they send is acted on or they get slide text.
  Apps on this Mac always pass, whether Bonjour finds them on loopback or the Mac's own network address.
- Changing Setup > Network closes open connections the new setting no longer allows (control ports, Sync and
  Custom Tools Tracks).
- Network commands are refused when what they do would put another app's window or a camera on screen, however
  they're worded ("go to camera", a media bin item, a canvas command). Macros and text mappings set up here still can.
- Every connector tool that reads a file back to Claude (import, chord charts, audio timing, documents) asks first
  for a path outside the usual document folders.
- A macro or slide action Claude adds that sends RossTalk asks first, like HTTP, TCP, UDP and OSC. Every action type
  now says whether it sends off this Mac, so a new one can't be missed.
- The Custom Tools Tracks address set by hand is the operator's setting; Claude can set it only with a yes.
- Sync, Custom Tools Tracks and connector messages have a size limit, and Sync takes at most 32 connections.
- The web remote's password is kept in the keychain (moved from the app's preferences on first launch).
- Release builds ignore the Planning Center test settings (`CUESCREENS_PCO_BASE`, `CUESCREENS_PCO_TOKEN`), so
  Planning Center credentials only ever go to Planning Center.

## 0.1.0

- First public release.
