import Foundation

// Individual source pages checked 2026-10-30; audio hashes verified before cataloguing.
enum StudioMusicCatalog {
    static let tracks: [StudioMusicTrack] = [
        StudioMusicTrack(id: "piano", title: "Emotional Piano", author: "triangelx", category: "Piano", source: URL(string: "https://commons.wikimedia.org/wiki/File:Emotional_piano.wav")!, download: URL(string: "https://upload.wikimedia.org/wikipedia/commons/7/70/Emotional_piano.wav")!, sha256: "9661f81d37c59f230b324b830ab68c0482336af3ec117c92e73108ffb4095f15", bytes: 2822444, duration: 16.0),
        StudioMusicTrack(id: "ambient", title: "Ambiant Wait", author: "Komiku", category: "Thư giãn", source: URL(string: "https://commons.wikimedia.org/wiki/File:Komiku_-_16_-_Ambiant_Wait.ogg")!, download: URL(string: "https://upload.wikimedia.org/wikipedia/commons/transcoded/2/2d/Komiku_-_16_-_Ambiant_Wait.ogg/Komiku_-_16_-_Ambiant_Wait.ogg.mp3")!, sha256: "62ea54ec8253c409a17f2520ad27f080c1daae91b2b1833245d784e45f86bcc8", bytes: 1654346, duration: 105.022404),
        StudioMusicTrack(id: "upbeat", title: "Upbeat Song", author: "Ruhinre", category: "Sôi động", source: URL(string: "https://opengameart.org/content/upbeat-song")!, download: URL(string: "https://opengameart.org/sites/default/files/happy.wav")!, sha256: "111bdb4b78d625dc8cca25f9d9301dc710530d1691c8dd2c5743ef9642eb063e", bytes: 5357612, duration: 30.371701),
    ]
}
