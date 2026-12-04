<p align="center">
    <img src="./README_data/Banner.png" alt="Relay Connect">
</p>

# Relay Connect

> [!WARNING]
> ## ✨ This app is vibe coded
> Every change in this project was **written by AI (Claude by Anthropic)**, directed by **saantiqz**, who is not a developer.
> **No professional developer reviewed it.** It works on our devices, but expect bugs, rough edges and code you might write differently.
> **Read the code before you trust it**, and don't run it anywhere you can't afford a crash.

> [!IMPORTANT]
> Relay Connect is an **independent, unofficial** project. It is **not** made, supported or endorsed by Cider Collective. Please don't contact them about it; open an issue here instead.
>
> It's a **temporary community workaround**: this project will be retired once an official alternative is available.

[![Build IPA](../../actions/workflows/build-ipa.yml/badge.svg)](../../actions/workflows/build-ipa.yml)

Relay Connect is a remote for the Cider desktop music player. Browse your Apple Music library and search the catalog on your iPhone or iPad, tap anything, and it plays **on your PC**. Nothing plays on the phone itself, and there's **no MusicKit and no paid Apple Developer account** needed: every Apple Music request goes through the desktop app, using the account signed in on your PC.

**Current version: 4.1.1.** The app's Settings screen shows the version and credits.

## Features

- **Home**: Recently Played, Recently Played Songs, your mixes & recommendations, Heavy Rotation, Recently Added, Browse (charts) and Radio
- **Library**: Playlists, Albums, Artists, Songs, Recently Added, with infinite scroll, sorting (title / artist / date added) and search inside each section
- **Search**: the Apple Music catalog *or* your library, Top / Songs / Albums / Artists / Playlists, suggestions, recent searches
- **Album, playlist & artist pages**: artwork-coloured backgrounds, animated covers, Lossless / Hi-Res / Atmos badges, disc grouping, and Shuffle that starts on a random song
- **Long-press menus everywhere**: Play, Shuffle, Play Next, Play Later, Add/Remove Library, Add to Playlist, Love, Suggest Less, Go to Album/Artist, Share
- **Mini player** on every screen (tap for the full player; swipe to skip)
- **Full player**: Liquid Glass, lyrics (tap a line to seek), queue (reorder / remove), shuffle, repeat, autoplay, PC volume
- **Now Playing in iOS**: the PC's song shows in Control Center, on the lock screen and in the Dynamic Island, with play/pause, skip and seeking
- **iPhone volume buttons control the PC's volume**, even with the phone locked when Now Playing is on (toggle in Settings)
- **Multiple PCs**: switch between paired PCs, with auto-reconnect and a clear "Reconnecting to PC…" state
- **iPad**: sidebar layout with your playlists
- Control Center controls and Shortcuts

## Install

1. Open [**Releases**](../../releases) and download `RelayConnect-unsigned.ipa` from the latest release.
2. Sideload it with [Sideloadly](https://sideloadly.io/) or [AltStore](https://altstore.io/). A free Apple ID works (the app then needs re-signing every 7 days).
3. On your PC, make sure the Cider desktop app is running with remote control enabled in its settings.
4. Open Relay Connect, tap the computer icon, and pair your PC by scanning the QR code from the desktop app.

**Updating:** install the new IPA over the old app with the same Apple ID and don't change the bundle ID. Your paired PCs and settings are kept.

**Coming from "Cider Remote Connect" (the old name)?** Relay Connect has a new app ID, so it installs as a separate app. Delete the old one, install Relay Connect and pair your PC again once.

**Requirements:** iOS / iPadOS 26 or later, the Cider desktop app on Windows, macOS or Linux, and both devices on the same network (or a tunnel).

## Build it yourself

**On GitHub (no Mac needed):** every push runs the [Build IPA](../../actions/workflows/build-ipa.yml) workflow on a macOS runner. Open the latest run and download the `RelayConnect-unsigned-IPA` artifact. Releases are uploaded by hand; you can also run the workflow from a `v*` tag to have GitHub publish one.

**On a Mac with Xcode 26+:**

```bash
bash build-cider.sh
```

This clones the repo, builds an unsigned archive and writes `RelayConnect-unsigned.ipa` to your Desktop, with a progress bar.

## How it's put together

| Folder | What's there |
| --- | --- |
| `Data/Playback/` | `PlaybackController`: one shared Socket.IO connection to the active PC, now-playing state, commands, reconnects. `SystemNowPlaying`: Control Center / lock screen / Dynamic Island. `PhoneVolume`: volume-button bridge. |
| `Data/AppleMusic/` | `MediaItem` (safe model for any Apple Music resource), `AppleMusicAPI` (all requests via the desktop app's `amapi/run-v3`), `MediaActions` (play / queue / library actions + toasts) |
| `Views/Shell/` | Tab bar (iPhone), sidebar (iPad), mini player, routing, device picker |
| `Views/Home`, `Library`, `Search`, `Detail` | The screens |
| `Components/` | Shared UI: artwork, cards, song rows, shelves, context menus, backgrounds, haptics |

Some internal folder and project names still carry the original app's name; they aren't shown in the app.

Apple Music data is always read with optional casts (no `as!`, `try!` or force-unwraps), because responses often miss fields.

## Known limitations

- **Library edits** (Add/Remove from Library, Love, Add to Playlist) for items that aren't currently playing depend on your desktop app version forwarding write requests to Apple Music. If it doesn't, you'll see an error message. Liking or adding the *currently playing* song always works.
- Tapping a song in the middle of an album plays it and queues up to 50 following tracks, because the desktop app has no "start the album at track N" command. Shuffle works the same way: it queues up to 100 songs in a random order.
- **Now Playing** (Control Center / lock screen / Dynamic Island) works by playing silent audio on the phone while the PC plays, so other audio apps on the phone pause. Turn it off in Settings if you don't want that.
- With Now Playing turned off, the volume buttons only control the PC while the app is open on screen.

## Credits & license

- Based on **Cider Remote** ([ciderapp/Cider-Remote](https://github.com/ciderapp/Cider-Remote)) by Cider Collective (Lumaa and contributors), via the iOS 26 fork [DudeBeast01/Cider-Remote-4-test](https://github.com/DudeBeast01/Cider-Remote-4-test).
- Changes in this project: written by Claude (AI), directed by saantiqz.
- New name, icon and colours: Relay Connect doesn't use Cider Collective's name or brand assets.

Licensed under **[CC BY-NC-SA 4.0](LICENSE)**, the same as the original. You may share and adapt this work for **non-commercial** purposes, with credit, under the same license. This project modifies the original app: see the commit history for every change.

*Apple Music is a trademark of Apple Inc. Cider is a trademark of its owners. Relay Connect is not affiliated with Apple or Cider Collective.*
