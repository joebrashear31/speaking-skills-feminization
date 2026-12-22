import SwiftUI
import SwiftData
import Charts
import VoiceScopeCore

struct ProgressViewScreen: View {
    let model: AppModel
    @Query(sort: \RecordingSession.createdAt) private var sessions: [RecordingSession]
    @State private var days = 0
    @State private var exercise = "All"
    @State private var condition = "All"
    @State private var microphone = "All"
    @State private var firstID: UUID?
    @State private var secondID: UUID?
    private var filtered: [RecordingSession] {
        let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? Date()
        return sessions.filter { (days == 0 || $0.createdAt >= cutoff) && $0.recordingState == ProcessingState.complete.rawValue && (exercise == "All" || $0.exercise == exercise || (exercise == "Reading prompt" && $0.exercise == $0.promptText)) && (condition == "All" || $0.kindRaw == condition) && (microphone == "All" || $0.recordingCondition == microphone) }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Picker("Period", selection: $days) {
                    Text("7 days").tag(7)
                    Text("30 days").tag(30)
                    Text("All time").tag(0)
                }.pickerStyle(.segmented)
                Text("Compare similar exercises and your own targets.").font(.subheadline).foregroundStyle(.secondary)
                HStack {
                    Picker("Exercise", selection: $exercise) {
                        Text("All exercises").tag("All")
                        Text("Reading prompt").tag("Reading prompt")
                        Text("Free speech").tag("Free speech")
                        ForEach(Exercise.all) { Text($0.title).tag($0.title) }
                    }
                    Picker("Conditions", selection: $condition) {
                        Text("All recordings").tag("All")
                        Text("Audio").tag("audio")
                        Text("Video").tag("video")
                    }
                }
                Picker("Microphone", selection: $microphone) {
                    Text("All microphones").tag("All")
                    ForEach(Array(Set(sessions.map(\.recordingCondition))).sorted(), id: \.self) { Text($0).tag($0) }
                }
                if filtered.isEmpty {
                    ContentUnavailableView("A little practice, over time", systemImage: "chart.xyaxis.line", description: Text("Your recorded sessions will appear here. No sample data is shown."))
                } else {
                    if filtered.contains(where: { $0.report?.communicationMetrics != nil }) {
                        communicationChart("Speaking rate · words/min") { $0.report?.communicationMetrics?.wordsPerMinute }
                        communicationChart("Possible fillers · per recorded minute") { $0.fillersPerMinute }
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Median pitch · Hz").font(.headline)
                        Chart(filtered) { session in
                            if let median = session.metrics?.medianHz {
                                PointMark(x: .value("Date", session.createdAt), y: .value("Median Hz", median)).foregroundStyle(Theme.accent)
                            }
                        }.frame(height: 180).chartYScale(domain: 60...600)
                        Text("Sessions with insufficient accepted voiced data are excluded.").font(.caption2).foregroundStyle(Theme.muted)
                    }.scopeCard()
                    VStack(alignment: .leading, spacing: 12) {
                        Text("In-target percentage").font(.headline)
                        Chart(filtered) { session in
                            if let value = session.metrics?.targetOccupancy {
                                PointMark(x: .value("Date", session.createdAt), y: .value("In target %", value * 100)).foregroundStyle(Theme.accent)
                            }
                        }.frame(height: 160).chartYScale(domain: 0...100)
                        Text("Each session uses its recorded target range. Compare ranges and coverage before interpreting changes.").font(.caption2).foregroundStyle(Theme.muted)
                    }.scopeCard()
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Compare two sessions").font(.headline)
                        comparisonPicker("First session", selection: $firstID)
                        comparisonPicker("Second session", selection: $secondID)
                        if let a = filtered.first(where: { $0.id == firstID }), let b = filtered.first(where: { $0.id == secondID }) {
                            Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 10) {
                                GridRow { Text("Metric"); Text("First"); Text("Second") }.font(.caption.bold())
                                comparisonRow("Words/min", number(a.report?.communicationMetrics?.wordsPerMinute), number(b.report?.communicationMetrics?.wordsPerMinute))
                                comparisonRow("Fillers/min", number(a.fillersPerMinute), number(b.fillersPerMinute))
                                comparisonRow("Target", "\(Int(a.goal.minimumHz))–\(Int(a.goal.maximumHz))", "\(Int(b.goal.minimumHz))–\(Int(b.goal.maximumHz))")
                                comparisonRow("Median Hz", a.metrics?.medianHz.map { String(Int($0.rounded())) } ?? "—", b.metrics?.medianHz.map { String(Int($0.rounded())) } ?? "—")
                                comparisonRow("In target", percentage(a.metrics?.targetOccupancy), percentage(b.metrics?.targetOccupancy))
                                comparisonRow("Coverage", percentage(a.metrics?.voicedCoverage), percentage(b.metrics?.voicedCoverage))
                                comparisonRow("Duration", timeLabel(a.duration), timeLabel(b.duration))
                            }.font(.caption)
                        }
                    }.scopeCard()
                }
            }.padding(20)
        }.background(Theme.background).navigationTitle("Progress")
        .toolbar { NavigationLink("Recordings") { RecordingsView(model: model) } }
    }
    private func number(_ value: Double?) -> String {
        value?.formatted(.number.precision(.fractionLength(0...1))) ?? "—"
    }
    private func communicationChart(_ title: String, metric: @escaping (RecordingSession) -> Double?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            Chart(filtered) { session in
                if let value = metric(session) {
                    PointMark(x: .value("Date", session.createdAt), y: .value(title, value)).foregroundStyle(Theme.accent)
                }
            }.frame(height: 130)
            Text("Estimated from available transcripts.").font(.caption).foregroundStyle(.secondary)
        }.scopeCard()
    }
    private func percentage(_ value: Double?) -> String { value.map { "\(Int(($0 * 100).rounded()))%" } ?? "—" }
    private func comparisonRow(_ title: String, _ a: String, _ b: String) -> some View {
        GridRow { Text(title).foregroundStyle(.secondary); Text(a); Text(b) }
    }
    private func comparisonPicker(_ title: String, selection: Binding<UUID?>) -> some View {
        Picker(title, selection: selection) {
            Text("Choose a session").tag(nil as UUID?)
            ForEach(filtered) { session in Text("\(session.title) · \(session.createdAt.formatted(date: .abbreviated, time: .shortened))").tag(Optional(session.id)) }
        }
    }
}

private extension RecordingSession {
    var fillersPerMinute: Double? {
        guard duration > 0, let count = report?.communicationMetrics?.fillerCount else { return nil }
        return Double(count) * 60 / duration
    }
}
