import SwiftUI
import VoiceScopeCore

struct PitchGraph: View {
    let samples: [PitchSample]
    let goal: PracticeGoal
    let endTime: Double
    var window: Double = 10
    var cursor: Double? = nil
    var onSeek: ((Double) -> Void)? = nil
    var graphHeight: CGFloat = 145
    private var start: Double { max(0, endTime - window) }
    private var span: Double { max(1, min(window, max(window == 10 ? 10 : 1, endTime))) }
    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { geometry in
              Canvas { context, size in
                let left: CGFloat = 35
                let width = max(1, size.width - left)
                let graphStart = start, graphSpan = span
                func x(_ time: Double) -> CGFloat { left + CGFloat((time - graphStart) / graphSpan) * width }
                func y(_ hz: Double) -> CGFloat { 7 + (size.height - 14) * (1 - CGFloat(log(max(60, min(600, hz)) / 60) / log(10))) }
                let top = y(goal.maximumHz), bottom = y(goal.minimumHz)
                context.fill(Path(CGRect(x: left, y: top, width: width, height: bottom - top)), with: .color(Theme.accent.opacity(0.12)))
                let ticks: [Double] = [60, 100, 200, 400, 600]
                for hz in ticks {
                    var grid = Path(); grid.move(to: CGPoint(x: left, y: y(hz))); grid.addLine(to: CGPoint(x: size.width, y: y(hz)))
                    context.stroke(grid, with: .color(.secondary.opacity(0.2)), lineWidth: 1)
                    context.draw(Text("\(Int(hz))").font(.system(size: 9, design: .monospaced)).foregroundColor(Theme.muted), at: CGPoint(x: 13, y: y(hz)))
                }
                for hz in [goal.minimumHz, goal.maximumHz] {
                    var line = Path(); line.move(to: CGPoint(x: left, y: y(hz))); line.addLine(to: CGPoint(x: size.width, y: y(hz)))
                    context.stroke(line, with: .color(Theme.accent.opacity(0.45)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
                var path = Path()
                var previous: PitchSample?
                for sample in samples where sample.time >= start && sample.time <= start + span {
                    guard sample.isAccepted, let hz = sample.hertz else { previous = nil; continue }
                    let point = CGPoint(x: x(sample.time), y: y(hz))
                    if let p = previous, sample.time - p.time <= max(p.duration * 1.6, 0.035) { path.addLine(to: point) }
                    else { path.move(to: point) }
                    previous = sample
                }
                context.stroke(path, with: .color(Theme.accent), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                if let cursor {
                    var line = Path(); line.move(to: CGPoint(x: x(cursor), y: 0)); line.addLine(to: CGPoint(x: x(cursor), y: size.height))
                    context.stroke(line, with: .color(.primary), lineWidth: 1)
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                guard let onSeek else { return }
                onSeek(start + max(0, min(1, (value.location.x - 35) / max(1, geometry.size.width - 35))) * span)
            })
            }.frame(height: graphHeight)
            HStack {
                Text("Hz · logarithmic"); Spacer()
                Text(cursor.map(timeLabel) ?? "last \(Int(window)) seconds")
            }.font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.muted)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pitch graph. Target \(Int(goal.minimumHz)) to \(Int(goal.maximumHz)) hertz. Gaps indicate unvoiced or unavailable data.")
    }
}
