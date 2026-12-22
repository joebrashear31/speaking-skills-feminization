import SwiftUI
import SwiftData

struct Vox: View {
    let battery: Int
    var accessory = "Tie"
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        ZStack {
            Capsule().fill(Theme.navy).frame(width: 56, height: 36).offset(y: 27)
            Image(systemName: accessory == "Medal" ? "medal.fill" : "diamond.fill")
                .foregroundStyle(accessory == "Medal" ? Color.yellow : Theme.trace).offset(y: 34)
            Capsule().fill(Theme.action).frame(width: 98, height: 30)
            RoundedRectangle(cornerRadius: 22).fill(Theme.navy).frame(width: 86, height: 64)
                .overlay(RoundedRectangle(cornerRadius: 22).stroke(Theme.action, lineWidth: 3))
            VStack(spacing: 4) {
                HStack(spacing: 17) {
                    ForEach(0..<2, id: \.self) { _ in
                        Image(systemName: battery == 0 ? "xmark" : battery <= 35 ? "minus" : battery == 100 ? "chevron.up" : "circle.fill")
                    }
                }.font(.system(size: 13, weight: .heavy))
                Image(systemName: battery <= 15 ? "minus" : "waveform").font(.title3)
            }.foregroundStyle(battery <= 15 ? Color.orange : Theme.trace)
            if accessory == "Headphones" { Image(systemName: "headphones").font(.system(size: 94)).foregroundStyle(Theme.action).offset(y: -5) }
            if battery < 85 && battery > 0 {
                Image(systemName: battery <= 15 ? "battery.0percent" : "cup.and.saucer.fill")
                    .foregroundStyle(.orange).offset(x: 42, y: 33)
            }
        }.frame(width: 110, height: 106)
        .rotationEffect(.degrees(battery == 0 ? 80 : Double(100 - battery) * -0.22))
        .animation(reduceMotion ? nil : .spring, value: battery)
        .accessibilityElement(children: .ignore).accessibilityLabel("Vox, \(battery) percent")
    }
}

struct HabitPanel: View {
    @Bindable var coach: Coach
    let reviews: Int
    let pending: Int
    let start: (Exercise?) -> Void
    @State private var details = false
    var body: some View {
        let plan = coach.plan
        let stats = plan.stats(now: coach.today)
        let seconds = plan.dailyMinutes[Calendar.current.startOfDay(for: coach.today), default: 0]
        VStack(alignment: .leading, spacing: 10) {
            if plan.style == "Gamified" { Vox(battery: stats.battery, accessory: plan.accessory).frame(maxWidth: .infinity) }
            HStack {
                if plan.style == "Balanced" { Vox(battery: stats.battery, accessory: plan.accessory) }
                VStack(alignment: .leading, spacing: 5) {
                    Text("Day \(coach.programDay) of 30 · \(coach.phase)").font(.caption.bold()).foregroundStyle(Theme.accent)
                    Text("\(stats.daily)-day streak").font(.title2.bold())
                    if plan.style != "Executive" {
                        Text("Vox · \(stats.battery)%").font(.caption.monospacedDigit())
                        ProgressView(value: Double(stats.battery), total: 100)
                    }
                }
            }
            if stats.battery == 0 && plan.style != "Executive" {
                Button("Revive Vox · 1 minute") { start(Exercise.all.first { $0.title == "One-minute story" }) }
            }
            Text("Today \(timeLabel(Double(seconds))) / \(plan.minutes) min · \(reviews)/\(plan.reviews) reviews this week").font(.footnote)
            if plan.reminders && !plan.vacation && plan.tone != "Silent" && seconds < 60 {
                Button("Remind me in 30 minutes") { coach.snoozeUntil = Date().addingTimeInterval(1800) }
                if let time = coach.snoozeUntil, time > Date() {
                    Text("Snoozed until \(time.formatted(date: .omitted, time: .shortened)) · Quiet hours apply").font(.caption)
                }
            }
            if pending > 0 { Text("\(pending) videos awaiting review").font(.caption).foregroundStyle(Theme.accent) }
            if !coach.preview && coach.programDay == 30 { Button("Repeat calibration") { coach.calibrating = true } }
            DisclosureGroup("Streaks & achievements", isExpanded: $details) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Best \(stats.best) days · \(stats.commitment) scheduled days · \(stats.weeks) weeks")
                    Text("One minute counts. Rest days protect your schedule streak.").foregroundStyle(.secondary)
                    ForEach(["Mic Check", "Finding My Voice", "Showing Up", "Consistency Wins", "The Century", "Resurrection"], id: \.self) { label in
                        let earned = ["Mic Check": !coach.baselines.isEmpty, "Finding My Voice": plan.completed > 0, "Showing Up": stats.best >= 7, "Consistency Wins": stats.best >= 30, "The Century": plan.completed >= 100, "Resurrection": plan.revived][label] == true
                        Label(label, systemImage: earned ? "checkmark.seal.fill" : "lock")
                    }
                    Picker("Vox accessory", selection: $coach.plan.accessory) {
                        Text("Tie").tag("Tie")
                        if plan.completed > 0 { Text("Headphones").tag("Headphones") }
                        if stats.best >= 7 { Text("Medal").tag("Medal") }
                    }
                }.font(.footnote).frame(maxWidth: .infinity, alignment: .leading)
            }
        }.scopeCard()
    }
}
