import Foundation

/// Resolve older/template look names to real renderer presets. Unknown names never silently become a random filter.
enum ReelColorLook {
    static func canonical(_ key: String?) -> String? {
        guard let key else { return nil }
        if key == "natural" { return nil }
        let aliases = ["warm":"warmFilm", "filmWarm":"warmFilm", "vividPop":"vivid", "clean":"bright", "cleanAir":"bright", "cinema":"cinematic", "cinemaTeal":"cinematic"]
        let resolved = aliases[key] ?? key
        return PhotoPreset.preset(resolved) == nil ? nil : resolved
    }
}
