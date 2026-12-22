import SwiftUI
import SwiftData
import VoiceScopeCore

enum ReviewFilter: String, CaseIterable {
    case all = "All recordings", unfinished = "Unfinished videos", reviewed = "Reviewed"
    case scheduled = "Scheduled", videos = "Videos", audio = "Audio", archived = "Archived"

    func includes(_ session: RecordingSession, now: Date) -> Bool {
        if self == .archived { return session.archivedAt != nil }
        guard session.archivedAt == nil else { return false }
        switch self {
        case .all: return true
        case .unfinished: return session.needsReview
        case .reviewed: return session.isReviewable && session.isReviewed
        case .scheduled: return session.needsReview && (session.reminderDate ?? .distantPast) > now
        case .videos: return session.kind == .video
        case .audio: return session.kind == .audio
        case .archived: return false
        }
    }
}

enum ReviewSort: String, CaseIterable {
    case newest = "Newest first", oldest = "Oldest first", longest = "Longest first", title = "Title"

    func precedes(_ a: RecordingSession, _ b: RecordingSession) -> Bool {
        switch self {
        case .newest: a.createdAt > b.createdAt
        case .oldest: a.createdAt < b.createdAt
        case .longest: a.duration > b.duration
        case .title: a.title.localizedStandardCompare(b.title) == .orderedAscending
        }
    }
}

struct RecordingsView: View {
    let model: AppModel
    @Query private var sessions: [RecordingSession]
    @State private var filter = ReviewFilter.all
    @State private var sort = ReviewSort.newest
    @State private var selected = Set<UUID>()
    @State private var selecting = false
    @State private var opened: RecordingSession?
    @State private var deleting = [RecordingSession]()
    @State private var busy = false

    var body: some View {
        TimelineView(.everyMinute) { tick in
            let visible = sessions.filter { filter.includes($0, now: tick.date) }.sorted(by: sort.precedes)
            let targets = visible.filter { selected.contains($0.id) }
            VStack(spacing: 0) {
                HStack {
                    Menu {
                        Picker("Filter", selection: $filter) {
                            ForEach(ReviewFilter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                    } label: { Label(filter.rawValue, systemImage: "line.3.horizontal.decrease.circle") }
                    Spacer()
                    Menu {
                        Picker("Sort by", selection: $sort) {
                            ForEach(ReviewSort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                    } label: { Label("Sort", systemImage: "arrow.up.arrow.down") }
                }.font(.subheadline).padding(.horizontal).frame(minHeight: 44)
                if visible.isEmpty {
                    ContentUnavailableView(sessions.isEmpty ? "Your practice starts here" : "No matching recordings",
                                           systemImage: "waveform.path",
                                           description: Text(sessions.isEmpty ? "Start a session on Home." : "Try another filter."))
                } else {
                    List(visible) { session in
                        row(session, now: tick.date)
                            .listRowBackground(Theme.surface)
                            .swipeActions(allowsFullSwipe: false) {
                                if !selecting {
                                    Button("Delete", role: .destructive) { deleting = [session] }
                                    Button(session.archivedAt == nil ? "Archive" : "Restore") { archive([session]) }
                                        .tint(Theme.accent)
                                }
                            }
                    }.scrollContentBackground(.hidden)
                }
                if selecting {
                    bulkActions(visible, targets: targets)
                }
            }
        }
        .background(Theme.background).navigationTitle("Review")
        .toolbar {
            Button(selecting ? "Done" : "Select") {
                selected.removeAll()
                selecting.toggle()
            }.disabled(sessions.isEmpty || busy)
        }
        .disabled(busy)
        .onChange(of: filter) { selected.removeAll() }
        .fullScreenCover(item: $opened) { session in
            NavigationStack {
                if session.recordingState == ProcessingState.complete.rawValue {
                    ConversationSummary(model: model, session: session) { opened = nil }
                } else {
                    SessionDetailView(model: model, session: session, finishFlow: { opened = nil })
                }
            }
        }
        .confirmationDialog("Permanently delete \(deleting.count) recording(s) and all their files?",
                            isPresented: Binding(get: { !deleting.isEmpty }, set: { if !$0 { deleting = [] } }),
                            titleVisibility: .visible, presenting: deleting) { records in
            Button("Delete permanently", role: .destructive) {
                busy = true
                endSelection()
                Task {
                    for session in records where session.modelContext != nil { await model.delete(session) }
                    busy = false
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func row(_ session: RecordingSession, now: Date) -> some View {
        HStack(spacing: 10) {
            if !selecting && session.isReviewable {
                Button { mark([session], reviewed: !session.isReviewed) } label: {
                    Image(systemName: session.isReviewed ? "checkmark.circle.fill" : "circle")
                        .font(.title2).frame(width: 44, height: 48).contentShape(Rectangle())
                }.buttonStyle(.borderless)
                    .accessibilityLabel(session.isReviewed ? "Mark \(session.title) unreviewed" : "Mark \(session.title) reviewed")
            }
            Button {
                if selecting {
                    if !selected.insert(session.id).inserted { selected.remove(session.id) }
                } else { opened = session }
            } label: {
                HStack {
                    if selecting {
                        Image(systemName: selected.contains(session.id) ? "checkmark.square.fill" : "square")
                            .font(.title2).foregroundStyle(Theme.accent).frame(width: 44)
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        Label(session.title, systemImage: session.kind == .video ? "video" : "waveform").font(.headline)
                        if session.isReviewable {
                            Text(session.reviewLabel).font(.caption.bold()).foregroundStyle(Theme.accent)
                        }
                        if session.needsReview, let date = session.reminderDate, date > now {
                            Label(date.formatted(date: .abbreviated, time: .shortened), systemImage: "bell").font(.caption)
                        }
                        Text(session.createdAt.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                        HStack {
                            Text(timeLabel(session.duration))
                            if let median = session.metrics?.medianHz { Text("\(Int(median.rounded())) Hz median") }
                            if let occupancy = session.metrics?.targetOccupancy { Text("\(Int((occupancy * 100).rounded()))% in target") }
                        }.font(.caption2.monospacedDigit())
                        if session.recordingState != ProcessingState.complete.rawValue {
                            Text(session.recordingState.capitalized).font(.caption).foregroundStyle(.orange)
                        } else if session.recoverableError != nil {
                            Label("Needs attention", systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
                        }
                    }
                    Spacer()
                    if !selecting { Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary) }
                }.padding(.vertical, 6).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityAddTraits(selecting && selected.contains(session.id) ? .isSelected : [])
        }
    }

    private func bulkActions(_ visible: [RecordingSession], targets: [RecordingSession]) -> some View {
        let videos = targets.filter { $0.isReviewable }
        let allSelected = targets.count == visible.count && !visible.isEmpty
        return HStack {
            Button(allSelected ? "Deselect all" : "Select all") {
                selected = allSelected ? [] : Set(visible.map(\.id))
            }.disabled(visible.isEmpty)
            Spacer()
            Text("\(targets.count) selected").font(.caption)
            Spacer()
            Menu("Actions") {
                Button("Mark reviewed", systemImage: "checkmark.circle") { mark(videos, reviewed: true) }
                    .disabled(!videos.contains { !$0.isReviewed })
                Button("Mark unreviewed", systemImage: "circle") { mark(videos, reviewed: false) }
                    .disabled(!videos.contains { $0.isReviewed })
                Button(filter == .archived ? "Restore" : "Archive", systemImage: "archivebox") { archive(targets) }
                Button("Delete", systemImage: "trash", role: .destructive) { deleting = targets }
            }.disabled(targets.isEmpty)
        }.padding().background(.bar)
    }

    private func endSelection() {
        selected.removeAll()
        selecting = false
    }

    private func mark(_ records: [RecordingSession], reviewed: Bool) {
        update(records) { $0.setReviewed(reviewed) }
    }

    private func archive(_ records: [RecordingSession]) {
        update(records) { $0.setArchived(filter != .archived) }
    }

    private func update(_ records: [RecordingSession], change: (RecordingSession) -> Void) {
        let previous = records.map { ($0, $0.completedPasses, $0.quickReviewed, $0.archivedAt, $0.reminderDate) }
        records.forEach(change)
        do {
            try model.context.save()
            for session in records where !session.needsReview { VideoAlert.cancel(session.id) }
            endSelection()
        } catch {
            for (record, passes, quick, archived, reminder) in previous {
                record.completedPasses = passes
                record.quickReviewed = quick
                record.archivedAt = archived
                record.reminderDate = reminder
            }
            model.error = error.localizedDescription
        }
    }
}
