import AppKit
import simd

/// What the sky is counting down to, spelled out in stars.
struct Countdown: Equatable {
    /// Digits to draw as a constellation. Empty on the day itself, when a tree is drawn instead.
    var digits: String
    var caption: String
    /// One line for the menu.
    var sentence: String

    static func on(_ date: Date, calendar: Calendar = .current) -> Countdown {
        let today = calendar.startOfDay(for: date)
        let parts = calendar.dateComponents([.year, .month, .day], from: today)
        let year = parts.year ?? 2026
        if parts.month == 12, parts.day == 25 {
            return Countdown(digits: "", caption: "Merry Christmas", sentence: "Merry Christmas!")
        }
        if parts.month == 1, parts.day == 1 {
            return Countdown(digits: "", caption: "Happy New Year", sentence: "Happy New Year!")
        }
        let afterChristmas = parts.month == 12 && (parts.day ?? 0) > 25
        let target = afterChristmas ? DateComponents(year: year + 1, month: 1, day: 1)
                                    : DateComponents(year: year, month: 12, day: 25)
        let name = afterChristmas ? "New Year" : "Christmas"
        let end = calendar.date(from: target) ?? today
        let days = max(1, calendar.dateComponents([.day], from: today, to: end).day ?? 1)
        let unit = days == 1 ? "day" : "days"
        return Countdown(digits: String(days), caption: "\(unit) to \(name)", sentence: "\(days) \(unit) to \(name)")
    }

    static func isChristmasEve(_ date: Date, calendar: Calendar = .current) -> Bool {
        let parts = calendar.dateComponents([.month, .day], from: date)
        return parts.month == 12 && parts.day == 24
    }
}

typealias RGB = SIMD3<Float>

func hex(_ value: UInt32) -> RGB {
    RGB(Float((value >> 16) & 255), Float((value >> 8) & 255), Float(value & 255)) / 255
}

extension RGB {
    func cg(_ alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat(x), green: CGFloat(y), blue: CGFloat(z), alpha: alpha)
    }
    func mixed(_ other: RGB, _ amount: Float) -> RGB { self + (other - self) * amount }
}

/// The colors of the whole scene at one moment of the day.
struct Palette: Equatable {
    var top, mid, low, glow: RGB
    var mountainFar, mountainNear: RGB
    var snowLit, snowShade: RGB
    var treeFar, treeNear: RGB
    var orb: RGB
    var stars, aurora, lamps: Float

    static let night = Palette(top: hex(0x040919), mid: hex(0x0B1F42), low: hex(0x23477A), glow: hex(0x3F7FA0),
                               mountainFar: hex(0x2A4873), mountainNear: hex(0x1A3056),
                               snowLit: hex(0xB4CBEC), snowShade: hex(0x3C588C),
                               treeFar: hex(0x182C4C), treeNear: hex(0x081224),
                               orb: hex(0xF6F2E2), stars: 1, aurora: 1, lamps: 1)
    static let dawn = Palette(top: hex(0x2A2F66), mid: hex(0x85609A), low: hex(0xF0A492), glow: hex(0xFFD3A6),
                              mountainFar: hex(0x9079A8), mountainNear: hex(0x61588C),
                              snowLit: hex(0xFFE6DF), snowShade: hex(0x9E93C6),
                              treeFar: hex(0x564F80), treeNear: hex(0x1F2044),
                              orb: hex(0xFFF0D8), stars: 0.4, aurora: 0, lamps: 0.8)
    static let day = Palette(top: hex(0x3A72B4), mid: hex(0x7FB0DB), low: hex(0xD3E6F2), glow: hex(0xFFF4E0),
                             mountainFar: hex(0xA6C1DD), mountainNear: hex(0x7A9CC4),
                             snowLit: hex(0xFFFFFF), snowShade: hex(0xAFC8E6),
                             treeFar: hex(0x6688A8), treeNear: hex(0x1B3A4C),
                             orb: hex(0xFFFBEA), stars: 0, aurora: 0, lamps: 0.45)
    static let dusk = Palette(top: hex(0x16184A), mid: hex(0x643B80), low: hex(0xEC765E), glow: hex(0xFFB46A),
                              mountainFar: hex(0x6B4B84), mountainNear: hex(0x43336C),
                              snowLit: hex(0xF3C8C8), snowShade: hex(0x7364A4),
                              treeFar: hex(0x3B2D5C), treeNear: hex(0x14122C),
                              orb: hex(0xFFE2C0), stars: 0.6, aurora: 0.15, lamps: 1)

    func mixed(_ b: Palette, _ t: Float) -> Palette {
        Palette(top: top.mixed(b.top, t), mid: mid.mixed(b.mid, t), low: low.mixed(b.low, t), glow: glow.mixed(b.glow, t),
                mountainFar: mountainFar.mixed(b.mountainFar, t), mountainNear: mountainNear.mixed(b.mountainNear, t),
                snowLit: snowLit.mixed(b.snowLit, t), snowShade: snowShade.mixed(b.snowShade, t),
                treeFar: treeFar.mixed(b.treeFar, t), treeNear: treeNear.mixed(b.treeNear, t), orb: orb.mixed(b.orb, t),
                stars: stars + (b.stars - stars) * t, aurora: aurora + (b.aurora - aurora) * t, lamps: lamps + (b.lamps - lamps) * t)
    }

    /// The colors for an hour of the day (0 to 24), blending from one part of the day to the next.
    static func at(hour: Double) -> Palette {
        let keys: [(Double, Palette)] = [(0, .night), (5, .night), (6.5, .dawn), (8.5, .day), (15.5, .day),
                                         (17.5, .dusk), (19, .night), (24, .night)]
        for i in 1..<keys.count where hour <= keys[i].0 {
            let (start, a) = keys[i - 1], (end, b) = keys[i]
            return a.mixed(b, Float((hour - start) / (end - start)))
        }
        return .night
    }
}

/// The same "random" numbers every time, so the hills and trees stay where they are.
struct Seeded: RandomNumberGenerator {
    var state: UInt64
    init(_ seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 | 1 }
    mutating func next() -> UInt64 {
        state ^= state << 13; state ^= state >> 7; state ^= state << 17
        return state
    }
    mutating func value(_ range: ClosedRange<CGFloat>) -> CGFloat { CGFloat.random(in: range, using: &self) }
}
