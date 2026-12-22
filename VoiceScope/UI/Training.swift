import SwiftUI
import SwiftData
import VoiceScopeCore

struct Exercise: Identifiable {
    let category: String
    let title: String
    let minutes: Int
    let prompt: String
    let cue: String
    struct Framework {
        let method: String
        let goal: String
    }
    var framework: Framework? = nil
    var id: String { title }

    static let update = Exercise(category: "Professional", title: "Leadership update", minutes: 5, prompt: "What decision should your team make next?", cue: "Lead with the decision. Pause before the next step.")
    static let all = [
        Exercise(category: "Professional", title: "STAR interview", minutes: 3, prompt: "Describe a setback you overcame.", cue: "Situation → Task → Action → Result",
                 framework: Framework(method: "Describe the situation, your task, the action you took and the result.", goal: "Show an interviewer how your actions made a difference.")),
        Exercise(category: "Professional", title: "BLUF briefing", minutes: 2, prompt: "What change would you propose to your team?", cue: "Put the bottom line up front.",
                 framework: Framework(method: "Put the bottom line up front, then give your strongest reason.", goal: "Help a busy listener decide quickly.")),
        Exercise(category: "Professional", title: "SCQA proposal", minutes: 3, prompt: "Describe a project that needs a new direction.", cue: "Situation → Complication → Question → Answer",
                 framework: Framework(method: "Set the scene, explain the complication, pose the key question and answer it.", goal: "Show why your proposal solves the problem.")),
        Exercise(category: "Core skills", title: "What changed?", minutes: 2, prompt: "What did you learn this week?", cue: "What → So what → Now what",
                 framework: Framework(method: "Explain what happened, why it matters and what you’ll do next.", goal: "Turn a lesson into a concrete next step.")),
        Exercise(category: "Core skills", title: "PREP framework", minutes: 2, prompt: "Should teams shorten meetings?", cue: "Point → Reason → Example → Point",
                 framework: Framework(method: "State your point, give a reason and an example, then restate your point.", goal: "Make a persuasive case your listener can remember.")),
        update,
        Exercise(category: "Professional", title: "Interview story", minutes: 3, prompt: "Describe a difficult decision you made.", cue: "Give one concrete example of the outcome."),
        Exercise(category: "Professional", title: "Explain it simply", minutes: 1, prompt: "Explain a project to someone outside your field.", cue: "Use one analogy and finish in a minute."),
        Exercise(category: "Core skills", title: "Deliberate pauses", minutes: 2, prompt: "Share three lessons from this week.", cue: "Leave a beat between each lesson and its example."),
        Exercise(category: "Core skills", title: "Fewer fillers", minutes: 2, prompt: "What habit are you working on?", cue: "Take a quiet breath when choosing the next word."),
        Exercise(category: "Core skills", title: "Vocal variety", minutes: 2, prompt: "Tell the same story twice with different emotions.", cue: "Change which words you emphasize on the second take."),
        Exercise(category: "Social", title: "One-minute story", minutes: 1, prompt: "What made you light up recently?", cue: "Set the scene, describe the turning point and finish with how it felt."),
        Exercise(category: "Voice Lab", title: "Pitch flexibility", minutes: 2, prompt: "Repeat a familiar sentence with a gentle rise and fall.", cue: "Watch the contour and keep changes comfortable."),
        Exercise(category: "Voice Lab", title: "Pitch consistency", minutes: 3, prompt: "Describe your morning in short phrases.", cue: "Compare your voiced time in range with your personal target.")
    ]
}

struct TodayView: View {
    let model: AppModel
    @Binding var selection: Exercise?
    @State private var impromptu = false
    @State private var editGoal = false
    @State private var reviewing: RecordingSession?
    @State private var topic: PracticeTopicResult?
    @State private var choosingTopic = false
    @State private var chosenTopic: PracticeTopicResult?
    @State private var request = UUID()
    @State private var previousTopic = ""
    let start: (Exercise?, PracticeTopicResult) -> Void

    private func shuffle() {
        chosenTopic = nil
        if let topic { previousTopic = topic.prompt }
        topic = nil
        request = UUID()
        impromptu = true
    }
    @Query(sort: \RecordingSession.createdAt, order: .reverse) private var sessions: [RecordingSession]
    private var weeklyGoal: Int { model.coach.plan.days.count }
    @AppStorage("trainingTrack") private var track = "Professional"

    var body: some View {
        let saved = sessions.filter { $0.recordingState == ProcessingState.complete.rawValue }
        let recent = saved.filter { $0.archivedAt == nil }
        let week = saved.filter { Calendar.current.isDate($0.createdAt, equalTo: Date(), toGranularity: .weekOfYear) }
        let next = selection ?? model.coach.recommendation(track: track)
        let shown = chosenTopic ?? (impromptu ? topic : PracticeTopicResult(prompt: next.prompt, source: next.title))
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("Home").font(.largeTitle.bold())
                    Spacer()
                    Picker("Focus", selection: Binding(get: { track }, set: { track = $0; selection = nil; impromptu = false; chosenTopic = nil })) {
                        ForEach(TrainingLibrary.categories, id: \.self) { Text($0) }
                    }
                }
                HabitPanel(coach: model.coach, reviews: week.filter { $0.isReviewed }.count,
                           pending: saved.filter { $0.needsReview }.count) { drill in
                    impromptu = false
                    chosenTopic = nil
                    selection = drill
                }
                VStack(alignment: .leading, spacing: 14) {
                    Text("CHOOSE A DRILL").font(.caption.bold()).foregroundStyle(Theme.trace)
                    Menu {
                        Button("Suggested drill") { selection = nil; impromptu = false; chosenTopic = nil }
                        Button("Impromptu practice") { selection = nil; shuffle() }
                        ForEach(TrainingLibrary.categories, id: \.self) { category in
                            Section(category) {
                                ForEach(Exercise.all.filter { $0.category == category }) { drill in
                                    Button(drill.title) { selection = drill; impromptu = false; track = category; chosenTopic = nil }
                                }
                            }
                        }
                    } label: {
                        HStack {
                            Text(impromptu ? "Impromptu practice" : next.title).font(.title2.bold())
                            Spacer()
                            Image(systemName: "chevron.up.chevron.down")
                        }.contentShape(Rectangle())
                    }.accessibilityHint("Choose a drill")
                    if !impromptu, let framework = next.framework {
                        Text(framework.method).font(.subheadline)
                    }
                    HStack {
                        Text("YOUR TOPIC").font(.caption.bold())
                        Spacer()
                        Button { choosingTopic = true } label: {
                            Label("Choose topic", systemImage: "pencil").font(.subheadline.bold())
                        }
                    }.foregroundStyle(Theme.trace)
                    if let shown {
                        Text(shown.prompt).font(.headline).fixedSize(horizontal: false, vertical: true)
                    } else {
                        ProgressView("Choosing a topic…").tint(.white)
                    }
                    if let chosenTopic {
                        HStack {
                            Text(chosenTopic.source).font(.caption)
                            Spacer()
                            Button("Reset") { self.chosenTopic = nil }
                        }.foregroundStyle(Theme.trace)
                    } else if impromptu {
                        HStack {
                            Text(topic?.source ?? "").font(.caption)
                            Spacer()
                            Button("New topic") { shuffle() }.disabled(topic == nil)
                        }.foregroundStyle(Theme.trace)
                    }
                    Divider().overlay(.white.opacity(0.35))
                    Text("YOUR GOALS").font(.caption.bold()).foregroundStyle(Theme.trace)
                    if let primary = model.coach.plan.primaryGoal {
                        Label("Primary · \(primary)", systemImage: "star.fill").font(.subheadline.bold())
                    }
                    Text((Array(model.coach.plan.goals.dropFirst()) + model.actionGoals + (impromptu ? ["Speak freely for a minute"] : [next.framework?.goal ?? next.cue])).joined(separator: " · ")).font(.subheadline)
                    Button { editGoal = true } label: {
                        Label("\(Int(model.goal.minimumHz))–\(Int(model.goal.maximumHz)) Hz · \(Int((model.goal.consistencyGoal*100).rounded()))% in range", systemImage: "target")
                    }.foregroundStyle(Theme.trace)
                    Button { if let shown { start(impromptu ? nil : next, shown) } } label: {
                        Label("Start practice", systemImage: "arrow.right").font(.headline)
                            .frame(maxWidth: .infinity).padding(.vertical, 13)
                            .foregroundStyle(Theme.navy).background(.white, in: RoundedRectangle(cornerRadius: 12))
                    }.disabled(shown == nil)
                }.foregroundStyle(.white).padding(21).background(Theme.navy, in: RoundedRectangle(cornerRadius: 20))
                if let pending = saved.first(where: { $0.needsReview }) {
                    VStack(alignment: .leading) {
                        Button { reviewing = pending } label: {
                            Label("Resume review · \(pending.title)", systemImage: "play.circle.fill")
                        }
                        Text(pending.createdAt.formatted()).font(.caption).foregroundStyle(.secondary)
                        ReviewSchedule(model: model, video: pending)
                    }.scopeCard()
                }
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
                ForEach(recent.prefix(3)) { session in
                    Button { reviewing = session } label: {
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
        .task(id: impromptu ? request : nil) {
            guard impromptu, topic == nil else { return }
            let token = request
            let previous = previousTopic.isEmpty ? model.prompt : previousTopic
            let result = await model.practiceTopic(avoiding: previous)
            guard !Task.isCancelled, impromptu, request == token else { return }
            topic = result
        }
        .onChange(of: saved.first?.id) { _, _ in
            chosenTopic = nil
            if impromptu { shuffle() }
        }
        .sheet(isPresented: $choosingTopic) {
            TopicPicker(model: model, previous: shown?.prompt ?? "") { chosenTopic = $0 }
        }
        .sheet(isPresented: $editGoal) { GoalEditor(model: model) }
        .fullScreenCover(item: $reviewing) { session in
            NavigationStack { ConversationSummary(model: model, session: session) { reviewing = nil } }
        }
    }
}

private struct TopicPicker: View {
    let model: AppModel
    let previous: String
    let choose: (PracticeTopicResult) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var typedPrompt = ""
    @State private var topicIdea = ""

    private func select(_ result: PracticeTopicResult) {
        choose(result)
        dismiss()
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        GenerateTopicView(model: model, previous: previous, idea: $topicIdea, select: select)
                    } label: {
                        Label("Generate a topic with Apple Intelligence", systemImage: "sparkles")
                    }
                    NavigationLink {
                        Form {
                            TopicInput(text: $typedPrompt, title: "Your prompt", example: "What made you smile today?")
                            Button("Next") {
                                guard let prompt = PracticeTopicService.shortIdea(typedPrompt) else { return }
                                select(PracticeTopicResult(prompt: prompt, source: "Your topic"))
                            }.disabled(PracticeTopicService.shortIdea(typedPrompt) == nil)
                        }.navigationTitle("Type my own prompt")
                    } label: {
                        Label("Type my own prompt", systemImage: "square.and.pencil")
                    }
                }
                Section("Pick a topic") {
                    ForEach(PracticeTopicService.openers, id: \.self) { prompt in
                        Button(prompt) { select(PracticeTopicResult(prompt: prompt, source: "Selected topic")) }
                    }
                }
            }
            .navigationTitle("Choose topic").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

private struct TopicInput: View {
    @Binding var text: String
    let title: String
    let example: String
    @FocusState private var focused: Bool

    var body: some View {
        Section {
            TextField(example, text: $text, axis: .vertical)
                .lineLimit(2...4)
                .focused($focused)
                .onAppear { focused = true }
        } header: {
            Text(title)
        } footer: {
            Text("One topic, up to 12 words and 90 characters.")
        }
    }
}

private struct GenerateTopicView: View {
    let model: AppModel
    let previous: String
    @Binding var idea: String
    let select: (PracticeTopicResult) -> Void
    @State private var generating = false
    @State private var suggestion: PracticeTopicResult?

    var body: some View {
        Form {
            TopicInput(text: $idea, title: "What would you like to talk about?", example: "My first team meeting")
                .disabled(generating)
                .onChange(of: idea) { suggestion = nil }
            if generating {
                ProgressView("Asking Apple Intelligence…")
            } else {
                Button(suggestion == nil ? "Generate topic" : "Try again") { generating = true }
                    .disabled(PracticeTopicService.shortIdea(idea) == nil)
                if let suggestion {
                    if suggestion.prompt == PracticeTopicService.shortIdea(idea) {
                        Text("No matching question available. Try a more specific topic or go back to type your own prompt.")
                    } else {
                        Section("Suggested question") {
                            Text(suggestion.prompt).font(.headline)
                            Button("Next") { select(suggestion) }
                        }
                    }
                }
            }
        }
        .navigationTitle("Apple Intelligence")
        .task(id: generating) {
            guard generating, let clean = PracticeTopicService.shortIdea(idea) else { return }
            let result = await model.practiceTopic(avoiding: suggestion?.prompt ?? previous, idea: clean)
            guard !Task.isCancelled else { return }
            suggestion = result
            generating = false
        }
    }
}

enum TrainingLibrary {
    static let categories = ["Professional", "Core skills", "Social", "Voice Lab"]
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
