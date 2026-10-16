import SwiftUI

enum Theme {
    static let background = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red: 0.12, green: 0.065, blue: 0.105, alpha: 1) : UIColor(red: 1, green: 0.975, blue: 0.99, alpha: 1)
    })
    static let surface = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red: 0.21, green: 0.12, blue: 0.18, alpha: 1) : UIColor(red: 0.99, green: 0.92, blue: 0.96, alpha: 1)
    })
    static let pink = Color(red: 0.94, green: 0.34, blue: 0.64)
    static let rose = Color(red: 0.76, green: 0.20, blue: 0.49)
    static let lavender = Color(red: 0.73, green: 0.43, blue: 0.86)
    static let champagne = Color(red: 1.0, green: 0.82, blue: 0.72)
    static let plum = Color(red: 0.35, green: 0.09, blue: 0.28)
    static let mint = pink // compatibility for existing views
    static let muted = Color(uiColor: .secondaryLabel)
    static let action = LinearGradient(colors: [rose, pink, lavender], startPoint: .leading, endPoint: .trailing)
    static let glamourStroke = LinearGradient(colors: [champagne.opacity(0.75), pink.opacity(0.55), lavender.opacity(0.65)], startPoint: .topLeading, endPoint: .bottomTrailing)
}

extension View {
    func scopeCard() -> some View {
        padding(18)
            .background {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Theme.surface)
                    .overlay {
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .stroke(Theme.glamourStroke, lineWidth: 0.8)
                    }
            }
            .shadow(color: Theme.rose.opacity(0.08), radius: 12, y: 5)
    }
}

struct GlamourBackdrop: View {
    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Theme.background
                RadialGradient(colors: [Theme.pink.opacity(0.13), .clear], center: .topTrailing, startRadius: 10, endRadius: max(220, proxy.size.width * 0.8))
                RadialGradient(colors: [Theme.lavender.opacity(0.10), .clear], center: .bottomLeading, startRadius: 10, endRadius: max(260, proxy.size.height * 0.55))
                Image(systemName: "sparkles").font(.system(size: 17, weight: .light)).foregroundStyle(Theme.champagne.opacity(0.32)).position(x: proxy.size.width * 0.1, y: 74)
                Image(systemName: "sparkle").font(.system(size: 12, weight: .light)).foregroundStyle(Theme.pink.opacity(0.25)).position(x: proxy.size.width * 0.9, y: proxy.size.height * 0.72)
            }
        }.ignoresSafeArea().accessibilityHidden(true).allowsHitTesting(false)
    }
}

struct SparkleField: View {
    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Image(systemName: "sparkle").font(.system(size: 20, weight: .light)).position(x: proxy.size.width * 0.72, y: proxy.size.height * 0.26)
                Image(systemName: "sparkle").font(.system(size: 10, weight: .light)).position(x: proxy.size.width * 0.26, y: proxy.size.height * 0.65)
                Image(systemName: "sparkles").font(.system(size: 8, weight: .light)).position(x: proxy.size.width * 0.82, y: proxy.size.height * 0.76)
            }
        }.foregroundStyle(Theme.champagne.opacity(0.72)).accessibilityHidden(true).allowsHitTesting(false)
    }
}

func timeLabel(_ seconds: Double) -> String {
    let safe = seconds.isFinite ? max(0, Int(seconds)) : 0
    return String(format: "%02d:%02d", safe / 60, safe % 60)
}

struct MetricTile: View {
    let title: String
    let value: String
    var caption: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased()).font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(Theme.muted).tracking(1)
            Text(value).font(.system(.title2, design: .rounded, weight: .semibold)).foregroundStyle(Theme.mint).contentTransition(.numericText())
            if let caption { Text(caption).font(.caption2).foregroundStyle(.secondary) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
