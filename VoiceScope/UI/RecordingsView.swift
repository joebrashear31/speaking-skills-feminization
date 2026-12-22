import SwiftUI
import SwiftData
import VoiceScopeCore

struct RecordingsView: View {
    let model: AppModel
    @Query(sort: \RecordingSession.createdAt, order: .reverse) private var sessions: [RecordingSession]
    @State private var unfinished = false
    @State private var deleteCandidate: RecordingSession?
    var body: some View {
        Group {
            if sessions.isEmpty {
                ContentUnavailableView("Your practice starts here", systemImage: "waveform.path", description: Text("Start a session on Home. Your voice, video, and pitch trace will be saved on this iPhone."))
            } else {
                List {
                    Toggle("Unfinished videos only", isOn: $unfinished)
                    ForEach(sessions.filter { !unfinished || ($0.kind == .video && $0.reviewCount < 3 && $0.recordingState == "complete") }) { session in
                        NavigationLink {
                            SessionDetailView(model: model, session: session)
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: session.kind == .video ? "video" : "waveform")
                                    .font(.title3).foregroundStyle(Theme.accent).frame(width: 48, height: 52)
                                    .background(Theme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(session.title).font(.headline)
                                    if session.kind == .video && session.recordingState == ProcessingState.complete.rawValue {
                                        Label(session.reviewLabel, systemImage: session.reviewCount == 3 ? "checkmark.circle.fill" : "circle")
                                            .font(.caption.weight(.medium))
                                    }
                                    Text(session.createdAt.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                                    HStack(spacing: 10) {
                                        Text(timeLabel(session.duration))
                                        if let median = session.metrics?.medianHz { Text("\(Int(median.rounded())) Hz median") }
                                        if let occupancy = session.metrics?.targetOccupancy { Text("\(Int((occupancy * 100).rounded()))% in target") }
                                    }.font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.accent)
                                    if session.recordingState != ProcessingState.complete.rawValue {
                                        Text(session.recordingState.capitalized).font(.caption2).foregroundStyle(.orange)
                                    } else if session.recoverableError != nil {
                                        Label("Needs attention", systemImage: "exclamationmark.triangle").font(.caption2).foregroundStyle(.orange)
                                    }
                                }
                            }.padding(.vertical, 6)
                        }
                        .listRowBackground(Theme.surface)
                        .swipeActions {
                            Button("Delete", role: .destructive) { deleteCandidate = session }
                        }
                    }
                }.scrollContentBackground(.hidden)
            }
        }
        .background(Theme.background).navigationTitle("Review")
        .confirmationDialog("Delete this session and all its files?", isPresented: Binding(get: { deleteCandidate != nil }, set: { if !$0 { deleteCandidate = nil } }), titleVisibility: .visible) {
            Button("Delete session", role: .destructive) { if let session = deleteCandidate { Task { await model.delete(session) } }; deleteCandidate = nil }
        }
    }
}
