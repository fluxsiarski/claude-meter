//
//  ContentView.swift
//  ClaudeMeter
//
//  Mini in-app view of the same two bars — and, more importantly, a refresh remote:
//  every time this app comes to the foreground it asks WidgetKit to reload all placed
//  widgets. Reloads requested while the app is in the foreground are BUDGET-FREE, so
//  "tap widget → app opens → widgets refresh" is a reliable fix-it gesture.
//

import SwiftUI
import WidgetKit

// Same gist mailbox the widget reads (app target can't see the widget target's code).
private struct Mailbox: Decodable {
    let session_pct: Double
    let session_reset: Double
    let week_pct: Double
    let week_reset: Double
    let updated_at: Double
}

private enum AppTok {
    static let bg       = Color(.sRGB, red: 0x1B / 255.0, green: 0x19 / 255.0, blue: 0x17 / 255.0)
    static let track    = Color.white.opacity(0.12)
    static let cardFill = Color.white.opacity(0.05)
    static let border   = Color.white.opacity(0.07)
    static let muted    = Color.white.opacity(0.45)

    static func level(_ pct: Double) -> Color {
        switch pct {
        case ..<50:  return Color(.sRGB, red: 0x5D / 255.0, green: 0xD8 / 255.0, blue: 0x8E / 255.0)
        case ..<80:  return Color(.sRGB, red: 0xF5 / 255.0, green: 0xC8 / 255.0, blue: 0x4D / 255.0)
        default:     return Color(.sRGB, red: 0xF2 / 255.0, green: 0x64 / 255.0, blue: 0x61 / 255.0)
        }
    }
}

private func appDurText(_ seconds: Int) -> String {
    let s = max(seconds, 0)
    if s >= 86400 { let d = s / 86400; let h = (s % 86400) / 3600; return "\(d) day\(d == 1 ? "" : "s"), \(h) hr" }
    if s >= 3600  { let h = s / 3600;  let m = (s % 3600) / 60;    return "\(h) hr, \(m) min" }
    return "\(max(s / 60, 1)) min"
}

private struct AppBar: View {
    let label: String
    let pct: Double
    let reset: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("\(Int(pct.rounded()))%")
                    .font(.system(size: 34, weight: .heavy)).monospacedDigit()
                    .foregroundStyle(AppTok.level(pct))
                Spacer()
                Text(label)
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                    .padding(.vertical, 5).padding(.horizontal, 12)
                    .background(Capsule().fill(Color.white.opacity(0.10)))
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(AppTok.track)
                    Capsule().fill(AppTok.level(pct))
                        .frame(width: max(6, geo.size.width * min(max(pct, 0), 100) / 100))
                }
            }
            .frame(height: 7)
            Text(reset > Date() ? "Resets in \(appDurText(Int(reset.timeIntervalSinceNow)))" : "Reset ✓")
                .font(.system(size: 13)).monospacedDigit().foregroundStyle(AppTok.muted)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(AppTok.cardFill)
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AppTok.border, lineWidth: 1))
        )
    }
}

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var box: Mailbox?
    @State private var failed = false
    @State private var refreshing = false   // in-flight guard (launch fires .task AND .active)

    private let url = URL(string: GistConfig.rawURL)!   // your gist address lives in Config.swift (gitignored)

    var body: some View {
        ZStack {
            AppTok.bg.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 18) {
                Text("Claude Meter")
                    .font(.system(size: 32, weight: .heavy)).foregroundStyle(.white)

                if let box {
                    AppBar(label: "Current", pct: box.session_pct,
                           reset: Date(timeIntervalSince1970: box.session_reset))
                    AppBar(label: "Weekly", pct: box.week_pct,
                           reset: Date(timeIntervalSince1970: box.week_reset))
                    if box.updated_at > 0 {
                        Text("Data from your Mac, \(Date(timeIntervalSince1970: box.updated_at).formatted(.relative(presentation: .named)))")
                            .font(.system(size: 13)).foregroundStyle(AppTok.muted)
                    }
                } else {
                    Text(failed ? "Couldn't reach the Gist — check your connection." : "Loading…")
                        .font(.system(size: 15)).foregroundStyle(AppTok.muted)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 40)
                }

                Spacer()

                Button {
                    Task { await refresh() }
                } label: {
                    Label("Refresh widgets now", systemImage: "arrow.triangle.2.circlepath")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)

                Text("Opening this app also refreshes your home & lock screen widgets.")
                    .font(.system(size: 12)).foregroundStyle(AppTok.muted)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
            .padding(24)
        }
        .task { await refresh() }
        .onChange(of: scenePhase) { _, phase in
            // Foreground → pull fresh numbers + reload widgets (budget-free while foregrounded).
            // Background → one last reload so widgets carry the freshest data into the gap.
            if phase == .active { Task { await refresh() } }
            if phase == .background { WidgetCenter.shared.reloadAllTimelines() }
        }
    }

    private func refresh() async {
        if refreshing { return }
        refreshing = true
        defer { refreshing = false }
        var req = URLRequest(url: URL(string: "\(url.absoluteString)?cb=\(Int(Date().timeIntervalSince1970))")!)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval = 8
        do {
            let (data, _) = try await URLSession.shared.data(for: req)
            box = try JSONDecoder().decode(Mailbox.self, from: data)
            failed = false
        } catch {
            failed = box == nil
        }
        WidgetCenter.shared.reloadAllTimelines()
    }
}

#Preview {
    ContentView()
}
