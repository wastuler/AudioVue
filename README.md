# AudioVue

A SwiftUI iPhone and iPad app that controls Sonos speakers directly over the home network (UPnP on port 1400). No account, no server.

By Renewed Joy Creative Inc. · https://www.joyrenewed.com/audiovue/

## Features

- Rooms and groups, playback, shuffle and repeat, volume with presets, TV input, None (stop), Stop All Rooms
- Sources: Sonos Favorites, and pasted links for Spotify, Apple Music (including stations), TIDAL, Deezer, Pandora stations, SiriusXM channels, and internet radio or audio files
- Tiles or list layout, a foldable and sortable My Sources section, tile Info, export and import (`.audiovue` files)
- Home Screen and Lock Screen widgets, and a Lock Screen / Dynamic Island card (Live Activity)
- AudioVue Pro (StoreKit 2, one-time purchase `my.audiovue.pro`) and iCloud sync of source tiles

## Project layout

| Folder | Target | What's in it |
| --- | --- | --- |
| `AudioVue/` | AudioVue (app) | App, views, Sonos control (`Sonos/`), Pro (`Store/`), widget bridge (`Widget/`) |
| `AudioVueWidget/` | AudioVueWidgetExtension | Home Screen / Lock Screen widgets and the Live Activity views |
| `AudioVueShared/` | both | Small Sonos client and the Live Activity types and buttons |

The app shares the room list, volume presets and Pro status with the widget through the App Group `group.my.audiovue`.

## Build

Open `AudioVue.xcodeproj` in Xcode and run on an iPhone on the same Wi‑Fi as the Sonos system. Bundle IDs: `my.audiovue` and `my.audiovue.widget`. `AudioVue.storekit` provides a local test purchase for Pro.

Each change bumps `MARKETING_VERSION` (1.0.N, all four entries in the project) and `CURRENT_PROJECT_VERSION`, and adds a line to `VersionHistory.swift`. The build number is stamped automatically (UTC `yyyyMMdd.HHmm`) by the "Auto Build Number" script phases.

## Support site

Help, support and privacy pages live in the separate `wastuler/joyrenewed-site` repository. The in-app Help (`Views/HelpView.swift`) and the support page are kept in step.
