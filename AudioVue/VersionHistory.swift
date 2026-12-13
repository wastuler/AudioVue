import Foundation

/// Release notes shown on the About panel's Version History page.
/// Add a new entry at the top for each release.
struct VersionEntry: Identifiable {
    let version: String
    let notes: String
    var id: String { version }
}

enum VersionHistory {
    static let entries: [VersionEntry] = [
        .init(version: "1.0.59", notes: "Help & FAQ explains how to delete a source tile."),
        .init(version: "1.0.58", notes: "Fixed: radio stream links that end in a format name (like …/groovesalad-128-mp3), including the SomaFM example, are now accepted."),
        .init(version: "1.0.57", notes: "New Help & FAQ page (About ▸ Help & FAQ, or ? on Add Source) explaining sources, links, Sonos Favorites, playback and privacy, with search."),
        .init(version: "1.0.56", notes: "Add Source now takes TIDAL and Deezer links and internet radio or audio links (no account needed), and shows example links you can tap to try."),
        .init(version: "1.0.55", notes: "Fixed: the last album art no longer lingers on the Now Playing card after a room is stopped."),
        .init(version: "1.0.54", notes: "When a room is stopped, the Now Playing card shows \"Nothing Playing\" instead of the last song."),
        .init(version: "1.0.53", notes: "A \"None\" tile in Sources stops the room, including the TV, and shows as selected while the room is stopped."),
        .init(version: "1.0.52", notes: "A faint AudioVue logo now sits in the background of the home screen."),
        .init(version: "1.0.51", notes: "Pasting a YouTube or YouTube Music link in Add Source now explains how to add it through Sonos Favorites instead."),
        .init(version: "1.0.50", notes: "The AudioVue icon now appears on the About screen, and saved sources sync through iCloud."),
        .init(version: "1.0.49", notes: "The playlist or station playing in a room is highlighted in Sources with a green check and \"Playing\", just like the TV tile."),
        .init(version: "1.0.48", notes: "New room layout: playback, shuffle, repeat and volume sit together on a Now Playing card, with your sources on their own card below. Added a Repeat button (off, all, one)."),
        .init(version: "1.0.47", notes: "Shuffle: a shuffle button next to the playback controls turns shuffle on or off for the playlist or album playing in a room, and long-pressing a playlist tile offers Shuffle Play."),
        .init(version: "1.0.46", notes: "The build number now updates automatically with every build, so each TestFlight upload gets a new one."),
        .init(version: "1.0.45", notes: "Add Source: the link box has a clear (x) button, and its heading now reads \"Add from a URL link\"."),
        .init(version: "1.0.44", notes: "The home screen lists each speaker's model and serial number under its room."),
        .init(version: "1.0.43", notes: "Speaker Info: tap ⓘ on a room to see each speaker's model, serial number, software version, IP and MAC address, with a Copy button."),
        .init(version: "1.0.42", notes: "The About panel now shows the app's tagline and a short description under the logo."),
        .init(version: "1.0.41", notes: "A Mute button at the start of each room's volume presets mutes the whole room. Tapping a preset unmutes."),
        .init(version: "1.0.40", notes: "Stop All Rooms now also stops rooms playing the TV, by switching them off the TV input."),
        .init(version: "1.0.39", notes: "Sonos account sign-in is left out of this version. Everything in AudioVue works over your home network without an account."),
        .init(version: "1.0.38", notes: "Removed Developer Settings from the Sonos Account page."),
        .init(version: "1.0.37", notes: "Paste now checks the clipboard first: only a valid Spotify or Apple Music link is filled in, and a link inside share text is picked out automatically."),
        .init(version: "1.0.36", notes: "Add Source: a Paste button next to the link box fills in a copied Spotify or Apple Music link."),
        .init(version: "1.0.35", notes: "Edit volume presets in place: long-press a preset to set it to the current volume or type a new level. Its name is kept."),
        .init(version: "1.0.34", notes: "iCloud sync for Sources: your tiles stay the same on every device signed in to your Apple ID. Turn it on or off in About ▸ iCloud."),
        .init(version: "1.0.33", notes: "Removed the Stop button from the room screen. Stop All Rooms on the home screen is still available."),
        .init(version: "1.0.32", notes: "The About panel always shows the app logo at the top, using the app icon if no separate logo image is present."),
        .init(version: "1.0.31", notes: "Added a second built-in Spotify playlist tile. Built-in tiles now also appear after updating, and stay gone if you remove them."),
        .init(version: "1.0.30", notes: "Simplified app icon: the tablet now shows a single play button."),
        .init(version: "1.0.29", notes: "App icon update: a small tablet showing the app now sits in front of the waveform lens."),
        .init(version: "1.0.28", notes: "New AudioVue app icon: a sound waveform inside a glowing lens ring."),
        .init(version: "1.0.27", notes: "Volume presets: save the current volume under the volume bar and tap to recall it. Long-press a preset to rename or delete it."),
        .init(version: "1.0.26", notes: "Added a Privacy Statement to the About panel."),
        .init(version: "1.0.25", notes: "Added a Version History page to the About panel."),
        .init(version: "1.0.24", notes: "The app is renamed AudioVue, so the name no longer uses the Sonos trademark. The bundle ID, project, sign-in callback (audiovue://oauth), redirect page and About screen are renamed to match."),
        .init(version: "1.0.23", notes: "Removed the green and red status icons from the home screen. The room list now sits under your Sonos system name, with a room count. Tap the pencil to rename it."),
        .init(version: "1.0.22", notes: "Each room on the home screen shows what's playing (song and artist, station, TV, Paused or Stopped)."),
        .init(version: "1.0.21", notes: "Added an About screen (ⓘ at the top left of the home screen). It shows the version and build, developer info, device details, a Copy App Info button and a trademark notice. Set your details in SonosVue/AppInfo.swift."),
        .init(version: "1.0.20", notes: "Add Source is now one panel. It lists your Sonos Favorites, with a box at the bottom for pasting a Spotify or Apple Music link."),
        .init(version: "1.0.19", notes: "Each room on the home screen shows its state: a green check when it's playing and a red stop icon when it's stopped. Tapping a green check stops that room."),
        .init(version: "1.0.18", notes: "Added Apple Music links and Sonos Favorites as sources (Pandora, radio, SiriusXM, Amazon Music and others). The + tile is now Add Source."),
        .init(version: "1.0.17", notes: "The home screen title is now SonosVue, with a Rooms heading above the room list."),
        .init(version: "1.0.16", notes: "Added a stop button to each room on the Rooms list."),
        .init(version: "1.0.15", notes: "Added a Stop button on each room screen and Stop All Rooms on the Rooms list. Sonos has no software power-off, so stopping lets the speakers drop to low-power idle."),
        .init(version: "1.0.14", notes: "Added the app icon in Assets.xcassets/AppIcon."),
        .init(version: "1.0.13", notes: "The Add Playlist field now always opens empty, and its placeholder reads \"Paste Spotify link\"."),
        .init(version: "1.0.12", notes: "Moved Info.plist out of the source folder to fix the \"Multiple commands produce … Info.plist\" build error."),
        .init(version: "1.0.11", notes: "The app is renamed SonosVue. Its bundle ID, project, callback scheme (sonosvue://oauth) and redirect page are all renamed to match."),
        .init(version: "1.0.10", notes: "\"Playlists\" is now \"Sources\". Watch TV moved into it as a TV tile alongside the playlist tiles."),
        .init(version: "1.0.9", notes: "Removed the Your Services button and toolbar icon."),
        .init(version: "1.0.8", notes: "Spotify playlist tiles on the room screen. Your playlist is pre-loaded."),
        .init(version: "1.0.7", notes: "The account screen is now a plain \"Sign in to Sonos\" page. The integration key lives in SonosCredentials.swift."),
        .init(version: "1.0.6", notes: "Added a Sonos account sign-in screen (Control API OAuth)."),
        .init(version: "1.0.5", notes: "The pause button is disabled while the TV is playing."),
        .init(version: "1.0.4", notes: "Error 701 on pause is handled. Live streams fall back to Stop, and TV and \"nothing loaded\" get clear messages."),
        .init(version: "1.0.3", notes: "The room list auto-refreshes, with a choice of interval."),
        .init(version: "1.0.2", notes: "Added a Your Services button that opens the Sonos app."),
        .init(version: "1.0.1", notes: "Added Watch TV, which switches a soundbar to its HDMI input."),
        .init(version: "1.0.0", notes: "First version, with discovery, rooms, now playing, play controls, volume and grouping."),
    ]
}
