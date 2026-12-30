import SwiftUI

/// Help & FAQ: how AudioVue works, how sources and Sonos Favorites work, and troubleshooting.
/// Opened from About and from the ? button on Add Source. Searchable.
struct HelpView: View {
    @State private var search = ""
    @State private var expanded: Set<String> = []

    private var sections: [HelpSection] {
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return HelpSection.all }
        return HelpSection.all.compactMap { section in
            let items = section.items.filter {
                $0.question.localizedCaseInsensitiveContains(query) || $0.answer.localizedCaseInsensitiveContains(query)
            }
            return items.isEmpty ? nil : HelpSection(title: section.title, systemImage: section.systemImage, items: items)
        }
    }

    var body: some View {
        List {
            if search.isEmpty {
                Section {
                    Text("\(AppInfo.appName) controls the Sonos speakers in your home over your Wi‑Fi. It doesn't need a Sonos account, and it never asks you to sign in to a music service.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            ForEach(sections) { section in
                Section {
                    ForEach(section.items) { item in
                        DisclosureGroup(isExpanded: Binding(
                            get: { !search.isEmpty || expanded.contains(item.id) },
                            set: { open in
                                if open { expanded.insert(item.id) } else { expanded.remove(item.id) }
                            })
                        ) {
                            Text(LocalizedStringKey(item.answer))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .padding(.vertical, 4)
                                .textSelection(.enabled)
                        } label: {
                            Text(item.question)
                                .font(.subheadline.weight(.medium))
                        }
                    }
                } header: {
                    Label(section.title, systemImage: section.systemImage)
                }
            }
            if sections.isEmpty {
                ContentUnavailableView.search(text: search)
            }
        }
        .navigationTitle("Help & FAQ")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: "Search help")
    }
}

// MARK: - Content

struct HelpSection: Identifiable {
    let title: String
    let systemImage: String
    let items: [HelpItem]
    var id: String { title }
}

struct HelpItem: Identifiable {
    let question: String
    let answer: String       // Markdown: **bold** and links are supported
    var id: String { question }
}

extension HelpSection {
    static let all: [HelpSection] = [
        HelpSection(title: "What Works with AudioVue", systemImage: "hifispeaker.2", items: [
            HelpItem(question: "Is AudioVue only for Sonos?",
                     answer: "Yes. AudioVue works only with **Sonos** speakers. It doesn't control Bose, JBL, Samsung, LG, Denon HEOS, Bluesound, Yamaha or other brands, and it isn't a Bluetooth or AirPlay player."),
            HelpItem(question: "Which Sonos speakers are supported?",
                     answer: "Any Sonos speaker connected to your Wi‑Fi should work. AudioVue has been tested on **Beam**, **Beam Ultra** and **Playbar** soundbars, **Era 100** surround speakers, and a **Play:5** on an older S1 system; the others are expected to work the same way.\n\n• **Soundbars** (with the TV tile): Beam, Beam Ultra and Playbar (tested), Arc, Arc Ultra, Ray and Playbase\n• **Speakers:** Era 100 (tested, including as surrounds), Play, One, One SL, Era 300, Five, Play:1, Play:3, Play:5 (tested on S1), and IKEA Symfonisk\n• **Components:** Amp, Port, Connect, Connect:Amp, and Sub. Surrounds and subs are part of their soundbar's room, not separate rooms\n• **Portable:** Move, Move 2, Roam and Roam 2, while they're on Wi‑Fi"),
            HelpItem(question: "Which Sonos products don't work?",
                     answer: "**Sonos Ace** and **Ace Ultra** headphones, and portable speakers (Move, Roam) while they're in **Bluetooth mode**. AudioVue only reaches speakers over Wi‑Fi."),
            HelpItem(question: "Does it work with older Sonos systems (S1)?",
                     answer: "Yes. AudioVue has been tested on a Play:5 running S1. It didn't appear automatically, so it was added by IP address and then worked normally. Older models may not appear on their own. If one is missing, tap **+** on the home screen and add it by its IP address."),
            HelpItem(question: "Is AudioVue made by Sonos?",
                     answer: "No. AudioVue is an independent app and isn't affiliated with or endorsed by Sonos. It uses the local network controls built into Sonos speakers. These aren't an official public Sonos service, so a future Sonos update could change how some features work."),
        ]),

        HelpSection(title: "Getting Started", systemImage: "play.circle", items: [
            HelpItem(question: "Can I try AudioVue without Sonos speakers?",
                     answer: "Yes. Open the **Sample Room**: tap **Explore the Sample Room** on the \"Looking for Sonos…\" screen, or in **Add Speaker by IP** tap **Use the Sample Room** (or enter 127.0.0.1), or turn on **About ▸ Show Sample Room** to add it to your room list. It's a pretend room with a TV, sample sources and songs. Nothing plays, but play, skip, volume, presets, mute, shuffle, repeat, None and TV all work, so you can see how AudioVue looks with real speakers."),
            HelpItem(question: "What do I need to use AudioVue?",
                     answer: "Sonos speakers set up in the Sonos app, and your iPhone on the **same Wi‑Fi network** as the speakers. AudioVue finds them automatically. No Sonos account or sign-in is needed."),
            HelpItem(question: "Why does AudioVue ask for Local Network access?",
                     answer: "That's how it finds and talks to your speakers on your Wi‑Fi. If you tapped Don't Allow, turn it on in **Settings ▸ Privacy & Security ▸ Local Network ▸ AudioVue**."),
            HelpItem(question: "AudioVue finds my speakers but says Sonos is blocking it.",
                     answer: "Sonos has **Connection Security** settings that can turn off the local control AudioVue uses. In the Sonos app, go to **Account ▸ Privacy & Security ▸ Connection Security**, and turn **UPnP on**, then try again in AudioVue. UPnP is on unless someone turned it off, and turning it off also stops the Sonos app for Mac and Windows. The **Authentication** and **Guest Access** settings don't affect AudioVue, so you can leave them however you like."),
            HelpItem(question: "No rooms show up. What can I try?",
                     answer: "Check that your iPhone is on the same Wi‑Fi as your speakers (not cellular or a guest network) and that Local Network access is on. Pull down to refresh. If your router separates devices, tap **+** on the home screen and add a speaker by its IP address (you can find it in the Sonos app's system settings, or your router's device list). Once added by IP, a speaker works normally; in testing, a Play:5 on an older S1 system didn't appear on its own but played fine after being added this way."),
        ]),

        HelpSection(title: "Sources", systemImage: "square.grid.2x2", items: [
            HelpItem(question: "What is a source?",
                     answer: "A tile on a room's screen that starts something playing: the **TV**, a playlist, album or song, a radio station, or **None** to stop the room. Tap **Add Source** to add more."),
            HelpItem(question: "Which links can I paste?",
                     answer: "• **Spotify** playlists, albums and songs\n• **Apple Music** playlists, albums, songs and stations (including your personal station)\n• **Pandora** stations (US only)\n• **SiriusXM** live channels (with a SiriusXM subscription added in the Sonos app)\n• **TIDAL** and **Deezer** playlists, albums and tracks\n• **Internet radio** stream links (for example …/stream.mp3), .pls and .m3u station files, and direct audio files such as podcast episodes\n\nAdd Source ▸ Example Links shows what each kind looks like. Tap a real example to try it."),
            HelpItem(question: "How do I copy a link from Spotify or Apple Music?",
                     answer: "In the Spotify, Apple Music, TIDAL or Deezer app, open the playlist, album or song, tap **Share ▸ Copy Link**. Then in AudioVue tap **Add Source ▸ Paste ▸ Add**."),
            HelpItem(question: "Do I have to sign in to Spotify or Apple Music in AudioVue?",
                     answer: "No. The music service just needs to be added in the **Sonos app** (Settings ▸ Services & Voice). AudioVue asks your speakers to play the link, and they use the account you linked in the Sonos app."),
            HelpItem(question: "Why do radio links need no account?",
                     answer: "A radio stream link points straight at the audio, so your speakers can play it directly. If a station has a \"Listen\" page, look for a link ending in .mp3, .aac, .pls or .m3u."),
            HelpItem(question: "Why won't a YouTube link work?",
                     answer: "Sonos can't play YouTube videos, and YouTube Music has no link that Sonos accepts. For YouTube Music, add the playlist to **Sonos Favorites** in the Sonos app, then add it in AudioVue from the Sonos Favorites list."),
            HelpItem(question: "Which services only work through Sonos Favorites?",
                     answer: "Amazon Music, YouTube Music, SoundCloud, Qobuz, and most others (Pandora stations can also be pasted as links). Save the station, playlist or album as a Sonos Favorite in the Sonos app, then add it in AudioVue."),
            HelpItem(question: "Can I send my sources to someone else?",
                     answer: "Yes, with **AudioVue Pro** (on both phones). Go to **About ▸ Share Sources ▸ Export Sources** and send the file by AirDrop, Messages or Mail. When the other person opens it on their iPhone or iPad, AudioVue asks whether to add the sources. They can also save it to Files and use **Import Sources**.\n\nPasted links and radio streams are included. **Sonos Favorites aren't**, because they belong to your Sonos system and your music accounts, so the other person adds those in their own Sonos app. Each music service also needs to be added in their Sonos app to play."),
            HelpItem(question: "Can I see my sources as a list?",
                     answer: "Yes. Use the switch next to **Sources** on a room's screen: the grid icon shows tiles, the list icon shows a compact list with small artwork. Everything works the same either way, including press and hold for Info, Shuffle and Delete Source. AudioVue remembers your choice. Tap **My Sources** to fold your saved sources away (the one playing stays visible), and tap it again to show them. The sort button next to it orders them by date added, most recent, name or service."),
            HelpItem(question: "How do I see details about a tile?",
                     answer: "Press and hold the tile and tap **Info**. You'll see its full name, what kind of source it is, which service plays it, where it's saved, what it needs to play, and its link, which you can open or copy. **Technical Details** shows the exact address AudioVue sends to your speakers, which helps when something won't play."),
            HelpItem(question: "What do the small icons on the tiles mean?",
                     answer: "A **star** means the tile is one of your **Sonos Favorites**, saved in the Sonos app and shared by everyone in your home. A blue **URL** badge means it was added from a pasted link, such as a Spotify or Apple Music playlist or a radio stream, and is saved only in AudioVue."),
            HelpItem(question: "How do I delete a source tile?",
                     answer: "1. Open any room and scroll to **Sources**.\n2. Press and hold the tile you want to delete.\n3. Tap **Delete Source** (in red) at the bottom of the menu.\n\nThe tile is removed from every room, and from your other devices if iCloud sync is on. For a Sonos Favorite tile, you can also open **Add Source** and tap its green check to remove it. Removing a tile doesn't delete the playlist or the Sonos Favorite itself. The **TV** and **None** tiles can't be removed."),
            HelpItem(question: "What else can I do with a tile?",
                     answer: "Press and hold a tile. You'll see **Play Now**, **Shuffle Play**, **Add to Queue** (playlists and albums), **Open in** the service, and **Delete Source**."),
            HelpItem(question: "What does the green check on a tile mean?",
                     answer: "That's what the room is playing now. Radio stations and Sonos Favorite stations light up even if you started them in the Sonos app. Playlists and albums light up when AudioVue started them and the room is still playing them."),
            HelpItem(question: "What does the None tile do?",
                     answer: "It stops the room, including the TV, just like Stop All Rooms but for one room. It shows the green check while the room is stopped."),
        ]),

        HelpSection(title: "Sonos Favorites", systemImage: "star", items: [
            HelpItem(question: "What are Sonos Favorites?",
                     answer: "A list you build in the **Sonos app** by tapping ••• ▸ **Add to Sonos Favorites** on a station, playlist or album. It's stored on your Sonos speakers, so every Sonos app in your home sees the same list."),
            HelpItem(question: "Do Sonos Favorites have a web link I can share?",
                     answer: "No. Each favorite is a Sonos-only address (like x-sonosapi-radio:… for a Pandora station) plus a note saying which of your linked accounts to use. It can't be opened in a browser or shared, and it only plays on your own Sonos system."),
            HelpItem(question: "How does AudioVue use them?",
                     answer: "Add Source reads your Sonos Favorites straight from your speakers. Tap one to make it a tile. When you tap the tile, AudioVue hands the favorite back to the speaker, which plays it with your linked account."),
            HelpItem(question: "Why is my Sonos Favorites list empty?",
                     answer: "You haven't added any in the Sonos app yet. Open a station, playlist or album there, tap ••• ▸ **Add to Sonos Favorites**, then reopen Add Source in AudioVue (or tap the reload button)."),
            HelpItem(question: "A favorite tile stopped working. Why?",
                     answer: "Usually the music service was signed out or removed in the Sonos app. Add it back under Settings ▸ Services & Voice. Deleting a favorite in the Sonos app doesn't remove its AudioVue tile, and the tile keeps working while the account stays linked."),
            HelpItem(question: "Can a friend use my Sonos Favorites?",
                     answer: "No. Favorites belong to your home's Sonos system. Someone else using AudioVue sees their own favorites."),
        ]),

        HelpSection(title: "Playing Music", systemImage: "music.note", items: [
            HelpItem(question: "How do I turn on Night Sound or Speech Enhancement?",
                     answer: "Open a room and tap the **sliders** button at the top. **Sound Settings** has **Night Sound** (quieter loud moments, for watching late) and **Speech Enhancement** (clearer dialogue) for soundbars, plus **bass**, **treble** and **loudness** for each speaker. Changes take effect right away. Sound settings are part of **AudioVue Pro**."),
            HelpItem(question: "What is the card on my Lock Screen?",
                     answer: "With **AudioVue Pro**, the room you're using shows a card on the Lock Screen and in the Dynamic Island while it plays, with mute, volume, play/pause and **stop** buttons, plus one-tap buttons for up to three of the room's **volume presets** and a **TV** button for soundbars. It appears when you open a playing room in AudioVue and goes away when you tap **None** or **Stop All Rooms** (iOS also removes it after 8 hours).\n\nThe buttons work straight away. The song name updates when you tap a button or open AudioVue, so it can be a song behind if the music moves on by itself. To turn the card off, go to **Settings ▸ AudioVue ▸ Live Activities**."),
            HelpItem(question: "How do I add the AudioVue widget?",
                     answer: "Widgets are part of **AudioVue Pro**.\n\n1. Press and hold an empty spot on your Home Screen and tap **Edit ▸ Add Widget**.\n2. Search for **AudioVue** and choose the small or medium size, then tap **Add Widget**.\n3. Press and hold the widget, tap **Edit Widget** and choose the room.\n\nThe widget shows what's playing, with play/pause, next and volume buttons. For the Lock Screen, press and hold the Lock Screen, tap **Customize ▸ Lock Screen** and add AudioVue under the clock.\n\nThe widget updates as soon as you tap one of its buttons, and when you leave the app. Otherwise iOS decides when to refresh it, so it can be a song behind. Open AudioVue once so the widget can find your rooms, and stay on your home Wi‑Fi."),
            HelpItem(question: "Why won't my Spotify playlist play?",
                     answer: "Sonos plays Spotify, Apple Music, TIDAL and Deezer links through your own account, so the service has to be added in the Sonos app first: open the Sonos app, go to **Settings ▸ Services & Voice**, and add the service. Also check that the playlist is public. Once the service is added, the same tile will play. AudioVue can't add services for you or see which ones you've added."),
            HelpItem(question: "Why can't I shuffle or repeat a radio station?",
                     answer: "Shuffle and Repeat work on playlists and albums (the room's queue). Radio, stations and the TV play live, so Sonos doesn't allow it."),
            HelpItem(question: "Why can't I pause the TV?",
                     answer: "Sonos plays the TV's sound live and doesn't allow pausing it. Pause on the TV, or tap **None** to stop the soundbar."),
            HelpItem(question: "Stop All Rooms stopped the TV, but it came back.",
                     answer: "If **TV Autoplay** is on in the Sonos app, the soundbar switches back to TV automatically the next time the TV sends audio. That's a Sonos setting, not AudioVue."),
            HelpItem(question: "What are volume presets?",
                     answer: "The buttons under a room's volume slider. Tap one to jump to that level, tap **Save** to store the current level, and press and hold a preset to change or delete it. **Mute** mutes the whole room."),
            HelpItem(question: "How do I group rooms?",
                     answer: "Open a room and tap the stack button at the top right, then choose which rooms play together."),
            HelpItem(question: "Where do I find a speaker's model or serial number?",
                     answer: "Open a room and tap **ⓘ**. You'll see each speaker's model, serial number, software version, IP and MAC address, with a Copy button. The home screen also lists model and serial under each room."),
        ]),

        HelpSection(title: "AudioVue Pro", systemImage: "star.circle", items: [
            HelpItem(question: "What's free and what's Pro?",
                     answer: "**Free:** **1 room**, playback, volume, TV, None, Stop All Rooms, shuffle and repeat, speaker info, the TV tile plus **1 source tile** (Spotify, Apple Music or a Sonos Favorite), and **1 volume preset** per room.\n\n**Pro:** every room and grouping, unlimited source tiles, internet radio and audio links, TIDAL and Deezer links, unlimited volume presets, Home Screen and Lock Screen widgets, sound settings, exporting and importing sources, and iCloud sync."),
            HelpItem(question: "Which room is my free room? Can I change it?",
                     answer: "The first room you open becomes your free room. Other rooms show a lock. To switch, press and hold a locked room on the home screen and tap **Make This My Free Room**."),
            HelpItem(question: "Why are some of my tiles gray with a lock?",
                     answer: "Free plays the TV tile plus **1 source tile**. Any other tiles stay on screen, grayed out with a lock, and play again as soon as you unlock Pro. Radio, audio, TIDAL and Deezer tiles always need Pro.\n\nTo choose which tile is free, press and hold a locked Spotify, Apple Music or Sonos Favorite tile and tap **Make This My Free Tile**. You can still remove any tile from the same menu."),
            HelpItem(question: "How much is Pro, and is it a subscription?",
                     answer: "It's a **one-time purchase**, not a subscription. You pay once and keep it. The price is shown on the upgrade screen (**About ▸ Unlock AudioVue Pro**)."),
            HelpItem(question: "I bought Pro on another device. How do I get it here?",
                     answer: "Sign in with the same Apple Account, then tap **About ▸ Restore Purchases**. If Family Sharing is on, family members can use it too."),
            HelpItem(question: "What happens to things I set up before Pro?",
                     answer: "Saved presets and iCloud sync you already had keep working. Extra source tiles stay on screen but are locked until you unlock Pro; your free tile keeps playing."),
        ]),

        HelpSection(title: "Sync and Privacy", systemImage: "lock.shield", items: [
            HelpItem(question: "Do my tiles sync to my other devices?",
                     answer: "Yes, through iCloud when **About ▸ Sync Sources with iCloud** is on and you're signed in to iCloud. Your tiles also come back after reinstalling."),
            HelpItem(question: "Does AudioVue collect any data?",
                     answer: "No. AudioVue talks only to your Sonos speakers on your Wi‑Fi, plus public lookups for album art and titles. It has no accounts, ads or tracking. See **About ▸ Privacy Statement** for details."),
        ]),
    ]
}
