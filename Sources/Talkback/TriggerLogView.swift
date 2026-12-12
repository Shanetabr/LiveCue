import SwiftUI

struct TriggerLogView: View {
    var model: Model
    private var events: [TriggerLogItem] { model.sharing.isViewer ? model.sharing.remoteEvents : model.triggerLogs }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Activity log").font(.title3.bold())
                Spacer()
                if !model.sharing.isViewer {
                    Button("Clear log") {
                        model.triggerLogs.removeAll()
                        model.hasUnsavedChanges = true
                    }.disabled(events.isEmpty)
                }
            }.padding(18)
            Divider()
            if events.isEmpty {
                ContentUnavailableView("No cue activity yet", systemImage: "list.bullet")
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(events) { event in
                            HStack(alignment: .firstTextBaseline, spacing: 16) {
                                Text(event.timestamp.formatted(date: .omitted, time: .standard)).monospacedDigit().foregroundStyle(.secondary)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(event.ruleKeyword).font(.headline)
                                    Text(event.description).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(event.channelName ?? "").foregroundStyle(.secondary)
                            }.padding(.vertical, 14)
                            Divider()
                        }
                    }.padding(.horizontal, 18)
                }
            }
        }.frame(minWidth: 510, minHeight: 350)
    }
}
