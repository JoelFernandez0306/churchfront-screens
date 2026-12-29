# Innovation Screens

[![Build](https://github.com/JoelFernandez0306/churchfront-screens/actions/workflows/build.yml/badge.svg)](https://github.com/JoelFernandez0306/churchfront-screens/actions/workflows/build.yml)

A native Mac presentation app for churches: lyrics, scripture, sermon slides, media and announcements across every
screen in the room, the stage and the stream. It can be set up and run by talking to it through Claude.

Innovation Church's own version of [Churchfront Screens](https://github.com/Churchfront/churchfront-screens), made by
[Churchfront](https://churchfront.com) and changed for this church under the Apache 2.0 license. It shares its icon
style with the church's other apps (Innovation Video, Lyrics and Lighting).

## User guide

How to use every part of the app, with pictures, starts at [Quick start for a Sunday](#1-quick-start-for-a-sunday) below.
The same guide as a PDF: [Innovation-Screens-Guide.pdf](guide/Innovation-Screens-Guide.pdf).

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

<!-- guide:intro Innovation Screens puts lyrics, scripture, sermon slides, pictures, video and announcements on every screen in the room, the stage and the stream. It is the church's own presentation app for the Mac. -->
<!-- guide:start -->

## 1. Quick start for a Sunday

1. Open Innovation Screens. It opens on the service.
2. Check you are in **Show** mode (the switch at the top, or Control Command 1).
3. Under **Service** on the left, pick today's service.
4. Look at the **Outputs** on the right: they show what each screen is getting right now.
5. Click a slide to put it up. Press the **space bar** for the next one.
6. When something should come down, press **F1** to clear everything, or **F6** to go to the church logo.

| If you need to | Press |
|---|---|
| Next slide | Space, Right or Down |
| Previous slide | Left or Up |
| Jump to the chorus | C (V verse, B bridge, P pre-chorus, T tag, I intro, E ending) |
| Take the words down, keep the background | F2 |
| Take everything down | F1 |
| Next or previous item in the service | Command Down, Command Up |

## 2. The words this app uses

| Word | Meaning |
|---|---|
| **Presentation** | A song, sermon, scripture reading or announcement loop. It is made of slides. |
| **Playlist (service)** | The presentations for one service, in order. |
| **Screen** | One place a picture goes: the front screens, the stage TV, the stream. |
| **Layer** | Media, Slide, Announcements, Overlays and Messages sit on top of each other. Each can be cleared by itself. |
| **Look** | One switch that decides which layers, and which style, every screen shows. |
| **Theme** | How words look: font, size, color and where they sit. |
| **Overlay** | A picture, video or design that stays over the slides, such as a logo. |
| **Message** | A short notice, such as a call for a parent. |
| **Macro** | A button that does several things at once. |
| **Live** | On the screens right now. |

## 3. Installing and updating

You need a Mac with Apple silicon (M1 or later) and macOS 14 or later.

1. Download `Innovation-Screens.zip` from the [releases page](https://github.com/JoelFernandez0306/churchfront-screens/releases/latest) and unzip it.
2. Drag **Innovation Screens** into Applications and open it.
3. The first time, macOS blocks it. Go to System Settings, Privacy and Security, and press **Open Anyway**.
4. If macOS asks to use your Documents folder, allow it. The library is kept there.

**Updates:** choose **Check for Updates** in the app menu and press **Install now**. Otherwise a new version installs by itself between 2 and 4 in the morning. It never installs while something is on the screens.

## 4. A tour of the window

![Show mode: the service on the left, slides in the middle, and the screens on the right](guide/show.jpg)

- **Left:** the **Service** being run and the **Library** with everything you have.
- **Middle:** the slides. The live one is outlined.
- **Right:** the **Outputs** (a small picture of every screen), with **Overlays** and **Macros** in tabs below.
- **Top bar:** the mode switch, the look, previous and next, and the clear buttons. A clear button shows a mark while its layer is on. Rest the pointer on any icon to see what it does.

### The four modes

| Mode | For | Key |
|---|---|---|
| **Show** | Running the service. Volunteers stay here. | Control Command 1 |
| **Edit** | Building slides, macros and looks during the week. | Control Command 2 |
| **Stream** | Sending the live stream from this Mac. Hidden until turned on. | Control Command 3 |
| **Setup** | Plugging in screens, cameras, sound, MIDI and the network. | Control Command 4 |

**Command M** flips between Show and Edit.

### Panels you can show or hide

| Panel | Key |
|---|---|
| Playlists | Option Command 0 |
| Service strip | Option Command 1 |
| Media browser | Option Command 2 |
| Audio browser | Option Command 3 |
| Program and Next monitors | Option Command P |

The service strip, media and audio panels are kept out of **Show** mode in a new library, so volunteers see only what they need. Open them in **Edit** mode, or allow them in Show mode with **Customize** (section 5).

![Edit mode with the media browser open along the bottom](guide/media.jpg)

## 5. Running a service

- **Click a slide** to put it up.
- The slides of the whole service are in one long page. Scroll freely: the view goes back to the live slide when you click one or press Next.
- **Double-click** an item in the service to start it. Click once just to look.
- Next goes on into the following song at the end of an item. Announcement loops are skipped, so start those with a click.

![A song live on the screens](guide/live.jpg)

### Clearing

| Button | Key | Takes down |
|---|---|---|
| Clear all | F1 | Everything |
| Slide | F2 | The words |
| Media | F3 | Background pictures and video |
| Overlays | F4 | Logos and other overlays |
| Messages | F5 | Messages |
| To logo | F6 | Everything, then shows the logo |

Choose the logo once in Settings, General. With none chosen, To logo goes to black.

### Playing a video slide

The live slide gets a small play bar: pause, time left, and a bar to drag to another time. Clicking the next slide ends the video.

### Slides that change by themselves

Each presentation has a **seconds** box in its header, left of its settings button. Click it, type 10, and press **Set**. Click a slide to start. The slides go around, 10 seconds each, until you click something else. **0** turns it off.

A slide show also plays on screens whose look shows **Announcements** but not **Slide**, such as the stream in the Pre-service look.

![The slide show timer in a presentation's header](guide/rotate.jpg)

### By the clock

The clock strip shows what will happen with nobody pressing anything: countdowns, timed slides and music. Open it to **Hold** something, or **Fire now**.

### Locking down Show mode

**Customize Show Mode...** (View menu) chooses what volunteers can touch. Click any part to switch it between open, locked and hidden, then press **Done**. Next, Previous and Clear all always work.

![Customizing Show mode](guide/customize.jpg)

## 6. Building a service

### Make the playlist

![A service with headers](guide/service.jpg)

1. Open the **Playlists** tab on the left and press **+** at the bottom. The new playlist opens in the **Service** tab.
2. Name it for the day: right-click it in the Playlists tab and choose **Rename**.
3. Open the **Library** tab and drag songs into the service, or right-click a song and choose **Add to playlist**.
4. Drag items to put them in order.

### Find and order your playlists

![The Playlists tab](guide/playlists.jpg)

The **Playlists** tab lists every playlist. Double-click one to open it in the **Service** tab.

- **Drag** a playlist up or down to move it. Put the ones you use most at the top.
- Or click a playlist and press the **Up** and **Down** arrow keys. Click anywhere else and the arrows change slides again.
- Right-click for **Move to top**, **Rename**, **Duplicate**, **Export** and **Delete**.

A new playlist goes above last week's, below the ones you moved to the top. Moving playlists doesn't change their MIDI and remote numbers.

When you close the app and open it again, the service you had open comes back.

### Headers and placeholders

Right-click the empty space below the playlist:

- **Add header** divides the service, such as Pre-service, Worship and Message. Dragging a header moves everything under it.
- **Add placeholder** keeps a spot, such as "Sermon", until the slides are ready. Drop a presentation on it later.

Right-click a header to give it a color or a **Macro**. The macro runs when that part of the service starts, so the look can change by itself.

### Add the songs from Planning Center

![Importing a service's songs](guide/planning-center.jpg)

1. Right-click a playlist and choose **Import from Planning Center**.
2. The first time, paste the Application ID and Secret from [Planning Center](https://api.planningcenteronline.com/oauth/applications) (make a Personal Access Token there) and press **Save and test**.
3. Find the service and press **Import songs**.

Only the worship songs come in, at the end of the playlist, in that week's keys. Importing the same service again adds only the new songs. A song with no slides yet comes in as a placeholder with its name. Bring that song into the Library and import again, and it takes the placeholder's place.

### Bring in a whole plan

In **Settings, General** connect **Planning Center** or the **church website** once. Then open **Import...** (Command I), find the service and make its playlist. Songs are matched to your library by CCLI number and then by title.

From the church website, a song your library doesn't have gets its slides from the words kept on the website, or from its chord chart. A song or item with no slides anywhere, such as "Offering", comes in as a placeholder: a dashed spot in the playlist, left out of the slide area. Drop a presentation on it, or right-click it to make new slides. The window lists what each song used and what is missing.

**Do this once on the Mac that has your songs** (after **Import everything** from ProPresenter): in **Settings, General, Church website** press **Send song words to the website**. After that every plan brings its slides to any Mac. Words already on the website are never replaced. Making a playlist also sends the words of its songs when the website has none.

### Take a service to another Mac

Select playlists in the Playlists tab, or presentations in the Library, then right-click and choose **Export**. The file includes their media. Drop it on the Library of the other Mac.

## 7. Songs and slides

### Add a song from lyrics

![New song from lyrics](guide/new-song.jpg)

1. Choose **New Song from Lyrics...** (Shift Command N).
2. Type the title, CCLI number and author.
3. Paste the words. Put section names on their own line, such as `[Verse 1]` or `Chorus`. A blank line starts a new slide.
4. Press **Create**.

### Import songs

![The Import window](guide/import.jpg)

**Import...** (Command I) takes ProPresenter 6 and 7 files, Keynote, plain text, SongSelect lyrics, ChordPro and OpenLyrics. Pictures, a zip of pictures or a PDF come in as one presentation. Songs you already have are skipped.

**Moving from ProPresenter:** press **Import everything**. It brings every library, playlist, prop, picture, video and sound over in one step. ProPresenter's files are only read, and your library is backed up first. Press it again any time: new and changed presentations, pictures and playlist items come in, and anything you changed here stays. A list of what to check is shown at the end and saved in the library folder as "ProPresenter import report.txt". Themes, looks, stage layouts and macros don't come over.

### Edit slides

![Editing slides in Edit mode](guide/edit.jpg)

Switch to **Edit** mode and open a presentation. Click a slide to see its words and what it does when it goes live. Right-click it and choose **Edit slide**, double-click it, or press **Edit**, for the slide editor. It works in Show mode too. The editor fills the window, with the slides on the left, the slide in the middle and every option in tabs on the right. The service, monitors and outputs come back when you press **Done**.

![The slide editor](guide/editor.jpg)

- Double-click words to type on the slide.
- Drag an object to move it. Drag one of the eight dots around it to size it: the side you pull moves and the opposite side stays put. Hold **Shift** on a corner to keep its shape, or **Command** to turn off snapping.
- **Drag a picture or video onto the slide** from Finder, or from the **Media** tab. It lands where you drop it. Drop it beside the slide and it lands in the middle.
- **Text**, **Shape** and **Media** above the slide add something too.
- The bar above the slide sets font, size, color, alignment and readability (outline, bar behind the words, shadow).
- Drag a slide in the list on the left to put it anywhere, also in another section. A line shows where it will land. Drop it on a section's name or its **+** to add it to that section. Or right-click it and choose **Move to**.
- **Edit as text** shows all the words as plain text. Change them and press **Apply**.
- Drag the edges between the three parts to make the slide bigger or smaller.
- **Compact** switches to a smaller editor with the service, monitors and outputs around it. **Big editor** switches back. It opens the way you left it.
- **Command Z** undoes. **Done** closes.

The tabs on the right:

| Tab | What it changes |
| --- | --- |
| **Object** | What you picked on the slide: its words, font, colors, effects, place and size |
| **Slide** | This slide's label, timing, background, sound, transitions and stage notes |
| **Build** | How the words arrive, for this slide or for all of them |
| **Actions** | What happens when the slide goes live, and its chords |
| **Media** | Your pictures and videos, to drag onto the slide |
| **All slides** | Type, theme, arrangement, transitions and copyright |

Right-click a slide in the grid to copy, paste, duplicate, disable or delete it, or to add a new one after it.

**Change a slide's name:** right-click it, choose **Slide name**, and pick **Verse 1**, **Chorus**, **Bridge** or any other. It works in Show mode too, so there is no need to open the editor.

- The names the song already uses are at the top. **Other...** lets you type your own.
- Only that slide changes, and the slides stay in the same order. Slides next to each other with the same name become one section.
- To rename the whole section at once, use **All 4 slides in Chorus** (with your number and name) at the bottom of the same menu.
- If the section is sung more than once in the arrangement, the name changes each time it is sung.

**Disable slide** and **Delete slide** change only the slide you right-clicked, even when the arrangement sings that section several times. That one time then has its own copy of the section, so fix a typo there separately. **Command Z** undoes.

### Arrangements

An arrangement is the order you sing the sections. Open the presentation's settings, make a **New arrangement**, and click or drag sections in, as many times as you sing them. The words are only written once, so fixing a typo fixes every chorus.

![Building an arrangement](guide/arrangement.jpg)

### Chords

Right-click a song and choose **Edit chords**.

![The chord editor](guide/chords.jpg)

- Click the words to add a chord. Drag it to move it. Click it to change it.
- Pick a chord at the top once to place it many times.
- **Copy chords to** puts one verse's chords on the others.
- Change the key to move every chord. **Done** closes; changes save as you go.

Chords show on stage screens only.

### Scripture

![The Bible window](guide/bible.jpg)

1. Choose **Bible...** (Shift Command B).
2. Type a reference, such as `John 3:16` or `1 Cor 13:4-7; Psalm 23`. Short names work.
3. Set how many words go on a slide and whether verse numbers show.
4. Press **Show now**, **Add to service** or **Make slides**.

The King James Version is built in.

## 8. Pictures, video and sound

### The media browser

Open it with Option Command 2. **Library** holds what you added, **Cameras and inputs** shows live sources, and **Folders** shows folders on this Mac without copying them.

- **Click** a picture or video to play it behind the words.
- **Drag** it onto a slide to play with that slide. In Edit mode, dropping it on the slide itself places it as an object.
- **Right-click** for loop, mute, collections, **Use as logo**, and **Show on** to pick which screens show it.

### Adjusting a picture or video

![Edit media](guide/edit-media.jpg)

Right-click it and choose **Edit**. Drag a corner to size it or a side to stretch it. You can also zoom, flip, change color, blur a busy background, trim a video, and set its speed, volume and what happens at the end.

### Music

![The audio browser](guide/audio.jpg)

Open the audio browser with Option Command 3. Make a **New music playlist** for walk-in music and drop files on it. Double-click to play. **Shuffle**, **Loop** and **Crossfade** are per playlist. **Fade out** ends it gently.

The **mixer** under the outputs has faders for Music, Video and Main. Double-click a fader to put it back to normal.

## 9. Overlays, messages and timers

### Overlays

![The Overlays tab](guide/overlays.jpg)

Press **Add** in the Overlays tab for a picture or video, a blank one to design, or ProPresenter's props. Click one to show it and again to take it off. **Shows on** picks the screens. This is how a center screen can keep a cross or logo while the side screens show lyrics.

Right-click an overlay and choose **Edit overlay** to open it in the same big editor slides use. Every overlay is on the left, so you can go from one to the next without closing. Drop a picture on the overlay to add it, or on the list to make a new overlay. The tabs on the right are **Object** (what you picked), **Overlay** (its name, and taking itself down after some seconds) and **Media**. If the overlay is on the screens, it says **Showing now** and your changes show there right away.

### Messages

![Messages](guide/messages.jpg)

Fill in the blanks, such as the child's name in "Parent of {Child}", and press **Show**. **Hide** takes it down. **Stage message** sends words only to the people on stage, with ready ones such as **Wrap it up** and **Two minutes**.

### Timers

![Timers](guide/timers.jpg)

| Kind | Does |
|---|---|
| Countdown | Counts down from a length of time |
| Count down to a time | Counts down to a clock time |
| Count down to the next service | Uses the service times in Settings, General |
| Elapsed | Counts up |

Press **Start**, **Stop** or **Reset**. Add or change timers and messages in **Settings, Timers, Messages, Overlays**. Drag a timer onto a slide to start it when that slide goes live.

## 10. Macros

![Editing a macro in Edit mode](guide/macros.jpg)

A macro does several things with one press, such as switch to the Worship look, clear announcements and start a timer.

1. In **Edit** mode open **Macros** and press **New macro**.
2. Name it and pick a color and icon.
3. Add steps from the list: looks, clears, slides, timers, media, messages, music, stage layouts, MIDI and more. Drag them into order. **Wait** pauses between steps.
4. Press **Run now** to try it.

**A moment of the service:** tick this for macros like Worship or Sermon, and the button stays lit until the next moment runs.

In Show mode the macros are in a tab under the outputs. **Number keys 1 to 9, and 0,** run the first ten. Right-click one and choose **Edit macro** to change it. Drag a macro onto a slide to run it with that slide.

## 11. Looks, themes and stage layouts

Open the window with **Shift Command L**. It can stay open beside the main one.

### Looks

![Looks](guide/looks.jpg)

A look says what every screen shows. For each screen, choose the layers it shows, the theme for its words, and whether it uses a **lower third** (words in a bar at the bottom, for the stream). Scripture and sermon pictures can have their own place on the stream.

Switch looks from the menu in the top bar, or with a macro.

### Themes

![Themes](guide/themes.jpg)

A theme sets the font, size, color, alignment, text box and background. Drag the text box on the preview to move it, or any of the eight dots around it to size it. Choose which kinds of presentation use it by default. Changing a theme changes every slide that uses it.

### Stage layouts

![Stage layouts](guide/stage.jpg)

What the band and pastor see: current and next words, notes, chords, clock, timers and stage messages.

- **Add item**, then drag it to move it. Click it and drag any of the dots around it to size it.
- Right-click an item for its font, size, color and where its words sit.
- **Show on stage now** puts it up. Drag a layout onto a slide to switch when that slide goes live.

### Lower thirds

![Adding a lower third](guide/lower-thirds.jpg)

Press the plus beside **Lower thirds** and pick a starting style. Then design the bar used on the stream: its position, color, logo, words and how it comes in. Then pick it for a screen in a look.

## 12. Setting up screens

### Connect a screen

![Screen Setup](guide/screen-setup.jpg)

1. Plug in the display. Open **Screen setup** from the top bar.
2. Pick a screen, such as Front Screens, and choose its **output**: a display, a window, a Blackmagic device or NDI.
3. Turn the screen on.

> Choosing a display covers it straight away. Don't choose the one you are working on.

- **Command 1** shows or hides every output at once.
- Right-click any screen's picture to edit how it looks, open its settings, or **add a screen like it** (useful for two matching side screens).
- If a display is unplugged, the app says so and uses it again when it comes back.

### Send a screen to OBS over NDI

1. Install [NDI's free runtime for Mac](https://downloads.ndi.tv/SDK/NDI_SDK_Mac/libNDI_for_Mac.pkg) once on the Mac that runs Screens. It is needed even if ProPresenter or another app on that Mac already sends NDI, because those apps keep their own copy inside themselves.
2. In **Screen setup**, set the screen's output to **NDI** and type a name. Keep **Alpha** on if OBS should show only the words, with the camera behind them.
3. The line beside the name changes to "Appears as" and the name to pick in OBS. If the runtime is missing, a warning and a download button show there instead. NDI starts by itself once the installer is done.

**Taking over from ProPresenter without changing OBS:** OBS lists each NDI source as the computer's name with the source's name in brackets, such as `BOOTH-MAC (Stream)`. Type the part inside the brackets as the NDI name and turn on **Use this name exactly**. Turn off that NDI output in ProPresenter first, because two sources with one name on the same Mac get mixed up. OBS finds it by itself only if Screens runs on the same Mac as ProPresenter did; from another Mac, pick the source again in OBS.

### A projector that is off

A Mac only sees displays that are turned on. The app remembers the ones it has seen, so you can set up a screen while the projectors are off:

1. In **Screen setup**, open the screen's **output** and look under **Displays that are off**.
2. If the projector isn't there yet, pick **Type a display's name** and type it exactly as the Mac or ProPresenter shows it, such as **PT-VMZ51 (2)**.
3. The output says **not connected** until the projector is on. Then the picture goes there by itself.

> With two projectors of the same model, turn both on the first time. The Mac only numbers them **(1)** and **(2)** while both are on. Then press **Identify displays** to check which is which.

### A Blackmagic UltraStudio or DeckLink

1. Install **Desktop Video** from [blackmagicdesign.com/support](https://www.blackmagicdesign.com/support) if the Mac doesn't have it. Plug the device in, then open Innovation Screens.
2. In **Screen setup**, open the screen's **output** and pick the device under **Blackmagic**, such as **UltraStudio Monitor 3G**.
3. Set **Format** to what the screen accepts, such as **1080p 60**.

> Only one app at a time can use the device. While ProPresenter is sending to it, Innovation Screens waits, and takes over within about ten seconds of ProPresenter letting go.

### Canvases

A canvas spreads one picture across several screens, such as three LED walls. Make one in Edit mode, under **Canvases**, and list its screens from left to right.

![Canvases](guide/canvases.jpg)

### Baptism Cue and other cameras

**Baptism Cue**, in the left column, shows a phone's camera on the side screens with the words in a bar below.

1. Right-click it and choose **Edit the look...** Pick the camera and the screens. [NDI's free runtime](https://downloads.ndi.tv/SDK/NDI_SDK_Mac/libNDI_for_Mac.pkg) must be installed, and the phone must be on the same network with its camera app open.
2. Press it to show the camera. Press it again to go back to normal.

![Editing a camera cue](guide/camera-cue.jpg)

It never changes what the live stream shows.

## 13. Setup: sound, MIDI, network and following

Setup (Control Command 4) has a page for each kind of connection.

### Video out and Video in

![Setup, Video out](guide/setup-video-out.jpg)

**Video out** lists every port and which screen feeds it, with a **test pattern**.

![Setup, Video in](guide/setup-video-in.jpg)

**Video in** lists cameras, capture cards and NDI sources, and holds the switch for sending the stream from this Mac.

### Audio

Choose where the app's sound goes, and which inputs are the guide track, the lead singer and the sound for recording.

### MIDI

![Setup, MIDI](guide/setup-midi.jpg)

Shows which MIDI is heard, what each note does, and a monitor of what just came in. **Triggers** tie a note to an action: press **Learn** and send the note.

### Network

![Setup, Network](guide/setup-network.jpg)

- **Accept control from other computers** lets an iPad running Innovation Lyrics, a Stream Deck on another computer or a phone reach this Mac. List their addresses to allow only those.
- **Phone remote** needs a password set here. The page shows the address to open on the phone.
- **Try a command** tests words such as `next`, `clear all`, `look Service` or `macro Sermon`.

### Sync and timecode: slides that follow the band

![Setup, Sync and timecode](guide/setup-sync.jpg)

A click always wins over these.

| Follower | How it works |
|---|---|
| **Innovation Lyrics** | Already on. The song needs the same name in both apps, or the same place: song 1 of the Lyrics set is the first song of the current playlist (headers aren't counted). Mark its sections or triggers in Lyrics. Loops, jumps and spontaneous mode are followed too: a part counted in on the fly has its first slide up from the count. Each trigger stays on its slide when slides are added, removed or moved here, even while the song plays. |
| **Sections from MIDI** | A note at each section puts that section up. |
| **Guide track** | The app hears the spoken "Verse 2" or "Chorus" and changes the section. |
| **Follow the singer** | The app listens to the lead vocal and moves on at the last words. |
| **Follow ProPresenter** | Shows the same slide ProPresenter has up, for running side by side. |

**Slides come up** sets how early each slide appears. Raise it if words feel late.

**Adjust Timing...** (Option Command T) shows every slide on the song's timeline so you can nudge one or all of them.

## 14. Recording and streaming

![The Record tool](guide/record.jpg)

- **Record** (Edit mode, Screens and tools): choose a screen and its sound, then press **Record**. The file goes to the Movies folder.
- **Stream mode** makes this Mac send the live stream. Turn it on in Setup, Video in. Then pick the input, the stream screen, and the destinations with their stream keys, and press **Go live**. **End broadcast** stops every destination.

> At this church OBS runs the live stream, so Stream mode stays off.

Streaming from this Mac needs the free `ffmpeg` tool installed.

## 15. Working with Claude

In **Settings, Connections** press **Add to Claude** and choose Install in the Claude app. Then ask for things in plain words, such as "build Sunday's service with these four songs" or "make slides from the pastor's notes". It asks you first before deleting anything or going live. In Edit mode, **Changes today** lists what was changed, and any one can be taken back.

## 16. Settings

Innovation Screens menu, **Settings...** (Command comma).

![Settings](guide/settings.jpg)

| Page | What is there |
|---|---|
| Video Outputs | Screens and where they go |
| Audio | Sound output, guide track, singer and recording inputs |
| Automation and Control | Followers, MIDI, network control and triggers |
| Connections | Claude and picture-making keys |
| Library and Backups | Where the library is, backups, missing media |
| General | Service times, transitions, logo, Planning Center, church website, updates |
| Looks and Themes | Looks, themes, stage layouts and lower thirds |
| Macros | Every macro |
| Timers, Messages, Overlays | Add and change them |

### Backups

![Library and Backups](guide/settings-library.jpg)

A copy of your slides and settings is saved every day. **Back up now** makes one by hand, and **Restore...** goes back to one. Pictures and videos are not in the backup, so keep them in a safe folder. This page also lists missing media, with **Locate...** to find each file.

## 17. When something is wrong

| Problem | Try this |
|---|---|
| Nothing on a screen | Press Command 1 in case outputs are hidden. Check the screen's output in Screen setup and the cable. |
| A projector isn't in the output list | It is off, or the Mac mirrors it. Turn it on, or pick it under **Displays that are off**. |
| The UltraStudio isn't in the output list | Open Blackmagic Desktop Video Setup and check that it sees the device. Then open Innovation Screens again. |
| The UltraStudio shows nothing | Quit ProPresenter, which may still be using it. Check the **Format** in Screen setup. |
| The words don't show on one screen | Check the look: does that screen show the Slide layer? |
| Something is stuck on the screens | F1 clears everything. Check Overlays and Messages. |
| Slides move by themselves | A follower or the slide show seconds is on. Look at Setup, Sync and timecode, and the seconds in the header. |
| Slides don't follow the song | Is the song's name the same as in Innovation Lyrics, or is it at the same place in the current playlist as in the Lyrics set? Are its sections or triggers marked there? |
| A button is locked or missing | Show mode is customized. View menu, Customize Show Mode. |
| Pictures or videos are missing | Settings, Library and Backups, then Locate. |
| No sound | Check the mixer's Main fader and the sound output in Setup, Audio. |
| The app says it could not open its settings file | Allow the Documents folder in System Settings, Privacy and Security, Files and Folders. Quit and open the app again. |
| Something was changed by mistake | Command Z, or restore yesterday's backup. |

## 18. Keyboard shortcuts

| Key | Does |
|---|---|
| Space, Right, Down | Next slide |
| Left, Up | Previous slide |
| Command Down / Up | Next / previous item |
| C V B P T I E | Chorus, verse, bridge, pre-chorus, tag, intro, ending |
| 1 to 9, 0 | Run one of the first ten macros (Show mode) |
| F1 | Clear all |
| F2 F3 F4 F5 | Clear slide, media, overlays, messages |
| F6 | To logo |
| Command 1 | Show or hide every output |
| Control Command 1 2 3 4 | Show, Edit, Stream, Setup |
| Command M | Flip between Show and Edit |
| Shift Command N | New song from lyrics |
| Command I | Import |
| Shift Command B | Bible |
| Shift Command L | Looks, themes and stage |
| Option Command T | Adjust timing |
| Option Command 0 1 2 3 | Playlists, service, media, audio |
| Option Command P | Program and Next monitors |
| Command F | Search the library |
| Command Z, Shift Command Z | Undo, redo |
| Command , | Settings |

**Help, Innovation Screens Help** shows the main keys inside the app.

<!-- guide:end -->

## Keeping the guide current

Any change to what the app does updates the guide above in the same pull request. The guide is the text between the
`guide:start` and `guide:end` comments, and its pictures are in `guide/`. Make the PDF again with
`python3 Tools/guide/build_pdf.py .` and see [Tools/guide](Tools/guide/README.md) for taking new pictures.

## Requirements

- macOS 14 or later.
- To build: Xcode 26 or the matching Command Line Tools (Swift 6.2, macOS 26 SDK).
- Optional: Blackmagic Desktop Video for DeckLink output, and [NDI's free runtime for Mac](https://downloads.ndi.tv/SDK/NDI_SDK_Mac/libNDI_for_Mac.pkg) for NDI ([ndi.video](https://ndi.video)). An app that carries its own copy of NDI, such as ProPresenter, does not count. NDI® is a registered trademark of Vizrt NDI AB.

## Building

```sh
swift build                      # debug build, self-tests included
Tools/make_app.sh release        # makes "Release/Innovation Screens.app"
```

Blackmagic DeckLink and UltraStudio output is part of every build; the Mac with the device needs Blackmagic's Desktop
Video driver (see [`Vendor/DeckLinkSDK/README.md`](Vendor/DeckLinkSDK/README.md)). NDI is loaded at run time from the shared NDI runtime when it is installed ([ndi.video](https://ndi.video)).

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
  first. Running it again brings what is new or changed in ProPresenter, including pictures placed on slides and media
  in playlists, and leaves alone what was changed here. The full report is saved in the library folder. Themes, looks, stage layouts and macros are not brought over.
- **Overlays:** pictures, videos or designs that sit over what a screen shows, such as a middle screen's cross or logo.
  They have a tab beside Macros under the screens in Show mode (Overlays opens first) and a tab in Edit mode. Press Add for a picture or video, a blank
  overlay, or the props from ProPresenter; click one to show it and again to take it
  off. The "Shows on" line picks the screens. Props are
  read from ProPresenter's own files, so videos play, trimmed and looped as they were there. Adding them again turns
  still pictures from an earlier import into the originals. Props with words, color effects or stretched pictures come
  over as ProPresenter's picture of them when it is open with Network on. Edit overlay in the right-click menu opens the
  big editor, with every overlay in a list on its left.
- **MIDI note map:** notes on one channel select playlists and items, fire slides, clear layers and run macros, with
  the velocity as the number. The default numbers follow the layout in ProPresenter's published MIDI settings.
- **Presentation API:** answers the documented requests of ProPresenter's published network API on a port of its own,
  so playback and show apps built for that API can drive Innovation Screens. It has no password, as that API has
  none: other computers reach it only when Setup > Network allows them.
- **Follow ProPresenter:** reads ProPresenter's live slide through its published API (read only) and shows the same
  slide here, for a stream or stage output beside ProPresenter.
- **Church website:** a church running its own planning site (the church-platform project) can pull each
  Sunday's plan, keys, words and ChordPro charts, and save the words of songs that have none there. See Settings, General, Church website.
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
- **Playlists tab:** every playlist, beside Service and Library. Drag one, or click it and press Up or Down, to reorder;
  right-click to import a Planning Center service's worship songs into it. The app reopens on the last service used.
- **Playlist headers:** drag a header in Service to move it with everything under it. Right-click the empty space
  below the playlist to add a header or placeholder, then type its name; drag a new header above the items it is for.
- **Slide show timer:** the seconds in each presentation's header, left of its settings button, make its slides change
  by themselves. Click it, type 10, and every slide stays up 10 seconds and goes around until you click something else.
  0 turns it off. One slide can still have its own time (Edit mode, "Moves on by itself after"). It shows on every
  screen whose look has the Slide or the Announcements layer.
- **Scrolling a playlist:** the slides scroll freely through the whole playlist. The view follows the live slide when you
  click one or press Next. While the slides change by themselves (Innovation Lyrics, a slide show, MIDI), scroll or pick
  another item and the view stays where you put it, so there is time to find a slide and edit it. The screens keep
  changing. Press Back to live at the bottom of the slides, or click a slide, and the view follows again.
- **Section macros:** right-click a playlist header to give its section a macro. It runs when you click an item in
  that section (or the header itself), and when the section's first slide goes live.
- **Edit a slide's picture:** right-click a slide (or the picture in Edit mode) and choose Edit picture to size
  it with Custom, without leaving Show mode.
- **Slide names:** right-click a slide and choose Slide name to make it a Verse, Chorus, Bridge and so on (or type a
  name), for that slide or its whole section, without leaving Show mode.
- **Slide videos:** the live slide has a play bar for its video (pause, time left, drag to a time), and
  clicking the next slide ends a video slide's video.
- **Edit while the tracks run:** the slides follow the song the track app is playing, so someone can edit the
  announcements, add the sermon or fix another song during rehearsal and the room keeps the right lyrics.
- **Hover labels:** rest the pointer on any icon in the top bar (the clear buttons, previous and next, the panel
  buttons) to see what it does and its key.
- **Overlays for a middle screen:** drag pictures or videos onto the Overlays panel; a look that shows the Overlays
  layer only on the middle screen puts them there while the side screens keep the lyrics.
- **Sizing box:** everything sized by hand has the same box with eight dots: a theme's text box, objects on a slide,
  overlays, pictures in Edit media, stage items and screens on a canvas. Pull a side or corner and the opposite one
  stays put. In Edit media a corner keeps the picture's shape, a side stretches it, and it stays on the slide.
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
| `Sources/DeckLinkBridge` | Blackmagic output, built with the interface files in `Vendor/DeckLinkSDK`. |
| `Tools` | Build and packaging scripts, with developer helpers in `Tools/dev`. See [Tools/README.md](Tools/README.md). |

The module and executable are still named `CueScreens`, the app's working name during development.

## Contributing and security

Contributions are welcome: see [CONTRIBUTING.md](CONTRIBUTING.md). Please report security problems privately, as
described in [SECURITY.md](SECURITY.md). Changes are listed in [CHANGELOG.md](CHANGELOG.md).

## License

Apache 2.0. See [`LICENSE`](LICENSE) and [`NOTICE`](NOTICE). ProPresenter is a registered trademark of Renewed Vision,
LLC; Innovation Screens is not affiliated with Churchfront or Renewed Vision. Other product names
are trademarks of their owners and are used only to describe compatibility.
