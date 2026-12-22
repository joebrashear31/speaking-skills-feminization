import SwiftUI

enum Theme {
    static let background = Color(uiColor: .systemGroupedBackground)
    static let surface = Color(uiColor: .secondarySystemGroupedBackground)
    static let navy = Color(red: 0.06, green: 0.12, blue: 0.23)
    static let action = Color(red: 0.11, green: 0.33, blue: 0.86)
    static let trace = Color(red: 0.46, green: 0.81, blue: 1)
    static let accent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red: 0.48, green: 0.72, blue: 1, alpha: 1) :
            UIColor(red: 0.11, green: 0.33, blue: 0.86, alpha: 1)
    })
    static let muted = Color.secondary
}

extension View {
    func scopeCard() -> some View {
        padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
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
            Text(value).font(.system(.title2, design: .rounded, weight: .semibold)).foregroundStyle(Theme.accent).contentTransition(.numericText())
            if let caption { Text(caption).font(.caption2).foregroundStyle(.secondary) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
