import SwiftUI
import AppKit

struct ExportSheet: View {
    var model: Model
    @Binding var isPresented: Bool

    @State private var selectedFormat: ExportFormat = .txt
    @State private var copiedNotice = false

    @State private var exportedContent = ""
    @State private var exportError: String?
    @State private var exportedLineCount = 0

    var body: some View {
        VStack(spacing: 16) {
            Text("Export transcript").font(.title3.bold()).frame(maxWidth: .infinity, alignment: .leading)
            Divider()
            Picker("Format", selection: $selectedFormat) {
                ForEach(ExportFormat.allCases) { format in
                    Text(format.rawValue).tag(format)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)

            VStack(alignment: .leading, spacing: 6) {
                Text("Preview · \(exportedLineCount) lines:")
                    .font(.callout)
                    .foregroundStyle(Color(white: 0.6))

                ScrollView {
                    Text(exportError ?? (exportedContent.isEmpty ? "(Transcript is empty)" : exportedContent))
                        .font(.body)
                        .foregroundStyle(Color(white: 0.9))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
                .background(Color.black.opacity(0.6))
                .cornerRadius(4)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.25), lineWidth: 1))
                .frame(height: 220)
            }
            .padding(.horizontal)

            HStack {
                Button("Cancel") {
                    isPresented = false
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                if copiedNotice {
                    Text("Copied")
                        .font(.callout)
                        .foregroundStyle(Color.green)
                }

                Button("Copy") {
                    let pasteboard = NSPasteboard.general
                    pasteboard.clearContents()
                    pasteboard.setString(exportedContent, forType: .string)
                    copiedNotice = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        copiedNotice = false
                    }
                }
                .disabled(exportedContent.isEmpty || exportError != nil)

                Button("Save file…") {
                    saveToFile()
                }
                .buttonStyle(.borderedProminent)
                .disabled(exportedContent.isEmpty || exportError != nil)
            }
            .padding(.horizontal)
            .padding(.bottom, 8)
        }
        .padding(16)
        .frame(minWidth: 540, minHeight: 400)
        .onAppear { refreshExport() }
        .onChange(of: model.transcriptEpoch) { refreshExport() }
        .onChange(of: model.sharing.remoteLines.first?.id) { refreshExport() }
        .onChange(of: selectedFormat) { _, _ in
            refreshExport()
        }
        .sessionStyle()
    }

    private func refreshExport() {
        do {
            exportedContent = try model.exportTranscript(format: selectedFormat)
            exportedLineCount = model.sharing.isViewer ? model.sharing.remoteLines.count : model.transcriptLineCount
            exportError = nil
        } catch {
            exportedContent = ""
            exportError = "Could not read transcript: \(error.localizedDescription)"
        }
    }

    private func saveToFile() {
        let savePanel = NSSavePanel()
        savePanel.canCreateDirectories = true
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm"
        let timestamp = formatter.string(from: Date())
        savePanel.nameFieldStringValue = "LiveCue_Transcript_\(timestamp).\(selectedFormat.fileExtension)"
        savePanel.allowedContentTypes = []

        if savePanel.runModal() == .OK, let url = savePanel.url {
            try? exportedContent.write(to: url, atomically: true, encoding: .utf8)
            isPresented = false
        }
    }
}


struct ExportWindow: View {
    var model: Model
    @Environment(\.dismissWindow) private var dismissWindow
    var body: some View {
        ExportSheet(model: model, isPresented: Binding(get: { true }, set: { if !$0 { dismissWindow(id: "export") } }))
            .preferredColorScheme(.dark)
    }
}
