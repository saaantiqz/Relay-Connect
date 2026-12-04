<p align="center">
    <img src="./README_data/AppBanner.png" alt="Cider Remote Banner">
</p>

# Cider Remote Connect (unofficial fork)

> [!WARNING]
> ## ✨ This fork is vibe coded
> Every change in this fork was **written by AI (Claude by Anthropic)**, directed by **saantiqz**, who is not a developer.
> **No professional developer reviewed it.** It works on our devices, but expect bugs, rough edges and code you might write differently.
> **Read the code before you trust it**, and don't run it anywhere you can't afford a crash.
>
> This is **not** an official Cider app and is **not** made or supported by [Cider Collective](https://cider.sh/).
> Please don't report bugs from this fork to them — open an issue here instead.

[![Build IPA](../../actions/workflows/build-ipa.yml/badge.svg)](../../actions/workflows/build-ipa.yml)

Browse your Apple Music library and search the catalog on your iPhone or iPad, tap anything, and it plays **in Cider on your PC**. Nothing plays on the phone itself, and there's **no MusicKit and no paid Apple Developer account** needed. Every Apple Music request goes through Cider, using the account signed in on your PC.

## Features

- **Home**: Recently Played, Recently Played Songs, your mixes & recommendations, Heavy Rotation, Recently Added, Browse (charts) and Radio
- **Library**: Playlists, Albums, Artists, Songs, Recently Added, with infinite scroll, sorting (title / artist / date added) and search inside each section
- **Search**: Apple Music catalog *or* your library, Top / Songs / Albums / Artists / Playlists, suggestions, recent searches
- **Album, playlist & artist pages**: artwork-coloured backgrounds, animated covers, Lossless / Hi-Res / Atmos badges, disc grouping, and Shuffle that starts on a random song
- **Long-press menus everywhere**: Play, Shuffle, Play Next, Play Later, Add/Remove Library, Add to Playlist, Love, Suggest Less, Go to Album/Artist, Share
- **Mini player** on every screen (tap for the full player; swipe to skip)
- **Full player**: Liquid Glass, lyrics (tap a line to seek), queue (reorder / remove), shuffle, repeat, autoplay, PC volume
- **iPhone volume buttons control the PC's volume**, even with the phone locked when Now Playing is on (toggle in Settings)
- **Multiple PCs**: switch between paired Cider PCs, with auto-reconnect and a clear "Reconnecting to PC…" state
- **iPad**: Cider-style sidebar with your playlists
- **Now Playing in iOS**: the PC's song shows in Control Center, on the lock screen and in the Dynamic Island, with play/pause, skip and seeking (plays silent audio on the phone to do this; can be turned off in Settings). This replaces the original app's Live Activity.
- Control Center controls and Shortcuts from the original app still work

**Current version: 4.1.1** — the app's Settings screen shows the version and these credits.

## Install

1. Open [**Releases**](../../releases) and download `CiderRemote-unsigned.ipa` from the latest release.
2. Sideload it with [Sideloadly](https://sideloadly.io/) or [AltStore](https://altstore.io/). A free Apple ID works (the app then needs re-signing every 7 days).
3. On your PC, make sure Cider is running with remote control enabled in its settings.
4. Open the app, tap the computer icon, and pair your PC by scanning Cider's QR code.

**Updating:** install the new IPA over the old app with the same Apple ID and don't change the bundle ID. Your paired PCs and settings are kept.

**Requirements:** iOS / iPadOS 26 or later, Cider 2 / 3 on Windows, macOS or Linux, and both devices on the same network (or a Cider tunnel).

## Build it yourself

**On GitHub (no Mac needed):** every push runs the [Build IPA](../../actions/workflows/build-ipa.yml) workflow on a macOS runner. Open the latest run and download the `CiderRemote-unsigned-IPA` artifact. Releases are uploaded by hand; you can also run the workflow from a `v*` tag to have GitHub publish one.

**On a Mac with Xcode 26+:**

```bash
bash build-cider.sh
```

This clones the repo, builds an unsigned archive and writes `CiderRemote-unsigned.ipa` to your Desktop, with a progress bar.

## How it's put together

| Folder | What's there |
| --- | --- |
| `Data/Playback/` | `PlaybackController`: one shared Socket.IO connection to the active PC, now-playing state, commands, reconnects. `SystemNowPlaying`: Control Center / lock screen / Dynamic Island. `PhoneVolume`: volume-button bridge. |
| `Data/AppleMusic/` | `MediaItem` (safe model for any Apple Music resource), `AppleMusicAPI` (all requests via Cider's `amapi/run-v3`), `MediaActions` (play / queue / library actions + toasts) |
| `Views/Shell/` | Tab bar (iPhone), sidebar (iPad), mini player, routing, device picker |
| `Views/Home`, `Library`, `Search`, `Detail` | The screens |
| `Components/` | Shared UI: artwork, cards, song rows, shelves, context menus, backgrounds, haptics |

Apple Music data is always read with optional casts (no `as!`, `try!` or force-unwraps), because responses often miss fields.

## Known limitations

- **Library edits** (Add/Remove from Library, Love, Add to Playlist) for items that aren't currently playing depend on your Cider version forwarding write requests to Apple Music. If it doesn't, you'll see a "Cider couldn't do that" message. Liking or adding the *currently playing* song always works.
- Tapping a song in the middle of an album plays it and queues up to 50 following tracks, because Cider has no "start the album at track N" command. Shuffle works the same way: it queues up to 100 songs in a random order.
- **Now Playing** (Control Center / lock screen / Dynamic Island) works by playing silent audio on the phone while the PC plays, so other audio apps on the phone pause. Turn it off in Settings if you don't want that.
- With Now Playing turned off, the volume buttons only control the PC while the app is open on screen.

## Credits & license

- Original app: **[Cider Remote](https://github.com/ciderapp/Cider-Remote)** by [Cider Collective](https://cider.sh/) (Lumaa and contributors).
- This fork is based on [DudeBeast01/Cider-Remote-4-test](https://github.com/DudeBeast01/Cider-Remote-4-test).
- Fork changes: written by Claude (AI), directed by saantiqz.

Licensed under **[CC BY-NC-SA 4.0](LICENSE)**, the same as the original. You may share and adapt this work for **non-commercial** purposes, with credit, under the same license. This fork modifies the original app: see the commit history for every change.

*Cider and Apple Music are trademarks of their respective owners. This project is not affiliated with Cider Collective or Apple.*
