import AppKit
import SwiftUI

struct ControlPanel: View {
    @ObservedObject var model: AppModel
    /// true: so hoch wie der Inhalt (zum Messen). false: füllt die vorgegebene Höhe und scrollt.
    var fitted = false

    var body: some View {
        Form {
            Section("Quelle") {
                HStack {
                    Picker("Fenster", selection: $model.selectedWindow) {
                        ForEach(model.windows) { w in
                            Text(w.title).lineLimit(1).tag(Optional(w.id))
                        }
                    }
                    Button {
                        Task { await model.refreshWindows() }
                    } label: { Image(systemName: "arrow.clockwise") }
                    .help("Fensterliste aktualisieren")
                }
                .disabled(model.running)

                HStack {
                    Picker("Ausgabe", selection: $model.selectedOutput) {
                        Text("Vorschaufenster").tag(-1)
                        ForEach(Array(model.screens.enumerated()), id: \.offset) { i, name in
                            Text(name).tag(i)
                        }
                    }
                    Button { model.refreshScreens() } label: { Image(systemName: "display") }
                        .help("Bildschirme neu einlesen")
                }
                .disabled(model.running)
            }

            Section("3D") {
                slider("Stärke", value: $model.strength, range: 0...0.06, format: "%.3f")
                slider("Konvergenz", value: $model.convergence, range: 0...1, format: "%.2f")
                slider("Glättung", value: $model.smoothing, range: 0...0.95, format: "%.2f")
                Toggle("Augen tauschen", isOn: $model.swapEyes)
                Toggle("Tiefenkarte anzeigen", isOn: $model.showDepth)
                Toggle("Brille streckt Hälften (Full/Half-SBS)", isOn: $model.stretchedEyes)
                    .help("An: Seitenverhältnis für die Brille. Aus: unverzerrte Vorschau auf normalem Monitor.")
            }

            Section("Bild") {
                slider("Größe", value: $model.zoom, range: 0.3...1.5, format: "%.0f%%", factor: 100)
                slider("Horizontal", value: $model.offsetX, range: -0.5...0.5, format: "%+.2f")
                slider("Vertikal", value: $model.offsetY, range: -0.5...0.5, format: "%+.2f")
                Button("Zurücksetzen") { model.resetLayout() }
            }

            Section {
                HStack {
                    if model.running {
                        Button("Stopp") { model.stop() }
                            .keyboardShortcut(.escape, modifiers: [.command])
                    } else {
                        Button("Start") { Task { await model.start() } }
                            .keyboardShortcut(.return, modifiers: [.command])
                            .buttonStyle(.borderedProminent)
                    }
                    Spacer()
                    Button("Beenden") {
                        model.stop()
                        NSApp.terminate(nil)
                    }
                    .keyboardShortcut("q", modifiers: [.command])
                }
                Text(model.status).font(.callout)
                Text("Bedienfeld ein/aus: ⌃⌥3").font(.caption).foregroundStyle(.secondary)
                if !model.hasCapturePermission {
                    HStack {
                        Button("Einstellungen öffnen") { model.openPrivacySettings() }
                        Button("App neu starten") { model.relaunch() }
                    }
                }
                Text(model.modelStatus).font(.caption).foregroundStyle(.secondary)
                if !model.stats.isEmpty {
                    Text(model.stats).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: ControlPanel.width)
        .fixedSize(horizontal: false, vertical: fitted)
    }

    static let width: CGFloat = 460

    private func slider(_ label: String, value: Binding<Double>, range: ClosedRange<Double>, format: String,
                        factor: Double = 1) -> some View {
        HStack {
            Text(label).frame(width: 90, alignment: .leading)
            Slider(value: value, in: range)
            Text(String(format: format, value.wrappedValue * factor))
                .font(.caption.monospacedDigit())
                .frame(width: 44, alignment: .trailing)
        }
    }
}
