import SwiftUI
import SwiftData
import VoiceScopeCore

struct Exercise: Identifiable {
    let category: String
    let title: String
    let minutes: Int
    let prompt: String
    let cue: String
    var id: String { title }

    static let update = Exercise(category: "Professional", title: "Leadership update", minutes: 5, prompt: "Recommend one decision. Explain the evidence, the trade-off and the next step.", cue: "Lead with the decision. Pause before the next step.")
    static let all = [
        Exercise(category: "Professional", title: "STAR interview", minutes: 3, prompt: "Describe a setback. Walk through the situation, task, action and result.", cue: "Situation → Task → Action → Result"),
        Exercise(category: "Professional", title: "BLUF briefing", minutes: 2, prompt: "Propose a change to your team. Start with the decision, then give supporting facts.", cue: "Put the bottom line up front."),
        Exercise(category: "Professional", title: "SCQA proposal", minutes: 3, prompt: "Describe a project that needs a new direction. Explain the situation, complication, question and answer.", cue: "Situation → Complication → Question → Answer"),
        Exercise(category: "Core skills", title: "What changed?", minutes: 2, prompt: "Share a lesson from your week, why it matters and what comes next.", cue: "What → So what → Now what"),
        Exercise(category: "Core skills", title: "PREP framework", minutes: 2, prompt: "Should teams shorten meetings? State your point, give a reason and example, then restate the point.", cue: "Point → Reason → Example → Point"),
        update,
        Exercise(category: "Professional", title: "Interview story", minutes: 3, prompt: "Describe a difficult decision, what you did and what changed.", cue: "Give one concrete example of the outcome."),
        Exercise(category: "Professional", title: "Explain it simply", minutes: 1, prompt: "Explain a project to someone outside your field.", cue: "Use one analogy and finish in a minute."),
        Exercise(category: "Core skills", title: "Deliberate pauses", minutes: 2, prompt: "Share three lessons from this week. Give an example for each.", cue: "Leave a beat between each lesson and its example."),
        Exercise(category: "Core skills", title: "Fewer fillers", minutes: 2, prompt: "Walk through a habit you want to improve. What is your first step?", cue: "Take a quiet breath when choosing the next word."),
        Exercise(category: "Core skills", title: "Vocal variety", minutes: 2, prompt: "Describe the same event twice, first as a news update and then as a surprise.", cue: "Change which words you emphasize on the second take."),
        Exercise(category: "Social", title: "One-minute story", minutes: 1, prompt: "Tell a friend about a moment that made you light up.", cue: "Set the scene, describe the turning point and finish with how it felt."),
        Exercise(category: "Voice Lab", title: "Pitch flexibility", minutes: 2, prompt: "Say a familiar sentence at a comfortable pitch. Repeat it with a gentle rise and fall.", cue: "Watch the contour and keep changes comfortable."),
        Exercise(category: "Voice Lab", title: "Pitch consistency", minutes: 3, prompt: "Describe your morning in short phrases, resting between phrases.", cue: "Compare your voiced time in range with your personal target.")
    ]
}

struct TodayView: View {
    let model: AppModel
    let start: (Exercise?) -> Void
    @Query(sort: \RecordingSession.createdAt, order: .reverse) private var sessions: [RecordingSession]
    private var weeklyGoal: Int { model.coach.plan.days.count }
    @AppStorage("trainingTrack") private var track = "Professional"

    var body: some View {
        let saved = sessions.filter { $0.recordingState == ProcessingState.complete.rawValue }
        let week = saved.filter { Calendar.current.isDate($0.createdAt, equalTo: Date(), toGranularity: .weekOfYear) }
        let next = model.coach.recommendation(track: track)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("Today").font(.largeTitle.bold())
                    Spacer()
                    Picker("Focus", selection: $track) {
                        ForEach(TrainingLibrary.categories, id: \.self) { Text($0) }
                    }
                }
                HabitPanel(coach: model.coach, reviews: week.filter { $0.reviewCount == 3 }.count,
                           pending: saved.filter { $0.kind == .video && $0.reviewCount < 3 }.count, start: start)
                VStack(alignment: .leading, spacing: 14) {
                    Label("\(next.minutes) MIN  /  TODAY’S FOCUS", systemImage: "waveform")
                        .font(.caption.monospaced().weight(.semibold)).foregroundStyle(Theme.trace)
                    Text(next.title).font(.title.bold())
                    Text(next.prompt).font(.callout).foregroundStyle(.white.opacity(0.88))
                    Button { start(next) } label: {
                        Label("Start practice", systemImage: "arrow.right").font(.headline)
                            .frame(maxWidth: .infinity).padding(.vertical, 13)
                            .foregroundStyle(Theme.navy).background(.white, in: RoundedRectangle(cornerRadius: 12))
                    }
                }.foregroundStyle(.white).padding(21).background(Theme.navy, in: RoundedRectangle(cornerRadius: 20))
                Button { start(nil) } label: {
                    Label("Impromptu practice", systemImage: "shuffle").frame(maxWidth: .infinity)
                }.buttonStyle(.bordered).controlSize(.large)
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("This week").font(.headline)
                        Spacer()
                        Text("\(week.count) of \(weeklyGoal) sessions").font(.subheadline)
                    }
                    ProgressView(value: Double(min(week.count, weeklyGoal)), total: Double(weeklyGoal))
                    Text("\(timeLabel(week.reduce(0) { $0 + $1.duration })) practiced  ·  \(saved.count) sessions all time")
                        .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                }.scopeCard()
                HStack {
                    Text("Recent sessions").font(.headline)
                    Spacer()
                    NavigationLink("Recordings") { RecordingsView(model: model) }
                }
                if saved.isEmpty {
                    Text("Your first recording will appear here for guided review.").foregroundStyle(.secondary)
                }
                ForEach(saved.prefix(3)) { session in
                    NavigationLink { SessionDetailView(model: model, session: session) } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(session.title).font(.headline)
                                Text(session.createdAt.formatted()).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(session.kind == .video ? session.reviewLabel : timeLabel(session.duration)).font(.caption).foregroundStyle(Theme.accent)
                            Image(systemName: "chevron.right").font(.caption)
                        }.scopeCard()
                    }.buttonStyle(.plain)
                }
            }.padding(20)
        }.background(Theme.background).navigationTitle("Voicifier").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink { SettingsView(model: model) } label: { Label("Settings", systemImage: "person.crop.circle") }
            }
        }
    }
}

struct TrainingLibrary: View {
    static let categories = ["Professional", "Core skills", "Social", "Voice Lab"]
    let model: AppModel
    let start: (Exercise?) -> Void
    @State private var editGoal = false
    var body: some View {
        List {
            ForEach(Self.categories, id: \.self) { category in
                Section(category) {
                    if category == "Voice Lab" {
                        Text("Explore your voice, including gender-affirming practice, with your own comfortable targets. Stop if you feel discomfort.").font(.callout)
                        Button("Edit pitch target · \(Int(model.goal.minimumHz))–\(Int(model.goal.maximumHz)) Hz") { editGoal = true }
                    }
                    ForEach(Exercise.all.filter { $0.category == category }) { exercise in
                        Button { start(exercise) } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(exercise.title).font(.headline).foregroundStyle(.primary)
                                    Spacer()
                                    Text("\(exercise.minutes) min").font(.caption).foregroundStyle(Theme.accent)
                                }
                                Text(exercise.cue).font(.subheadline).foregroundStyle(.secondary)
                            }.padding(.vertical, 6)
                        }.buttonStyle(.plain)
                    }
                }
            }
        }.navigationTitle("Library")
        .sheet(isPresented: $editGoal) { GoalEditor(model: model) }
    }
}

// Counts separated energy peaks. This is a relative rhythm cue, not word recognition.
struct DeliveryRhythm {
    let burstsPerMinute: Int?
    let quietSeconds: Double

    init(_ samples: [PitchSample]) {
        let end = samples.last?.time ?? 0
        let recent = samples.suffix(400)
        var quiet = 0.0
        var peaks = 0
        var lastPeak = -1.0
        var floor = -50.0
        var previous = -1.0
        var start = recent.first?.time ?? end
        for frame in recent {
            if frame.time - previous > 0.05 {
                quiet = 0
                peaks = 0
                start = frame.time
                floor = -50
            }
            previous = frame.time
            quiet = frame.levelDBFS < -50 ? quiet + frame.duration : 0
            floor = max(-50, min(floor, frame.levelDBFS))
            if frame.isAccepted && frame.levelDBFS > floor + 6 && frame.time - lastPeak >= 0.13 {
                peaks += 1
                lastPeak = frame.time
                floor = frame.levelDBFS
            }
        }
        quietSeconds = quiet
        burstsPerMinute = end - start >= 4 ? Int((Double(peaks) * 60 / (end - start)).rounded()) : nil
    }
}
