import CoreGraphics
import CoreText
import Foundation
import iWorkoutShared
#if canImport(UIKit)
import UIKit
private typealias SystemFont = UIFont
#else
import AppKit
private typealias SystemFont = NSFont
#endif

/// Textes et bornes kilométriques dessinés par-dessus la scène 3D.
struct ReplayOverlay {
    private struct Mark { let number: Int, place: SIMD2<Float>, frame: Int }

    private let style: ReplayStyle, title: String, subtitle: String, units: UnitSystem
    private let replay: RouteReplay
    private let marks: [Mark]
    private let summary: [(String, String)]
    private let ink: CGColor, badge: CGColor, badgeInk: CGColor

    init(style: ReplayStyle, title: String, subtitle: String, units: UnitSystem, session: RunningSession, replay: RouteReplay, track: ReplayTrack) {
        (self.style, self.title, self.subtitle, self.units, self.replay) = (style, title, subtitle, units, replay)
        func color(_ hex: UInt32) -> CGColor { CGColor(srgbRed: CGFloat(hex >> 16 & 0xff) / 255, green: CGFloat(hex >> 8 & 0xff) / 255, blue: CGFloat(hex & 0xff) / 255, alpha: 1) }
        switch style {
        case .city: (ink, badge, badgeInk) = (color(0x2A2233), color(0x2A2233), color(0xFFFFFF))
        case .planet: (ink, badge, badgeInk) = (color(0x2D1F57), color(0x2D1F57), color(0xFFFFFF))
        case .night: (ink, badge, badgeInk) = (color(0xFFFFFF), color(0xFFD25A), color(0x1A1630))
        }
        // Une borne par kilomètre, plus espacées sur les longs parcours.
        let unit = Self.unit(units), final = (replay.frames.last?.meters ?? 0) / unit
        let step = final <= 15 ? 1 : final <= 32 ? 2 : final <= 80 ? 5 : 10
        var marks: [Mark] = [], next = step
        for (index, frame) in replay.frames.enumerated() {
            while let meters = frame.meters, meters / unit >= Double(next) {
                marks.append(Mark(number: next, place: track.head[index], frame: index))
                next += step
            }
        }
        self.marks = marks
        var summary: [(String, String)] = []
        if let last = replay.frames.last, let meters = last.meters, meters >= 200 {
            summary.append((tr("Allure moyenne"), Formatters.pace_string(sec_per_km: last.activeSeconds / meters * 1_000, unitSystem: units)))
        }
        let beats = replay.frames.compactMap(\.heart)
        if beats.count * 2 > replay.frames.count { summary.append((tr("FC moyenne"), "\(Int((beats.reduce(0, +) / Double(beats.count)).rounded())) bpm")) }
        self.summary = summary
    }

    private static func font(_ size: CGFloat, _ weight: SystemFont.Weight) -> CTFont { SystemFont.monospacedDigitSystemFont(ofSize: size, weight: weight) as CTFont }

    private static func line(_ text: String, _ font: CTFont, _ color: CGColor) -> (line: CTLine, width: CGFloat) {
        let attributes = [kCTFontAttributeName: font, kCTForegroundColorAttributeName: color] as CFDictionary
        let line = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, text as CFString, attributes))
        return (line, CTLineGetTypographicBounds(line, nil, nil, nil))
    }

    private enum Side { case left, center, right }

    /// Écrit une ligne, réduite si elle dépasse `limit`, et rend sa largeur.
    @discardableResult
    private func write(_ text: String, _ context: CGContext, _ size: CGFloat, _ weight: SystemFont.Weight, _ color: CGColor, x: CGFloat, baseline: CGFloat, side: Side = .left, limit: CGFloat = 936) -> CGFloat {
        var result = Self.line(text, Self.font(size, weight), color)
        if result.width > limit { result = Self.line(text, Self.font(max(size * 0.55, size * limit / result.width), weight), color) }
        if result.width > limit, let short = CTLineCreateTruncatedLine(result.line, limit, .end, Self.line("…", Self.font(size * 0.55, weight), color).line) { result = (short, limit) }
        // Core Graphics compte depuis le bas de l'image.
        let start = switch side { case .left: x; case .center: x - result.width / 2; case .right: x - result.width }
        context.textPosition = CGPoint(x: start, y: CGFloat(ReplayRenderer.height) - baseline)
        CTLineDraw(result.line, context)
        return result.width
    }

    func draw(_ index: Int, shot: ReplayRenderer.Shot, into context: CGContext) {
        let last = replay.frames.count - 1, frame = replay.frames[min(index, last)], margin: CGFloat = 72, right = CGFloat(ReplayRenderer.width) - margin
        let soft = ink.copy(alpha: 0.72) ?? ink
        drawMarks(index, shot: shot, context)
        write(title, context, 74, .bold, ink, x: margin, baseline: 196)
        write(subtitle, context, 36, .medium, soft, x: margin, baseline: 250)

        let time = Formatters.duration_string(seconds: frame.activeSeconds)
        // Le bilan apparaît une demi-seconde après l'arrivée et pousse les grands chiffres vers le haut.
        let shown = summary.isEmpty ? 0 : min(1, max(0, CGFloat(index - last - 12) / 14)), rise = shown * shown * (3 - 2 * shown) * 104, baseline = 1_770 - rise
        if let meters = frame.meters {
            let clock = write(time, context, 84, .bold, ink, x: right, baseline: baseline, side: .right, limit: 380)
            let width = write(Formatters.number_string(meters / Self.unit(units), decimals: 2), context, 168, .heavy, ink, x: margin - 6, baseline: baseline, limit: right - margin - clock - 150)
            write(units == .imperial ? "mi" : "km", context, 56, .semibold, soft, x: margin + width + 10, baseline: baseline)
        } else { write(time, context, 168, .heavy, ink, x: margin - 6, baseline: baseline) }
        if shown > 0 {
            context.saveGState()
            context.setAlpha(shown)
            for (position, cell) in summary.enumerated() {
                let side: Side = position == 0 ? .left : .right, x = position == 0 ? margin : right
                write(cell.0, context, 30, .medium, soft, x: x, baseline: 1_730, side: side, limit: 440)
                write(cell.1, context, 54, .bold, ink, x: x, baseline: 1_790, side: side, limit: 440)
            }
            context.restoreGState()
        }
        write("iWorkout · © OpenStreetMap, OpenMapTiles, OpenFreeMap", context, 21, .regular, soft, x: right, baseline: 1_862, side: .right)
    }

    private static func unit(_ units: UnitSystem) -> Double { units == .imperial ? 1_609.344 : 1_000 }

    private func drawMarks(_ index: Int, shot: ReplayRenderer.Shot, _ context: CGContext) {
        struct Post { var numbers: [Int], foot: CGPoint, size: CGFloat, alpha: CGFloat }
        var posts: [Post] = []
        for mark in marks where mark.frame <= index {
            guard let screen = shot.screen(mark.place), screen.x > 20, screen.x < Float(ReplayRenderer.width) - 20 else { continue }
            // Les bornes s'effacent avant d'atteindre les textes.
            let alpha = CGFloat(min(1, (screen.y - 330) / 70, (1_550 - screen.y) / 70)), foot = CGPoint(x: CGFloat(screen.x), y: CGFloat(screen.y))
            guard alpha > 0 else { continue }
            // Deux passages au même endroit partagent une borne : « 3 · 9 ».
            if let near = posts.firstIndex(where: { abs($0.foot.x - foot.x) < 34 + CGFloat($0.numbers.count) * 24 && abs($0.foot.y - foot.y) < 58 }) {
                if posts[near].numbers.count < 3 { posts[near].numbers.append(mark.number) }
                continue
            }
            let age = min(1, CGFloat(index - mark.frame) / 10) - 1, size = 1 + 2.7 * age * age * age + 1.7 * age * age
            posts.append(Post(numbers: [mark.number], foot: foot, size: max(0.01, size), alpha: alpha))
        }
        for post in posts.sorted(by: { $0.foot.y < $1.foot.y }) {
            let text = Self.line(post.numbers.map(String.init).joined(separator: " · "), Self.font(34, .bold), badgeInk), width = max(58, text.width + 30)
            context.saveGState()
            context.setAlpha(post.alpha)
            context.translateBy(x: post.foot.x, y: CGFloat(ReplayRenderer.height) - post.foot.y)
            context.scaleBy(x: post.size, y: post.size)
            context.setFillColor(badge)
            context.fill(CGRect(x: -2.5, y: 0, width: 5, height: 66))
            context.addPath(CGPath(roundedRect: CGRect(x: -width / 2, y: 62, width: width, height: 54), cornerWidth: 14, cornerHeight: 14, transform: nil))
            context.fillPath()
            context.textPosition = CGPoint(x: -text.width / 2, y: 77)
            CTLineDraw(text.line, context)
            context.restoreGState()
        }
    }
}
