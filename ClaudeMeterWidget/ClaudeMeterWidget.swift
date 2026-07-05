//
//  ClaudeMeterWidget.swift
//  ClaudeMeterWidget
//
//  Claude usage widget — recreated 1:1 from the design handoff.
//  Medium = "2b" (Current + Weekly cards, mascot top-right, refresh under title).
//  Small  = "3b" (Current only, hero mascot on the right).
//  Data comes from the GitHub Gist mailbox.
//

import WidgetKit
import SwiftUI
import UIKit
import AppIntents

// MARK: - Colors / tokens

extension Color {
    init(rgb: UInt) {
        self.init(.sRGB,
                  red: Double((rgb >> 16) & 0xFF) / 255,
                  green: Double((rgb >> 8) & 0xFF) / 255,
                  blue: Double(rgb & 0xFF) / 255)
    }
}

enum Tok {
    static let bg          = Color(rgb: 0x1B1917)
    static let green       = Color(rgb: 0x5DD88E)
    static let cardFill    = Color.white.opacity(0.05)
    static let cardBorder  = Color.white.opacity(0.07)
    static let pillFill    = Color.white.opacity(0.10)
    static let track       = Color.white.opacity(0.12)
    static let muted       = Color.white.opacity(0.45)
    static let faint       = Color.white.opacity(0.38)

    /// Keeps the green/yellow/red feature; green matches the handoff token.
    static func level(_ pct: Double) -> Color {
        switch pct {
        case ..<50:  return green
        case ..<80:  return Color(rgb: 0xF5C84D)
        default:     return Color(rgb: 0xF26461)
        }
    }
}

/// "17 min, 55 sec" / "2 days, 13 hr" / "5 min, 19 sec"
func durText(_ seconds: Int) -> String {
    let s = max(seconds, 0)
    if s >= 86400 { let d = s / 86400; let h = (s % 86400) / 3600; return "\(d) day\(d == 1 ? "" : "s"), \(h) hr" }
    if s >= 3600  { let h = s / 3600;  let m = (s % 3600) / 60;    return "\(h) hr, \(m) min" }
    if s >= 60    { let m = s / 60;    let sec = s % 60;           return "\(m) min, \(sec) sec" }
    return "\(s) sec"
}

/// "just now" / "5 min ago" / "2 hr ago" / "1 day ago"
func agoText(_ seconds: Int) -> String {
    let s = max(seconds, 0)
    if s < 60 { return "just now" }
    if s < 3600 { return "\(s / 60) min ago" }
    if s < 86400 { return "\(s / 3600) hr ago" }
    let d = s / 86400; return "\(d) day\(d == 1 ? "" : "s") ago"
}

// MARK: - Mascots

enum Mascots {
    static func names() -> [String] {
        (1...24).map { "mascot\($0)" }.filter { UIImage(named: $0) != nil }
    }
    /// Pseudo-random pick that changes every ~20 minutes.
    static func name(for date: Date) -> String? {
        let n = names()
        guard !n.isEmpty else { return nil }
        let bucket = Int(date.timeIntervalSince1970 / 1200)
        let h = bucket &* 2654435761
        return n[((h % n.count) + n.count) % n.count]
    }
}

/// Code-drawn fallback if no mascot PNGs are imported.
struct PixelMascot: View {
    var pixel: CGFloat = 5
    private let pattern: [[Int]] = [
        [0,0,1,1,1,1,1,0,0],[0,1,1,1,1,1,1,1,0],[1,1,1,1,1,1,1,1,1],
        [1,1,2,1,1,1,2,1,1],[1,1,1,1,1,1,1,1,1],[1,1,1,2,2,2,1,1,1],
        [0,1,1,1,1,1,1,1,0],[0,1,0,0,0,0,0,1,0],[1,1,0,0,0,0,0,1,1],
    ]
    private func color(_ v: Int) -> Color { v == 1 ? Tok.green : (v == 2 ? .black.opacity(0.85) : .clear) }
    var body: some View {
        VStack(spacing: 0) {
            ForEach(pattern.indices, id: \.self) { r in
                HStack(spacing: 0) {
                    ForEach(pattern[r].indices, id: \.self) { c in
                        Rectangle().fill(color(pattern[r][c])).frame(width: pixel, height: pixel)
                    }
                }
            }
        }
    }
}

/// Mascot image (aspect-fit, never cropped) with a drawn fallback.
struct MascotImage: View {
    var name: String?
    var body: some View {
        if let name {
            Image(name).resizable().scaledToFit()
        } else {
            PixelMascot(pixel: 5)
        }
    }
}

// MARK: - Data model

struct MeterEntry: TimelineEntry {
    let date: Date
    let sessionPct: Int
    let weekPct: Int
    let sessionRemain: Int   // seconds to reset (<=0 = already reset)
    let weekRemain: Int
    let dataAt: Date         // when the MAC produced this data (gist updated_at) — "Updated X ago"
    let mascot: String?
    let ok: Bool
}

private struct Mailbox: Decodable {
    let session_pct: Double
    let session_reset: Double
    let week_pct: Double
    let week_reset: Double
    let updated_at: Double
}

struct Fetched {
    let sessionPct: Double, weekPct: Double
    let sessionReset: Date, weekReset: Date
    let dataAt: Date         // gist updated_at — when the Mac pushed these numbers (honest freshness)
    let ok: Bool             // false ONLY if there's no data at all (never fetched, no cache)
    let fresh: Bool          // true = just downloaded; false = served from the saved copy
}

// MARK: - Loader (shared by the timeline provider and the refresh intent)

enum GistLoader {
    static let urlString = GistConfig.rawURL       // your gist address lives in Config.swift (gitignored)
    static let cacheKey = "claudemeter.lastGood"   // last successful values, for offline resilience

    static func load() async -> Fetched {
        let defaults = UserDefaults.standard
        let busted = urlString + "?cb=\(Int(Date().timeIntervalSince1970))"
        if let url = URL(string: busted) {
            do {
                var req = URLRequest(url: url)
                req.cachePolicy = .reloadIgnoringLocalCacheData
                req.timeoutInterval = 5           // fail fast so we fall back to the saved copy quickly
                let (data, _) = try await URLSession.shared.data(for: req)
                let m = try JSONDecoder().decode(Mailbox.self, from: data)
                let dataAt = m.updated_at > 0 ? Date(timeIntervalSince1970: m.updated_at) : Date()
                // Cache the good values so a later network blip can reuse them.
                defaults.set(["sp": m.session_pct, "sr": m.session_reset,
                              "wp": m.week_pct, "wr": m.week_reset,
                              "ua": dataAt.timeIntervalSince1970], forKey: cacheKey)
                return Fetched(sessionPct: m.session_pct, weekPct: m.week_pct,
                               sessionReset: Date(timeIntervalSince1970: m.session_reset),
                               weekReset: Date(timeIntervalSince1970: m.week_reset),
                               dataAt: dataAt, ok: true, fresh: true)
            } catch {
                // fall through to the cached values below
            }
        }
        // Network failed → reuse the LAST GOOD data so the widget never blanks on a blip.
        if let d = defaults.dictionary(forKey: cacheKey) as? [String: Double],
           let sp = d["sp"], let sr = d["sr"], let wp = d["wp"], let wr = d["wr"] {
            let ua = d["ua"] ?? d["ft"] ?? Date().timeIntervalSince1970   // "ft" = pre-updated_at cache format
            return Fetched(sessionPct: sp, weekPct: wp,
                           sessionReset: Date(timeIntervalSince1970: sr),
                           weekReset: Date(timeIntervalSince1970: wr),
                           dataAt: Date(timeIntervalSince1970: ua), ok: true, fresh: false)
        }
        // Truly nothing yet (first run with no network) → the only case that shows the calm "—".
        return Fetched(sessionPct: 0, weekPct: 0, sessionReset: Date(), weekReset: Date(),
                       dataAt: Date(), ok: false, fresh: false)
    }
}

// MARK: - Refresh intent (tap-to-refresh button, iOS 17+)

/// Tapping the widget's refresh button runs this in the extension. When perform() returns,
/// WidgetKit reloads the tapped widget IMMEDIATELY — guaranteed, and it does NOT count
/// against the ~40-70/day refresh budget. The only legal "refresh now" without a server.
struct RefreshIntent: AppIntent {
    static let title: LocalizedStringResource = "Refresh Claude Meter"
    static let description = IntentDescription("Fetches the latest Claude usage numbers.")

    func perform() async throws -> some IntentResult {
        _ = await GistLoader.load()               // fetch + save to the shared cache
        // Nudge the OTHER placed widgets (e.g. lock screen). Unlike the tapped widget's
        // guaranteed instant reload, this one rides the normal budget and may be deferred.
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

// MARK: - Provider

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> MeterEntry {
        MeterEntry(date: Date(), sessionPct: 13, weekPct: 1,
                   sessionRemain: 17 * 60 + 55, weekRemain: 2 * 86400 + 13 * 3600,
                   dataAt: Date().addingTimeInterval(-120), mascot: Mascots.name(for: Date()), ok: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (MeterEntry) -> Void) {
        // Gallery previews must never wait on the network (slow snapshots during placement
        // are a documented cause of the stuck gray skeleton).
        if context.isPreview { completion(placeholder(in: context)); return }
        Task {
            let f = await GistLoader.load()
            completion(makeEntry(at: Date(), from: f))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MeterEntry>) -> Void) {
        Task {
            let f = await GistLoader.load()
            let now = Date()
            // iOS grants only ~40-70 reloads/DAY and treats .after as a mere request, so the
            // timeline must SURVIVE long gaps: ~6 hours of frames (5-min steps for the first
            // hour, then 15-min), plus exact frames at each reset moment so the bars self-zero
            // and captions flip even if iOS never reloads us in between.
            var times: [Date] = []
            for m in stride(from: 0, through: 60, by: 5) {
                times.append(now.addingTimeInterval(Double(m) * 60))
            }
            for m in stride(from: 75, through: 360, by: 15) {
                times.append(now.addingTimeInterval(Double(m) * 60))
            }
            for reset in [f.sessionReset, f.weekReset] {
                let t = reset.addingTimeInterval(1)   // +1s so the "<= 0" zeroing triggers
                if t > now && t <= now.addingTimeInterval(6 * 3600) { times.append(t) }
            }
            times.sort()
            let entries = times.map { makeEntry(at: $0, from: f) }
            // Reload request: fresh download → ~20 min (72/day pace, matches the budget) ·
            // cached blip / genuine no-data → ~5 min. NOTE: don't hammer retries faster —
            // aggressive reloads burn the budget and make recovery SLOWER, not faster.
            let reloadAt = now.addingTimeInterval(f.ok && f.fresh ? 1200 : 300)
            completion(Timeline(entries: entries, policy: .after(reloadAt)))
        }
    }

    private func makeEntry(at t: Date, from f: Fetched) -> MeterEntry {
        let sRem = Int(f.sessionReset.timeIntervalSince(t))
        let wRem = Int(f.weekReset.timeIntervalSince(t))
        return MeterEntry(
            date: t,
            sessionPct: sRem <= 0 ? 0 : Int(f.sessionPct.rounded()),
            weekPct: wRem <= 0 ? 0 : Int(f.weekPct.rounded()),
            sessionRemain: sRem,
            weekRemain: wRem,
            dataAt: f.dataAt,
            mascot: Mascots.name(for: t),
            ok: f.ok)          // carry the real state so views can show a calm "—" when there's no data
    }
}

// MARK: - Stat card (structure matches design handoff v3 / UsageWidget.swift)

struct StatCard: View {
    let pct: Int
    let label: String
    let remain: Int
    var ok: Bool = true          // false → calm "—" placeholder (no data yet), never an error glyph
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(ok ? "\(pct)%" : "—")
                    .font(.system(size: 26, weight: .heavy)).tracking(-0.5)
                    .monospacedDigit().foregroundStyle(ok ? Tok.level(Double(pct)) : Tok.muted)
                    .lineLimit(1).minimumScaleFactor(0.7).layoutPriority(1)
                    .invalidatableContent()   // dims while a tapped RefreshIntent is fetching
                Spacer(minLength: 6)
                Text(label)
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                    .lineLimit(1).fixedSize()
                    .padding(.vertical, 4).padding(.horizontal, 10)
                    .background(Capsule().fill(Tok.pillFill))
            }

            // progress bar (inlined, Capsule — per handoff)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Tok.track)
                    Capsule().fill(Tok.level(Double(pct)))
                        .frame(width: ok ? max(5, geo.size.width * CGFloat(min(max(pct, 0), 100)) / 100) : 0)
                }
            }
            .frame(height: 5)

            Text(!ok ? "Resets in —" : (remain > 0 ? "Resets in \(durText(remain))" : "Reset ✓"))
                .font(.system(size: 11)).monospacedDigit().foregroundStyle(Tok.muted)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(.vertical, 8).padding(.horizontal, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Tok.cardFill)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Tok.cardBorder, lineWidth: 1)
                )
        )
    }
}

// MARK: - Medium (2b)

struct MediumView: View {
    let entry: MeterEntry
    var body: some View {
        // Structure matches design handoff v3 (UsageWidget.swift / UsageMediumView).
        // Content kept compact so the (vertically-centered) widget gets top/bottom breathing room.
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                // The whole title block is the refresh button (guaranteed instant reload,
                // budget-free) — big enough to actually hit with a finger.
                Button(intent: RefreshIntent()) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Usage")
                            .font(.system(size: 25, weight: .heavy)).tracking(-0.5).foregroundStyle(.white)
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 11, weight: .semibold))
                            Text(entry.ok ? "Updated \(agoText(Int(entry.date.timeIntervalSince(entry.dataAt))))" : "Waiting for data…")
                                .font(.system(size: 11, weight: .semibold)).monospacedDigit()
                                .invalidatableContent()
                        }
                        .foregroundStyle(Tok.muted)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Spacer(minLength: 8)
                MascotImage(name: entry.mascot)            // rotating mascot kept (aspect-fit + fallback)
                    .frame(width: 52, height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            HStack(spacing: 12) {
                StatCard(pct: entry.sessionPct, label: "Current", remain: entry.sessionRemain, ok: entry.ok)
                StatCard(pct: entry.weekPct, label: "Weekly", remain: entry.weekRemain, ok: entry.ok)
            }
        }
        // No outer padding: horizontal breathing from system margins; vertical from compact content.
    }
}

// MARK: - Small (3b)

struct SmallView: View {
    let entry: MeterEntry
    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                // Whole header row = refresh button (a lone 10pt icon is untappable).
                // fixedSize on the title: NEVER let "Usage" wrap ("Usa ge" bug seen on device —
                // the real widget is narrower than the render canvas; the mascot shrinks instead).
                Button(intent: RefreshIntent()) {
                    HStack(spacing: 6) {
                        Text("Usage")
                            .font(.system(size: 16, weight: .heavy)).tracking(-0.3).foregroundStyle(.white)
                            .lineLimit(1).fixedSize()
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 10, weight: .bold)).foregroundStyle(Tok.faint)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.ok ? "\(entry.sessionPct)%" : "—")
                        .font(.system(size: 38, weight: .heavy)).tracking(-1.1)
                        .monospacedDigit().foregroundStyle(entry.ok ? Tok.level(Double(entry.sessionPct)) : Tok.muted)
                        .lineLimit(1).minimumScaleFactor(0.5)
                        .invalidatableContent()
                    Text("CURRENT")
                        .font(.system(size: 9, weight: .bold)).tracking(0.8).foregroundStyle(Tok.faint)
                }
                Spacer(minLength: 0)
                Text(!entry.ok ? "Resets in —" : (entry.sessionRemain > 0 ? "Resets in\n\(durText(entry.sessionRemain))" : "Reset ✓"))
                    .font(.system(size: 10)).monospacedDigit().foregroundStyle(Tok.muted).lineSpacing(2)
                    .lineLimit(2).minimumScaleFactor(0.7).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            MascotImage(name: entry.mascot)
                .frame(maxWidth: 54, maxHeight: .infinity)
        }
        // No outer padding — WidgetKit's automatic ~16pt safe margin handles the inset.
    }
}

// MARK: - Lock-screen (accessory) widgets

/// One ring (track + filled arc) starting at 12 o'clock, clockwise. White + opacity only —
/// the system re-tints lock-screen widgets to a monochrome "vibrant" material (design handoff 4d).
private struct RingArc: View {
    let fraction: Double          // 0...1
    let lineWidth: CGFloat
    let trackOpacity: Double
    let fillOpacity: Double
    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(trackOpacity), lineWidth: lineWidth)
            Circle()
                // clamp to a tiny sliver so a 1% reading still shows
                .trim(from: 0, to: fraction <= 0 ? 0 : max(0.02, min(1.0, fraction)))
                .stroke(Color.white.opacity(fillOpacity), lineWidth: lineWidth)  // butt cap (default)
                .rotationEffect(.degrees(-90))                                   // start at top
        }
    }
}

/// Lock-screen circular = concentric dual-ring (variant 4d):
/// outer ring = week, inner ring = session (today), center = session %.
struct LockCircular: View {
    let entry: MeterEntry
    var body: some View {
        // The whole ring is a tap-to-refresh button: tap → fresh numbers in place,
        // no app launch. Inactive until Face ID has unlocked the phone.
        Button(intent: RefreshIntent()) {
            GeometryReader { geo in
                let d = min(geo.size.width, geo.size.height)
                let outerStroke = d * 0.105
                let innerInset  = d * 0.14
                let innerStroke = d * 0.105
                let labelSize   = d * 0.20
                let noData = !entry.ok        // no data yet → empty rings + "—", never a broken glyph
                ZStack {
                    RingArc(fraction: noData ? 0 : Double(entry.weekPct) / 100,
                            lineWidth: outerStroke, trackOpacity: 0.20, fillOpacity: 0.90)
                        .padding(outerStroke / 2)
                    RingArc(fraction: noData ? 0 : Double(entry.sessionPct) / 100,
                            lineWidth: innerStroke, trackOpacity: 0.20, fillOpacity: 1.0)
                        .padding(innerInset + innerStroke / 2)
                    // Brand watermark: Claude burst, faint white, behind the number (variant 6c).
                    Image("ClaudeBurst")
                        .renderingMode(.template)    // drop the coral → takes the vibrant tint
                        .resizable()
                        .scaledToFit()
                        .frame(width: d * 0.48, height: d * 0.48)
                        .foregroundStyle(.white)
                        .opacity(0.20)
                    Text(noData ? "—" : "\(entry.sessionPct)%")
                        .font(.system(size: labelSize, weight: .bold))
                        .tracking(-0.3).monospacedDigit().minimumScaleFactor(0.7)
                        .foregroundStyle(.white)
                        .invalidatableContent()
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct LockRectangular: View {
    let entry: MeterEntry
    var body: some View {
        // Whole rectangle = tap-to-refresh (same as the circular ring).
        Button(intent: RefreshIntent()) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) { Image(systemName: "gauge.with.needle.fill"); Text("Claude").bold() }
                    .font(.caption2).widgetAccentable()
                Gauge(value: entry.ok ? Double(entry.sessionPct) : 0, in: 0...100) { Text("S") } currentValueLabel: { Text(entry.ok ? "\(entry.sessionPct)%" : "—") }
                    .gaugeStyle(.accessoryLinearCapacity)
                Gauge(value: entry.ok ? Double(entry.weekPct) : 0, in: 0...100) { Text("W") } currentValueLabel: { Text(entry.ok ? "\(entry.weekPct)%" : "—") }
                    .gaugeStyle(.accessoryLinearCapacity)
            }
            .invalidatableContent()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct LockInline: View {
    let entry: MeterEntry
    var body: some View {
        Label(entry.ok ? "Today \(entry.sessionPct)% · Week \(entry.weekPct)%" : "Today — · Week —", systemImage: "circle.dashed")
    }
}

// MARK: - Top-level view

struct ClaudeMeterWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    var entry: MeterEntry

    var body: some View {
        content
            .containerBackground(for: .widget) {
                switch family {
                case .systemSmall, .systemMedium, .systemLarge: Tok.bg
                default: Color.clear
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        // Every family renders its normal layout; each view degrades to a calm "—" / empty
        // ring when entry.ok == false. No family ever shows a crossed-wifi/"No data" error —
        // a lock-screen widget can freeze on one frame for a long time, so it must never look broken.
        switch family {
        case .accessoryCircular:    LockCircular(entry: entry)
        case .accessoryRectangular: LockRectangular(entry: entry)
        case .accessoryInline:      LockInline(entry: entry)
        case .systemSmall:          SmallView(entry: entry)
        default:                    MediumView(entry: entry)
        }
    }
}

// MARK: - Widget definition

struct ClaudeMeterWidget: Widget {
    let kind: String = "ClaudeMeterWidget"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: Provider()) { entry in
            ClaudeMeterWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Claude Meter")
        .description("Your Claude session & weekly usage.")
        .supportedFamilies([
            .systemSmall, .systemMedium,
            .accessoryCircular, .accessoryRectangular, .accessoryInline
        ])
        // NOTE: intentionally NOT using .contentMarginsDisabled() — let WidgetKit apply
        // its ~16pt safe inset (background still bleeds to edges). Per design handoff v2.
    }
}

// MARK: - Previews

#Preview("Medium 2b", as: .systemMedium) {
    ClaudeMeterWidget()
} timeline: {
    MeterEntry(date: .now, sessionPct: 13, weekPct: 1,
               sessionRemain: 17 * 60 + 55, weekRemain: 2 * 86400 + 13 * 3600,
               dataAt: .now.addingTimeInterval(-120), mascot: nil, ok: true)
}

#Preview("Small 3b", as: .systemSmall) {
    ClaudeMeterWidget()
} timeline: {
    MeterEntry(date: .now, sessionPct: 13, weekPct: 1,
               sessionRemain: 8 * 60 + 57, weekRemain: 0,
               dataAt: .now, mascot: nil, ok: true)
}

#Preview("Lock 4d", as: .accessoryCircular) {
    ClaudeMeterWidget()
} timeline: {
    MeterEntry(date: .now, sessionPct: 18, weekPct: 46,
               sessionRemain: 2 * 3600, weekRemain: 3 * 86400, dataAt: .now, mascot: nil, ok: true)
}

// No-data state: must show empty rings + "—", NEVER a crossed-wifi. Self-heals when data returns.
#Preview("Lock no-data", as: .accessoryCircular) {
    ClaudeMeterWidget()
} timeline: {
    MeterEntry(date: .now, sessionPct: 0, weekPct: 0, sessionRemain: 0,
               weekRemain: 0, dataAt: .now, mascot: nil, ok: false)
}

#Preview("Medium no-data", as: .systemMedium) {
    ClaudeMeterWidget()
} timeline: {
    MeterEntry(date: .now, sessionPct: 0, weekPct: 0, sessionRemain: 0,
               weekRemain: 0, dataAt: .now, mascot: nil, ok: false)
}
