import SwiftUI

// Jen pro screenshoty ze simulátoru: widgety v reálných velikostech (iPhone 16/17 Pro) a ve všech stavech.
@main
struct PreviewApp: App {
    var body: some Scene {
        WindowGroup { Gallery().preferredColorScheme(.dark) }
    }
}

struct Gallery: View {
    private let typical = TodaySnapshot(date: Self.today, kcal: 1240, kcalGoal: 2250, protein: 86, proteinGoal: 140, updated: 0)
    private let over = TodaySnapshot(date: Self.today, kcal: 2410, kcalGoal: 2250, protein: 152, proteinGoal: 140, updated: 0)
    private let yesterday = TodaySnapshot(date: "2000-01-01", kcal: 1900, kcalGoal: 2250, protein: 120, proteinGoal: 140, updated: 0)

    static var today: String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: Date())
    }

    private let glassOnly = ProcessInfo.processInfo.arguments.contains("-glass")

    var body: some View {
        ScrollView {
            if glassOnly { glassSection.padding(.horizontal, 24).padding(.vertical, 60) } else { gallery }
        }
        .background(LinearGradient(colors: [Color(red: 0.95, green: 0.45, blue: 0.35), Color(red: 0.55, green: 0.25, blue: 0.75), Color(red: 0.12, green: 0.2, blue: 0.5)], startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea())
    }

    private var glassSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Čirý vzhled plochy (přibližně)").font(.caption).foregroundStyle(.white.opacity(0.8))
            HStack(spacing: 16) {
                glassTile(small: true) { ProgressSmallView(snap: typical) }
                glassTile(small: true) { QuickSmallView() }
            }
            glassTile(small: false) { ProgressMediumView(snap: typical) }
            glassTile(small: false) { QuickMediumView() }
        }
    }

    private var gallery: some View {
        Group {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 16) {
                    tile(small: true) { ProgressSmallView(snap: typical) }
                    tile(small: true) { QuickSmallView() }
                }
                tile(small: false) { ProgressMediumView(snap: typical) }
                tile(small: false) { QuickMediumView() }
                HStack(spacing: 16) {
                    tile(small: true) { ProgressSmallView(snap: over) }
                    tile(small: true) { ProgressSmallView(snap: yesterday) }
                }
                HStack(spacing: 16) {
                    tile(small: true) { ProgressSmallView(snap: nil) }
                    Spacer()
                }
                Text("Čirý vzhled plochy (přibližně)").font(.caption).foregroundStyle(.white.opacity(0.7)).padding(.top, 12)
                HStack(spacing: 16) {
                    glassTile(small: true) { ProgressSmallView(snap: typical) }
                    glassTile(small: true) { QuickSmallView() }
                }
                glassTile(small: false) { QuickMediumView() }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 60)
        }
    }

    private func glassTile<Content: View>(small: Bool, @ViewBuilder _ content: () -> Content) -> some View {
        content()
            .environment(\.forceAccented, true)
            .foregroundStyle(.white)
            .padding(16)
            .frame(width: small ? 170 : 356, height: 170)
            .background {
                // systémové čiré sklo pozadí widgetu (na ploše ho kreslí iOS)
                if #available(iOS 26.0, *) {
                    Color.clear.glassEffect(.clear, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                } else {
                    RoundedRectangle(cornerRadius: 24, style: .continuous).fill(.ultraThinMaterial)
                }
            }
    }

    private func tile<Content: View>(small: Bool, @ViewBuilder _ content: () -> Content) -> some View {
        content()
            .foregroundStyle(.white)
            .padding(16)
            .frame(width: small ? 170 : 356, height: 170)
            .background(WTheme.bg, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}
