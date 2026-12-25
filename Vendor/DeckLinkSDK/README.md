# Blackmagic Desktop Video interface files

Innovation Screens sends screens to Blackmagic DeckLink and UltraStudio devices
through the Desktop Video driver. `include/` holds the interface files for that
driver, so every build has Blackmagic output.

- Version: Desktop Video SDK 12.0, macOS. Newer drivers keep these interfaces.
- License: at the top of each file. It allows anyone to use, copy and
  distribute the files as long as that notice stays in them, so do not remove it.
- Source: the copy OBS Studio publishes,
  https://github.com/obsproject/obs-studio/tree/31.0.0/plugins/decklink/mac/decklink-sdk

To use a newer SDK, replace the files with those from its `Mac/include` folder
after reading the license in them: later versions may have different terms. The
bridge in `Sources/DeckLinkBridge` handles SDK 11 and later.

## The driver

Each Mac with a Blackmagic device needs **Desktop Video** from Blackmagic's
support page (https://www.blackmagicdesign.com/support/). Approve its system
extension in System Settings, Privacy and Security, if macOS asks, and open
Innovation Screens again. Nothing from Blackmagic is needed on other Macs.

Screen setup lists each device by name and says whether it can do fill and key.
