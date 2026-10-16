import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel
    @State private var showGoal = false
    @State private var confirmDelete = false
    var body: some View {
        Form {
            Section("Your practice") {
                Button { showGoal = true } label: {
                    LabeledContent("Target range", value: "\(Int(model.goal.minimumHz))–\(Int(model.goal.maximumHz)) Hz")
                }.disabled(model.isRecording)
                Text(model.goal.purpose).font(.subheadline).foregroundStyle(.secondary)
                Text("Pitch is one component of voice. Your goals are yours; Femme Voicifier does not infer gender or assign masculinity or femininity scores.").font(.caption)
            }
            Section("Local by default") {
                Label("Media and analysis stay on this iPhone", systemImage: "iphone")
                Label("No analytics or cloud uploads", systemImage: "hand.raised")
                Label("Sharing happens only when you choose", systemImage: "square.and.arrow.up")
                Text("Transcription runs on device when supported. Speech assets may require an Apple download. Coaching uses an available on-device model or a clearly labeled deterministic report. No media is sent to a server.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Storage") {
                LabeledContent("Session storage", value: ByteCountFormatter.string(fromByteCount: model.storageBytes, countStyle: .file))
                if !model.orphanFiles.isEmpty {
                    Text("\(model.orphanFiles.count) unindexed session folder(s) were found and retained. Delete all data also removes these files.").font(.caption).foregroundStyle(.orange)
                }
                Button("Refresh storage") { Task { await model.reconcile() } }
                Button("Delete all recordings & analysis", role: .destructive) { confirmDelete = true }
                    .disabled(model.isRecording || model.isSaving)
            }
            Section("About Femme Voicifier") {
                Text("A comfortable space to see and explore your voice.")
                Text("The detector estimates periodic pitch, not overall voice quality. Microphone level is dBFS, not calibrated sound pressure. Stop practice if you feel discomfort.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .scrollContentBackground(.hidden).background(GlamourBackdrop()).navigationTitle("Settings")
        .sheet(isPresented: $showGoal) { GoalEditor(model: model) }
        .task { await model.reconcile() }
        .confirmationDialog("Permanently delete all sessions, media, analysis, transcripts, and reports?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete all data", role: .destructive) { Task { await model.deleteAll() } }
        }
    }
}
