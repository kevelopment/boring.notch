//
//  PetSprites.swift
//  boringNotch
//
//  Pure Swift port of the 24x24 pixel-art pet sprite engine (based on herdr-pets, MIT License).
//

import Foundation
import SwiftUI

// MARK: - Color Helpers

struct PixelColor: Equatable, Hashable, Sendable {
    let r: UInt8
    let g: UInt8
    let b: UInt8
    let a: UInt8

    init(r: UInt8, g: UInt8, b: UInt8, a: UInt8 = 255) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    init(hex: String) {
        let cleaned = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        let value = UInt64(cleaned, radix: 16) ?? 0
        if cleaned.count == 8 {
            self.r = UInt8((value >> 24) & 0xFF)
            self.g = UInt8((value >> 16) & 0xFF)
            self.b = UInt8((value >> 8) & 0xFF)
            self.a = UInt8(value & 0xFF)
        } else {
            self.r = UInt8((value >> 16) & 0xFF)
            self.g = UInt8((value >> 8) & 0xFF)
            self.b = UInt8(value & 0xFF)
            self.a = 255
        }
    }

    var swiftUIColor: Color {
        Color(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: Double(a) / 255.0
        )
    }

    func mixed(toward target: PixelColor, amount t: Double) -> PixelColor {
        func lerp(_ c0: UInt8, _ c1: UInt8) -> UInt8 {
            let v = Double(c0) + (Double(c1) - Double(c0)) * t
            return UInt8(max(0, min(255, v.rounded())))
        }
        return PixelColor(r: lerp(r, target.r), g: lerp(g, target.g), b: lerp(b, target.b), a: a)
    }

    func hueShifted(degrees deg: Double) -> PixelColor {
        let rf = Double(r) / 255.0
        let gf = Double(g) / 255.0
        let bf = Double(b) / 255.0
        let mx = max(rf, gf, bf)
        let mn = min(rf, gf, bf)
        let l = (mx + mn) / 2.0
        var h = 0.0
        var s = 0.0

        if mx != mn {
            let d = mx - mn
            s = l > 0.5 ? d / (2.0 - mx - mn) : d / (mx + mn)
            if mx == rf {
                h = (gf - bf) / d + (gf < bf ? 6.0 : 0.0)
            } else if mx == gf {
                h = (bf - rf) / d + 2.0
            } else {
                h = (rf - gf) / d + 4.0
            }
            h *= 60.0
        }

        if s < 0.12 { return self }

        h = (h + deg).truncatingRemainder(dividingBy: 360.0)
        if h < 0 { h += 360.0 }

        let c = (1.0 - abs(2.0 * l - 1.0)) * s
        let x = c * (1.0 - abs((h / 60.0).truncatingRemainder(dividingBy: 2.0) - 1.0))
        let m = l - c / 2.0

        let (r1, g1, b1): (Double, Double, Double)
        switch h {
        case 0..<60: (r1, g1, b1) = (c, x, 0)
        case 60..<120: (r1, g1, b1) = (x, c, 0)
        case 120..<180: (r1, g1, b1) = (0, c, x)
        case 180..<240: (r1, g1, b1) = (0, x, c)
        case 240..<300: (r1, g1, b1) = (x, 0, c)
        default: (r1, g1, b1) = (c, 0, x)
        }

        return PixelColor(
            r: UInt8(max(0, min(255, ((r1 + m) * 255.0).rounded()))),
            g: UInt8(max(0, min(255, ((g1 + m) * 255.0).rounded()))),
            b: UInt8(max(0, min(255, ((b1 + m) * 255.0).rounded()))),
            a: a
        )
    }

    static let white = PixelColor(r: 255, g: 255, b: 255)
    static let black = PixelColor(r: 0, g: 0, b: 0)
    static let ink = PixelColor(hex: "#1b1d2a")
}

// MARK: - Sprite Geometry & Catalog

enum PetShape: Sendable {
    case ellipse(cx: Double, cy: Double, rx: Double, ry: Double, key: String?)
    case rect(x: Int, y: Int, w: Int, h: Int, key: String?)
    case poly(points: [(Double, Double)], key: String?)
}

struct PetSpecies: Sendable {
    let id: String
    let name: String
    let hatX: Int
    let eyes: [(Int, Int)]
    let eyeColor: PixelColor?
    let palette: [String: PixelColor]
    let shapes: [PetShape]
    let quip: String
}

struct PetRarity: Sendable {
    let id: String
    let name: String
    let color: PixelColor
    let weight: Int
    let outline: PixelColor
    let aura: PixelColor?
    let sparkle: PixelColor?
}

struct PetHat: Sendable {
    let name: String
    let rows: [String]
    let bare: Bool
}

enum PetCatalog {
    static let names: [String] = [
        "Biscuit", "Pixel", "Tofu", "Mochi", "Pepper", "Nugget", "Bolt", "Comet",
        "Rusty", "Sage", "Pumpkin", "Blueberry", "Meatball", "Button", "Storm", "Noodle",
        "Pistachio", "Caramel", "Sprocket", "Sparky", "Rosemary", "Gnocchi", "Ember", "Brass"
    ]

    static let rarities: [PetRarity] = [
        PetRarity(id: "common", name: "Common", color: PixelColor(hex: "#9aa3b4"), weight: 50,
                  outline: PixelColor(hex: "#1b1d2a"), aura: nil, sparkle: nil),
        PetRarity(id: "uncommon", name: "Uncommon", color: PixelColor(hex: "#5fbf70"), weight: 27,
                  outline: PixelColor(hex: "#1b1d2a"), aura: nil, sparkle: nil),
        PetRarity(id: "rare", name: "Rare", color: PixelColor(hex: "#5f9bff"), weight: 14,
                  outline: PixelColor(hex: "#1a4aa8"), aura: nil, sparkle: nil),
        PetRarity(id: "epic", name: "Epic", color: PixelColor(hex: "#b47bf0"), weight: 6,
                  outline: PixelColor(hex: "#5a2196"), aura: PixelColor(hex: "#a05ae673"), sparkle: nil),
        PetRarity(id: "legendary", name: "Legendary", color: PixelColor(hex: "#f0b43a"), weight: 3,
                  outline: PixelColor(hex: "#7a4f00"), aura: PixelColor(hex: "#ffc4288c"), sparkle: PixelColor(hex: "#ffe27a")),
    ]

    static let rarityByID: [String: PetRarity] = Dictionary(uniqueKeysWithValues: rarities.map { ($0.id, $0) })

    static func pickRarity(using rng: inout SeededGenerator) -> PetRarity {
        var r = rng.nextUnit() * 100.0
        for rarity in rarities {
            r -= Double(rarity.weight)
            if r < 0 { return rarity }
        }
        return rarities[0]
    }

    static let hatColors: [Character: PixelColor] = [
        "y": PixelColor(hex: "#ffcf33"),
        "r": PixelColor(hex: "#e63946"),
        "k": PixelColor(hex: "#1b1d2a"),
        "b": PixelColor(hex: "#3d7be0"),
        "p": PixelColor(hex: "#8a4fd8"),
        "w": PixelColor(hex: "#ffffff"),
        "c": PixelColor(hex: "#2fb3a0"),
        "a": PixelColor(hex: "#f08a24"),
    ]

    static let hats: [String: PetHat] = [
        "crown": PetHat(name: "Crown", rows: ["y.y.y", "yyyyy", "yryry"], bare: false),
        "tophat": PetHat(name: "Top hat", rows: [".kkk.", ".kkk.", ".rrr.", "kkkkk"], bare: false),
        "propeller": PetHat(name: "Propeller", rows: ["rrkbb", "..k..", ".ccc.", "ccccc"], bare: false),
        "halo": PetHat(name: "Halo", rows: [".yyy.", "y...y", ".yyy.", "....."], bare: true),
        "wizard": PetHat(name: "Wizard", rows: ["..p..", ".ppp.", ".pyp.", "ppppp"], bare: false),
        "beanie": PetHat(name: "Beanie", rows: ["..w..", ".rrr.", "rrrrr", "wwwww"], bare: false),
        "tinyduck": PetHat(name: "Tiny duck", rows: ["..yy.", "..yka", "yyyy.", ".yyy."], bare: false),
    ]

    static let hatIDs: [String] = ["crown", "tophat", "propeller", "halo", "wizard", "beanie", "tinyduck"]

    static let eyes: [String: [String]] = [
        "dot": ["...", ".k.", "..."],
        "star": [".y.", "ywy", ".y."],
        "cross": ["k.k", ".k.", "k.k"],
        "ring": ["kkk", "kwk", "kkk"],
        "swirl": [".kk", "kwk", "kk."],
        "round": ["...", ".wk", ".kk"],
    ]

    static let eyeIDs: [String] = ["dot", "star", "cross", "ring", "swirl", "round"]

    private static func pal(_ dict: [String: String]) -> [String: PixelColor] {
        dict.mapValues { PixelColor(hex: $0) }
    }

    static let species: [PetSpecies] = [
        PetSpecies(
            id: "duck", name: "Duck", hatX: 14, eyes: [(15, 9)], eyeColor: nil,
            palette: pal(["b": "#f6cf45", "l": "#fbe58c", "a": "#f08a24", "d": "#d9a514"]),
            shapes: [
                .ellipse(cx: 10, cy: 17, rx: 7, ry: 5, key: "b"),
                .ellipse(cx: 14.5, cy: 10, rx: 4.5, ry: 4.5, key: "b"),
                .rect(x: 18, y: 10, w: 3, h: 2, key: "a"),
                .ellipse(cx: 9, cy: 17, rx: 3.5, ry: 2.5, key: "d"),
                .rect(x: 8, y: 22, w: 3, h: 1, key: "a"),
                .rect(x: 13, y: 22, w: 3, h: 1, key: "a"),
            ],
            quip: "Quack. Have you tried explaining it to me?"
        ),
        PetSpecies(
            id: "goose", name: "Goose", hatX: 16, eyes: [(17, 7)], eyeColor: nil,
            palette: pal(["b": "#f4f1ea", "l": "#d9d3c4", "a": "#f08a24"]),
            shapes: [
                .ellipse(cx: 10, cy: 18, rx: 7, ry: 4.5, key: "b"),
                .ellipse(cx: 8, cy: 17.5, rx: 4, ry: 2.5, key: "l"),
                .rect(x: 14, y: 8, w: 3, h: 9, key: "b"),
                .ellipse(cx: 16, cy: 8, rx: 3.5, ry: 3, key: "b"),
                .rect(x: 19, y: 8, w: 3, h: 2, key: "a"),
            ],
            quip: "Honk! Who touched my branch?"
        ),
        PetSpecies(
            id: "blob", name: "Blob", hatX: 12, eyes: [(9, 14), (14, 14)], eyeColor: nil,
            palette: pal(["b": "#7bd389", "l": "#c4f3cb"]),
            shapes: [
                .ellipse(cx: 12, cy: 15, rx: 8.5, ry: 7, key: "b"),
                .ellipse(cx: 12, cy: 21, rx: 9.5, ry: 1.5, key: "b"),
                .ellipse(cx: 8, cy: 11, rx: 2, ry: 1.2, key: "l"),
                .rect(x: 11, y: 17, w: 2, h: 1, key: "k"),
            ],
            quip: "I'm 90% coffee and stack traces."
        ),
        PetSpecies(
            id: "cat", name: "Cat", hatX: 12, eyes: [(9, 12), (14, 12)], eyeColor: nil,
            palette: pal(["b": "#f0a35a", "l": "#fbd3a3", "d": "#c9762f", "p": "#f08a9a"]),
            shapes: [
                .ellipse(cx: 19.5, cy: 17, rx: 1.5, ry: 4, key: "b"),
                .ellipse(cx: 12, cy: 18, rx: 6.5, ry: 4.5, key: "b"),
                .ellipse(cx: 12, cy: 19, rx: 3, ry: 2.5, key: "l"),
                .ellipse(cx: 12, cy: 12, rx: 6.5, ry: 5, key: "b"),
                .poly(points: [(6, 10), (6.5, 4), (10.5, 8)], key: "b"),
                .poly(points: [(18, 10), (17.5, 4), (13.5, 8)], key: "b"),
                .rect(x: 11, y: 7, w: 2, h: 2, key: "d"),
                .rect(x: 11, y: 14, w: 2, h: 1, key: "p"),
            ],
            quip: "I knocked your commit off the table. On purpose."
        ),
        PetSpecies(
            id: "dragon", name: "Dragon", hatX: 15, eyes: [(14, 10), (17, 10)], eyeColor: nil,
            palette: pal(["b": "#5bbf6a", "l": "#f1e3a8", "a": "#f3e6c4", "d": "#3c8d4a"]),
            shapes: [
                .poly(points: [(5, 20), (1, 15), (3, 14), (8, 18)], key: "b"),
                .poly(points: [(8, 14), (4, 7), (7, 8), (10, 6), (11, 13)], key: "d"),
                .ellipse(cx: 12, cy: 17, rx: 6, ry: 5, key: "b"),
                .ellipse(cx: 13, cy: 18, rx: 3, ry: 3, key: "l"),
                .ellipse(cx: 15, cy: 11, rx: 5, ry: 4, key: "b"),
                .ellipse(cx: 19, cy: 12, rx: 2.5, ry: 2, key: "b"),
                .poly(points: [(12, 8), (11, 4), (14, 7)], key: "a"),
                .poly(points: [(17, 8), (18, 4), (19.5, 8)], key: "a"),
                .rect(x: 20, y: 11, w: 1, h: 1, key: "k"),
                .rect(x: 9, y: 21, w: 2, h: 2, key: "d"),
                .rect(x: 14, y: 21, w: 2, h: 2, key: "d"),
            ],
            quip: "I only breathe fire on flaky tests."
        ),
        PetSpecies(
            id: "octopus", name: "Octopus", hatX: 12, eyes: [(9, 12), (14, 12)], eyeColor: nil,
            palette: pal(["b": "#e57bb0", "l": "#f7b9d7", "d": "#b84d86"]),
            shapes: [
                .ellipse(cx: 12, cy: 12, rx: 7, ry: 6.5, key: "b"),
                .rect(x: 5, y: 15, w: 2, h: 6, key: "b"),
                .rect(x: 8, y: 16, w: 2, h: 6, key: "b"),
                .rect(x: 11, y: 16, w: 2, h: 6, key: "b"),
                .rect(x: 14, y: 16, w: 2, h: 6, key: "b"),
                .rect(x: 17, y: 15, w: 2, h: 6, key: "b"),
                .rect(x: 4, y: 20, w: 1, h: 1, key: "b"),
                .rect(x: 19, y: 20, w: 1, h: 1, key: "b"),
                .ellipse(cx: 8, cy: 8, rx: 1.2, ry: 1.2, key: "l"),
                .ellipse(cx: 15, cy: 7.5, rx: 1, ry: 1, key: "l"),
                .rect(x: 11, y: 15, w: 2, h: 1, key: "d"),
            ],
            quip: "Eight arms, zero merge conflicts."
        ),
        PetSpecies(
            id: "owl", name: "Owl", hatX: 12, eyes: [(9, 12), (14, 12)], eyeColor: nil,
            palette: pal(["b": "#a0724a", "l": "#e9d6b4", "a": "#f0a830", "d": "#6f4b2e"]),
            shapes: [
                .ellipse(cx: 5.5, cy: 16, rx: 1.5, ry: 4, key: "d"),
                .ellipse(cx: 18.5, cy: 16, rx: 1.5, ry: 4, key: "d"),
                .ellipse(cx: 12, cy: 15, rx: 7, ry: 7.5, key: "b"),
                .poly(points: [(6, 10), (5, 5), (9, 8)], key: "b"),
                .poly(points: [(18, 10), (19, 5), (15, 8)], key: "b"),
                .ellipse(cx: 12, cy: 18, rx: 4, ry: 4, key: "l"),
                .rect(x: 11, y: 17, w: 1, h: 1, key: "d"),
                .rect(x: 13, y: 19, w: 1, h: 1, key: "d"),
                .ellipse(cx: 9.5, cy: 12.5, rx: 2.5, ry: 2.5, key: "w"),
                .ellipse(cx: 14.5, cy: 12.5, rx: 2.5, ry: 2.5, key: "w"),
                .poly(points: [(11, 14), (13, 14), (12, 16)], key: "a"),
                .rect(x: 9, y: 22, w: 2, h: 1, key: "a"),
                .rect(x: 13, y: 22, w: 2, h: 1, key: "a"),
            ],
            quip: "Hoo… did you read the docs? No? Hoo."
        ),
        PetSpecies(
            id: "penguin", name: "Penguin", hatX: 12, eyes: [(10, 11), (13, 11)], eyeColor: nil,
            palette: pal(["b": "#2c3550", "l": "#ffffff", "a": "#f5a623", "d": "#1d2438"]),
            shapes: [
                .ellipse(cx: 5.5, cy: 16, rx: 1.5, ry: 4, key: "d"),
                .ellipse(cx: 18.5, cy: 16, rx: 1.5, ry: 4, key: "d"),
                .ellipse(cx: 12, cy: 15, rx: 6.5, ry: 7.5, key: "b"),
                .ellipse(cx: 12, cy: 17, rx: 4.5, ry: 5, key: "l"),
                .ellipse(cx: 12, cy: 11, rx: 4, ry: 2.5, key: "l"),
                .rect(x: 11, y: 13, w: 2, h: 1, key: "a"),
                .rect(x: 8, y: 22, w: 3, h: 1, key: "a"),
                .rect(x: 13, y: 22, w: 3, h: 1, key: "a"),
            ],
            quip: "All under control. Prod is just a bit chilly."
        ),
        PetSpecies(
            id: "turtle", name: "Turtle", hatX: 11, eyes: [(20, 14)], eyeColor: nil,
            palette: pal(["b": "#9ccf6a", "d": "#4f8a3c", "a": "#d8c27a", "s": "#6fae55"]),
            shapes: [
                .rect(x: 5, y: 19, w: 3, h: 3, key: "b"),
                .rect(x: 14, y: 19, w: 3, h: 3, key: "b"),
                .rect(x: 2, y: 18, w: 2, h: 1, key: "b"),
                .ellipse(cx: 19.5, cy: 15, rx: 3, ry: 2.5, key: "b"),
                .ellipse(cx: 11, cy: 15, rx: 7.5, ry: 6, key: "d"),
                .rect(x: 3, y: 18, w: 16, h: 2, key: "a"),
                .ellipse(cx: 11, cy: 13, rx: 2.5, ry: 2, key: "s"),
                .ellipse(cx: 6.5, cy: 15.5, rx: 1.5, ry: 1.5, key: "s"),
                .ellipse(cx: 15.5, cy: 15.5, rx: 1.5, ry: 1.5, key: "s"),
            ],
            quip: "Slow and steady. CI is slow anyway."
        ),
        PetSpecies(
            id: "snail", name: "Snail", hatX: 10, eyes: [(16, 8), (19, 8)], eyeColor: nil,
            palette: pal(["b": "#c7d48f", "a": "#d98b4a", "d": "#9c5a28"]),
            shapes: [
                .ellipse(cx: 12, cy: 20, rx: 9, ry: 2, key: "b"),
                .ellipse(cx: 18, cy: 16, rx: 2.5, ry: 4, key: "b"),
                .rect(x: 16, y: 8, w: 1, h: 5, key: "b"),
                .rect(x: 19, y: 8, w: 1, h: 5, key: "b"),
                .ellipse(cx: 10, cy: 14, rx: 6, ry: 6, key: "a"),
                .rect(x: 8, y: 11, w: 5, h: 1, key: "d"),
                .rect(x: 12, y: 11, w: 1, h: 5, key: "d"),
                .rect(x: 8, y: 15, w: 5, h: 1, key: "d"),
                .rect(x: 8, y: 12, w: 1, h: 3, key: "d"),
                .rect(x: 10, y: 13, w: 1, h: 1, key: "d"),
            ],
            quip: "Coming, coming. Still checking out."
        ),
        PetSpecies(
            id: "ghost", name: "Ghost", hatX: 12, eyes: [(9, 12), (14, 12)], eyeColor: nil,
            palette: pal(["b": "#ecebf7", "p": "#f5b0c8"]),
            shapes: [
                .ellipse(cx: 12, cy: 12, rx: 7, ry: 6.5, key: "b"),
                .rect(x: 5, y: 12, w: 14, h: 9, key: "b"),
                .ellipse(cx: 8, cy: 20.8, rx: 1.2, ry: 1.3, key: nil),
                .ellipse(cx: 12, cy: 20.8, rx: 1.2, ry: 1.3, key: nil),
                .ellipse(cx: 16, cy: 20.8, rx: 1.2, ry: 1.3, key: nil),
                .rect(x: 6, y: 15, w: 2, h: 1, key: "p"),
                .rect(x: 16, y: 15, w: 2, h: 1, key: "p"),
                .ellipse(cx: 12, cy: 16, rx: 1, ry: 1.2, key: "k"),
            ],
            quip: "Boo! Oh no, just a segfault."
        ),
        PetSpecies(
            id: "axolotl", name: "Axolotl", hatX: 12, eyes: [(9, 11), (14, 11)], eyeColor: nil,
            palette: pal(["b": "#f7a9c4", "l": "#fcd5e3", "d": "#e0628f"]),
            shapes: [
                .poly(points: [(16, 19), (21, 16), (20, 21)], key: "b"),
                .ellipse(cx: 12, cy: 18, rx: 5, ry: 4, key: "b"),
                .ellipse(cx: 12, cy: 12, rx: 7, ry: 5, key: "b"),
                .rect(x: 2, y: 9, w: 4, h: 1, key: "d"),
                .rect(x: 2, y: 11, w: 4, h: 1, key: "d"),
                .rect(x: 2, y: 13, w: 4, h: 1, key: "d"),
                .rect(x: 18, y: 9, w: 4, h: 1, key: "d"),
                .rect(x: 18, y: 11, w: 4, h: 1, key: "d"),
                .rect(x: 18, y: 13, w: 4, h: 1, key: "d"),
                .rect(x: 11, y: 14, w: 2, h: 1, key: "d"),
                .ellipse(cx: 12, cy: 19, rx: 2.5, ry: 2, key: "l"),
            ],
            quip: "I regenerate lost code. Mostly."
        ),
        PetSpecies(
            id: "capybara", name: "Capybara", hatX: 12, eyes: [(9, 10), (14, 10)], eyeColor: nil,
            palette: pal(["b": "#b07a4e", "l": "#c99a6e", "d": "#7a5233"]),
            shapes: [
                .ellipse(cx: 12, cy: 18, rx: 8.5, ry: 4.5, key: "b"),
                .ellipse(cx: 6.5, cy: 7, rx: 1.5, ry: 1.5, key: "d"),
                .ellipse(cx: 17.5, cy: 7, rx: 1.5, ry: 1.5, key: "d"),
                .ellipse(cx: 12, cy: 11, rx: 6, ry: 5, key: "b"),
                .ellipse(cx: 12, cy: 14, rx: 4, ry: 2.2, key: "l"),
                .rect(x: 10, y: 13, w: 1, h: 1, key: "d"),
                .rect(x: 13, y: 13, w: 1, h: 1, key: "d"),
                .rect(x: 7, y: 22, w: 2, h: 1, key: "d"),
                .rect(x: 15, y: 22, w: 2, h: 1, key: "d"),
            ],
            quip: "Relax. Everything passes, this bug too."
        ),
        PetSpecies(
            id: "cactus", name: "Cactus", hatX: 12, eyes: [(10, 11), (13, 11)], eyeColor: nil,
            palette: pal(["b": "#57a86a", "a": "#c8693f", "t": "#a5512d", "p": "#ff7aa8", "d": "#3d7d4c"]),
            shapes: [
                .rect(x: 9, y: 8, w: 6, h: 12, key: "b"),
                .ellipse(cx: 12, cy: 8, rx: 3, ry: 2, key: "b"),
                .rect(x: 4, y: 9, w: 3, h: 5, key: "b"),
                .rect(x: 6, y: 12, w: 3, h: 2, key: "b"),
                .rect(x: 17, y: 7, w: 3, h: 5, key: "b"),
                .rect(x: 15, y: 10, w: 3, h: 2, key: "b"),
                .rect(x: 9, y: 15, w: 1, h: 4, key: "d"),
                .rect(x: 14, y: 15, w: 1, h: 4, key: "d"),
                .ellipse(cx: 12, cy: 6, rx: 1.5, ry: 1, key: "p"),
                .rect(x: 7, y: 19, w: 10, h: 4, key: "a"),
                .rect(x: 6, y: 19, w: 12, h: 1, key: "t"),
                .rect(x: 11, y: 13, w: 2, h: 1, key: "k"),
            ],
            quip: "Hug me. Actually, better not."
        ),
        PetSpecies(
            id: "robot", name: "Robot", hatX: 8, eyes: [(9, 10), (14, 10)], eyeColor: PixelColor(hex: "#59e3ff"),
            palette: pal(["b": "#a9b4c2", "d": "#6c7889", "v": "#23324a", "c": "#59e3ff", "r": "#ff5a5a"]),
            shapes: [
                .rect(x: 11, y: 3, w: 2, h: 3, key: "d"),
                .rect(x: 11, y: 2, w: 2, h: 1, key: "r"),
                .rect(x: 6, y: 6, w: 12, h: 8, key: "b"),
                .rect(x: 7, y: 8, w: 10, h: 4, key: "v"),
                .rect(x: 5, y: 8, w: 1, h: 3, key: "d"),
                .rect(x: 18, y: 8, w: 1, h: 3, key: "d"),
                .rect(x: 10, y: 14, w: 4, h: 1, key: "d"),
                .rect(x: 7, y: 15, w: 10, h: 6, key: "b"),
                .rect(x: 10, y: 16, w: 4, h: 3, key: "d"),
                .rect(x: 11, y: 17, w: 1, h: 1, key: "c"),
                .rect(x: 12, y: 17, w: 1, h: 1, key: "r"),
                .rect(x: 4, y: 15, w: 2, h: 5, key: "d"),
                .rect(x: 18, y: 15, w: 2, h: 5, key: "d"),
                .rect(x: 8, y: 21, w: 3, h: 2, key: "d"),
                .rect(x: 13, y: 21, w: 3, h: 2, key: "d"),
            ],
            quip: "BEEP. Ran the tests. There were zero. All green."
        ),
        PetSpecies(
            id: "rabbit", name: "Rabbit", hatX: 12, eyes: [(9, 12), (14, 12)], eyeColor: nil,
            palette: pal(["b": "#f2ede4", "p": "#f5a9b8", "d": "#d8d0c2"]),
            shapes: [
                .ellipse(cx: 9.5, cy: 5.5, rx: 1.8, ry: 4.5, key: "b"),
                .ellipse(cx: 14.5, cy: 5.5, rx: 1.8, ry: 4.5, key: "b"),
                .ellipse(cx: 9.5, cy: 5.5, rx: 0.7, ry: 3, key: "p"),
                .ellipse(cx: 14.5, cy: 5.5, rx: 0.7, ry: 3, key: "p"),
                .ellipse(cx: 12, cy: 19, rx: 6, ry: 3.5, key: "b"),
                .ellipse(cx: 12, cy: 13, rx: 6, ry: 5, key: "b"),
                .rect(x: 11, y: 15, w: 2, h: 1, key: "p"),
            ],
            quip: "I've already dug three tunnels through your monorepo."
        ),
        PetSpecies(
            id: "mushroom", name: "Mushroom", hatX: 12, eyes: [(10, 15), (13, 15)], eyeColor: nil,
            palette: pal(["b": "#d9473f", "l": "#ffffff", "s": "#f1e2c4", "d": "#c9b48f"]),
            shapes: [
                .ellipse(cx: 12, cy: 12, rx: 9, ry: 6.5, key: "b"),
                .rect(x: 0, y: 13, w: 24, h: 8, key: nil),
                .rect(x: 5, y: 12, w: 14, h: 1, key: "d"),
                .rect(x: 8, y: 12, w: 8, h: 9, key: "s"),
                .ellipse(cx: 12, cy: 20.5, rx: 4.5, ry: 1.5, key: "s"),
                .ellipse(cx: 8, cy: 8.5, rx: 1.5, ry: 1.2, key: "l"),
                .ellipse(cx: 15.5, cy: 7.5, rx: 1.2, ry: 1, key: "l"),
                .ellipse(cx: 17, cy: 10.5, rx: 1, ry: 0.8, key: "l"),
                .rect(x: 11, y: 17, w: 2, h: 1, key: "k"),
            ],
            quip: "I grow well in the dark, like your TODOs."
        ),
        PetSpecies(
            id: "chonk", name: "Chonk", hatX: 12, eyes: [(9, 13), (14, 13)], eyeColor: nil,
            palette: pal(["b": "#c9b39a", "l": "#efe3d2", "d": "#8f7a63", "p": "#f08a9a"]),
            shapes: [
                .ellipse(cx: 12, cy: 15.5, rx: 10, ry: 7, key: "b"),
                .poly(points: [(5, 11), (6, 6), (9.5, 9)], key: "b"),
                .poly(points: [(19, 11), (18, 6), (14.5, 9)], key: "b"),
                .ellipse(cx: 12, cy: 18.5, rx: 6, ry: 3.5, key: "l"),
                .rect(x: 11, y: 9, w: 2, h: 2, key: "d"),
                .rect(x: 11, y: 15, w: 2, h: 1, key: "p"),
                .rect(x: 7, y: 22, w: 2, h: 1, key: "d"),
                .rect(x: 15, y: 22, w: 2, h: 1, key: "d"),
            ],
            quip: "I'm not fat. I just have a lot of dependencies."
        ),
    ]

    static let speciesByID: [String: PetSpecies] = Dictionary(uniqueKeysWithValues: species.map { ($0.id, $0) })
}

// MARK: - Composer

struct ComposedSprite: Sendable {
    let grid: [[PixelColor?]]
    let dy: Int
}

enum PetSpriteComposer {
    private static let sleepEyes = ["...", "kkk", "..."]
    private static let happyEyes = [".k.", "k.k", "..."]
    private static let zBig = ["kkkk", "..k.", ".k..", "kkkk"]
    private static let zSmall = ["kkk", "..k", ".k.", "kkk"]
    private static let zColor = PixelColor(hex: "#9fb4d8")
    private static let n4 = [(0, -1), (0, 1), (-1, 0), (1, 0)]

    private struct RasterizedSpecies {
        let grid: [[String?]]
        let top: Int
    }

    private static let rasterCache: [String: RasterizedSpecies] = {
        var cache: [String: RasterizedSpecies] = [:]
        for sp in PetCatalog.species {
            cache[sp.id] = rasterize(sp)
        }
        return cache
    }()

    private static func inPoly(x: Double, y: Double, pts: [(Double, Double)]) -> Bool {
        var inside = false
        var j = pts.count - 1
        for i in 0..<pts.count {
            let (xi, yi) = pts[i]
            let (xj, yj) = pts[j]
            if (yi > y) != (yj > y), x < (xj - xi) * (y - yi) / (yj - yi) + xi {
                inside.toggle()
            }
            j = i
        }
        return inside
    }

    private static func rasterize(_ sp: PetSpecies) -> RasterizedSpecies {
        var g = Array(repeating: Array<String?>(repeating: nil, count: 24), count: 24)
        for shape in sp.shapes {
            for y in 0..<24 {
                for x in 0..<24 {
                    let px = Double(x) + 0.5
                    let py = Double(y) + 0.5
                    let hit: Bool
                    let key: String?
                    switch shape {
                    case let .ellipse(cx, cy, rx, ry, k):
                        let dx = (px - cx) / rx
                        let dy = (py - cy) / ry
                        hit = (dx * dx + dy * dy) <= 1.0
                        key = k
                    case let .rect(rx, ry, w, h, k):
                        hit = x >= rx && x < rx + w && y >= ry && y < ry + h
                        key = k
                    case let .poly(pts, k):
                        hit = inPoly(x: px, y: py, pts: pts)
                        key = k
                    }
                    if hit {
                        g[y][x] = key
                    }
                }
            }
        }

        var top = 0
        for y in 0..<24 where g[y][sp.hatX] != nil {
            top = y
            break
        }
        return RasterizedSpecies(grid: g, top: top)
    }

    static func eggGrid() -> ComposedSprite {
        let top = 3.0, bottom = 21.0, w = 7.6, taper = 0.55
        let cy = (top + bottom) / 2.0
        let ry = (bottom - top) / 2.0
        func inside(_ x: Int, _ y: Int) -> Bool {
            let t = (Double(y) + 0.5 - cy) / ry
            if t < -1 || t > 1 { return false }
            return abs(Double(x) + 0.5 - 12.0) <= w * sqrt(1.0 - t * t) * (1.0 + taper * 0.55 * t)
        }
        let spots: Set<Int> = [9 * 24 + 10, 9 * 24 + 11, 13 * 24 + 14, 13 * 24 + 15, 16 * 24 + 9, 16 * 24 + 10]
        let spotCol = PixelColor(hex: "#e0a96d")
        let shadeCol = PixelColor(hex: "#e6d6b4")
        let creamCol = PixelColor(hex: "#fbf3e2")

        var out = Array(repeating: Array<PixelColor?>(repeating: nil, count: 24), count: 24)
        for y in 0..<24 {
            for x in 0..<24 {
                if !inside(x, y) {
                    if n4.contains(where: { inside(x + $0.0, y + $0.1) }) {
                        out[y][x] = .ink
                    }
                } else if spots.contains(y * 24 + x) {
                    out[y][x] = spotCol
                } else if (x == 9 && y >= 6 && y <= 8) || (x == 10 && y == 5) {
                    out[y][x] = .white
                } else {
                    out[y][x] = (x >= 15 || y >= 20) ? shadeCol : creamCol
                }
            }
        }
        return ComposedSprite(grid: out, dy: 0)
    }

    static func compose(pet: PetDescriptor, pose: PetPose, frame: Int) -> ComposedSprite {
        let sp = PetCatalog.speciesByID[pet.species] ?? PetCatalog.species[0]
        let rar = PetCatalog.rarityByID[pet.rarity] ?? PetCatalog.rarities[0]
        let raster = rasterCache[sp.id] ?? rasterize(sp)
        let g = raster.grid
        let top = raster.top

        var pal: [String: PixelColor] = ["k": .ink, "w": .white]
        for (k, v) in sp.palette {
            pal[k] = pet.shiny ? v.hueShifted(degrees: 150) : v
        }

        var out = Array(repeating: Array<PixelColor?>(repeating: nil, count: 24), count: 24)
        var outlineMask = Array(repeating: Array(repeating: false, count: 24), count: 24)
        var decor = Set<Int>()

        func inBounds(_ x: Int, _ y: Int) -> Bool { x >= 0 && x < 24 && y >= 0 && y < 24 }
        func filled(_ x: Int, _ y: Int) -> Bool { inBounds(x, y) && g[y][x] != nil }
        func set(_ x: Int, _ y: Int, _ c: PixelColor) { if inBounds(x, y) { out[y][x] = c; outlineMask[y][x] = false } }
        func put(_ x: Int, _ y: Int, _ c: PixelColor) { if inBounds(x, y) && out[y][x] == nil && !outlineMask[y][x] { out[y][x] = c } }
        func over(_ x: Int, _ y: Int, _ c: PixelColor) {
            if inBounds(x, y) && (out[y][x] == nil || decor.contains(y * 24 + x)) {
                out[y][x] = c
                outlineMask[y][x] = false
            }
        }

        // Body shading + outline mask
        for y in 0..<24 {
            for x in 0..<24 {
                if let key = g[y][x] {
                    var c = pal[key] ?? .ink
                    if key == "b" {
                        if !filled(x, y - 1) {
                            c = c.mixed(toward: .white, amount: 0.28)
                        } else if !filled(x, y + 1) || !filled(x + 1, y) {
                            c = c.mixed(toward: .black, amount: 0.18)
                        }
                    }
                    out[y][x] = c
                } else if n4.contains(where: { filled(x + $0.0, y + $0.1) }) {
                    outlineMask[y][x] = true
                }
            }
        }

        // Eyes
        let eyePattern: [String]
        switch pose {
        case .idle: eyePattern = sleepEyes
        case .done: eyePattern = happyEyes
        default: eyePattern = PetCatalog.eyes[pet.eyes] ?? PetCatalog.eyes["dot"]!
        }
        let eyeColors: [Character: PixelColor] = [
            "k": sp.eyeColor ?? .ink,
            "w": .white,
            "y": PixelColor(hex: "#ffcf33"),
        ]
        for (ex, ey) in sp.eyes {
            for (j, row) in eyePattern.enumerated() {
                for (i, ch) in row.enumerated() where ch != "." {
                    if let col = eyeColors[ch] {
                        set(ex - 1 + i, ey - 1 + j, col)
                    }
                }
            }
        }

        // Hat
        if let hatID = pet.hat, let hat = PetCatalog.hats[hatID] {
            let y0 = top - hat.rows.count
            var hatCells: [(Int, Int)] = []
            for (j, row) in hat.rows.enumerated() {
                for (i, ch) in row.enumerated() where ch != "." {
                    let x = sp.hatX - 2 + i
                    let y = y0 + j
                    if inBounds(x, y), let col = PetCatalog.hatColors[ch] {
                        out[y][x] = col
                        outlineMask[y][x] = false
                        hatCells.append((x, y))
                    }
                }
            }
            if !hat.bare {
                for (hx, hy) in hatCells {
                    for (dx, dy) in n4 {
                        let nx = hx + dx, ny = hy + dy
                        if inBounds(nx, ny) && out[ny][nx] == nil {
                            outlineMask[ny][nx] = true
                        }
                    }
                }
            }
        }

        // Apply outline
        for y in 0..<24 {
            for x in 0..<24 where outlineMask[y][x] {
                out[y][x] = rar.outline
            }
        }

        // Rarity aura
        if let aura = rar.aura {
            var ring: [(Int, Int)] = []
            for y in 0..<24 {
                for x in 0..<24 where out[y][x] == nil {
                    if n4.contains(where: { inBounds(x + $0.0, y + $0.1) && outlineMask[y + $0.1][x + $0.0] }) {
                        ring.append((x, y))
                    }
                }
            }
            for (x, y) in ring {
                out[y][x] = aura
                decor.insert(y * 24 + x)
            }
        }

        func deco(_ x: Int, _ y: Int, _ c: PixelColor) {
            if inBounds(x, y) && out[y][x] == nil {
                out[y][x] = c
                decor.insert(y * 24 + x)
            }
        }
        func plus(_ x: Int, _ y: Int, _ c: PixelColor, _ core: PixelColor) {
            deco(x, y, core)
            deco(x - 1, y, c)
            deco(x + 1, y, c)
            deco(x, y - 1, c)
            deco(x, y + 1, c)
        }

        let odd = (frame % 2) == 1
        if rar.sparkle != nil || pet.shiny {
            let c = pet.shiny ? PixelColor(hex: "#9ff3ff") : (rar.sparkle ?? .white)
            if odd {
                plus(2, 3, c, .white)
                plus(21, 19, c, .white)
            } else {
                plus(21, 3, c, .white)
                deco(2, 18, c)
            }
        }

        var dy = 0
        switch pose {
        case .idle:
            for (j, row) in zBig.enumerated() {
                for (i, ch) in row.enumerated() where ch == "k" {
                    over(20 + i, j, zColor)
                }
            }
            for (j, row) in zSmall.enumerated() {
                for (i, ch) in row.enumerated() where ch == "k" {
                    over(17 + i, 4 + j, zColor)
                }
            }
        case .work:
            if !odd {
                dy = -1
                let sweat = PixelColor(hex: "#7fd3ff")
                put(sp.hatX + 5, top + 1, sweat)
                put(sp.hatX + 5, top + 2, sweat)
            } else {
                let puff = PixelColor(hex: "#9aa3b4")
                for (x, y) in [(0, 14), (1, 14), (0, 17), (1, 17), (2, 17)] {
                    put(x, y, puff)
                }
            }
        case .blocked:
            // Bobbing red !
            let c = PixelColor(hex: "#ff4d4d")
            let y0 = odd ? 2 : 1
            for y in y0..<(y0 + 4) {
                set(21, y, c)
                set(22, y, c)
            }
            set(21, y0 + 5, c)
            set(22, y0 + 5, c)
        case .asking:
            // Subtle hop to catch attention; the SwiftUI "?" badge renders cleanly in top-right
            if !odd { dy = -1 }
        case .done:
            let gold = PixelColor(hex: "#ffcf33")
            let core = PixelColor(hex: "#fff6b0")
            plus(20, 4, gold, core)
            plus(3, 11, gold, core)
        }

        return ComposedSprite(grid: out, dy: dy)
    }
}

// MARK: - SwiftUI Canvas Renderer

struct PetSpriteView: View {
    let pet: PetDescriptor?
    let pose: PetPose
    let frame: Int
    var size: CGFloat = 44

    var body: some View {
        let composed: ComposedSprite = {
            if let pet {
                return PetSpriteComposer.compose(pet: pet, pose: pose, frame: frame)
            } else {
                return PetSpriteComposer.eggGrid()
            }
        }()

        Canvas(opaque: false, rendersAsynchronously: false) { context, canvasSize in
            let cellW = canvasSize.width / 24.0
            let cellH = canvasSize.height / 24.0
            let dyOffset = CGFloat(composed.dy) * cellH

            for y in 0..<24 {
                for x in 0..<24 {
                    guard let pixel = composed.grid[y][x] else { continue }
                    let rect = CGRect(
                        x: (CGFloat(x) * cellW).rounded(.down),
                        y: (CGFloat(y) * cellH + dyOffset).rounded(.down),
                        width: ceil(cellW),
                        height: ceil(cellH)
                    )
                    context.fill(Path(rect), with: .color(pixel.swiftUIColor))
                }
            }
        }
        .frame(width: size, height: size)
        .drawingGroup()
    }
}
