import AppKit
import MetalKit
import ScreenCaptureKit
import SwiftUI

/// Ausgabefenster ohne Rahmen; nimmt weder Tastatur noch Maus an, damit das Spiel den Fokus behält.
final class OutputWindow: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

struct WindowChoice: Identifiable, Hashable {
    let id: CGWindowID
    let title: String
}

@MainActor
final class AppModel: ObservableObject {
    // UI-Zustand
    @Published var windows: [WindowChoice] = []
    @Published var selectedWindow: CGWindowID?
    @Published var screens: [String] = []
    @Published var selectedOutput = -1          // -1 = Vorschaufenster, sonst Index in NSScreen.screens
    @Published var running = false
    @Published var status = "Bereit"
    @Published var modelStatus = ""
    @Published var stats = ""

    @Published var strength: Double = 0.025 { didSet { push() } }
    @Published var convergence: Double = 0.4 { didSet { push() } }
    @Published var smoothing: Double = 0.6 { didSet { push() } }
    @Published var swapEyes = false { didSet { push() } }
    @Published var showDepth = false { didSet { push() } }
    @Published var stretchedEyes = true { didSet { push() } }
    @Published var zoom: Double = UserDefaults.standard.object(forKey: "zoom") as? Double ?? 1 { didSet { push() } }
    @Published var offsetX: Double = UserDefaults.standard.double(forKey: "offsetX") { didSet { push() } }
    @Published var offsetY: Double = UserDefaults.standard.double(forKey: "offsetY") { didSet { push() } }

    func resetLayout() {
        zoom = 1
        offsetX = 0
        offsetY = 0
    }

    // Pipeline
    let settings = Locked(StereoSettings())
    let counters = Locked(Counters())
    let frames = FrameStore()
    lazy var depth = DepthEstimator(settings: settings, counters: counters)
    private var capture: CaptureEngine?
    private var outputWindow: NSWindow?
    private var renderer: StereoRenderer?
    private var scWindows: [CGWindowID: SCWindow] = [:]
    private var statsTimer: Timer?
    private var lastCounters = Counters()

    init() {
        refreshScreens()
        push()
        // Rokid-Brille meist als zweiter Bildschirm: diesen vorwählen.
        if NSScreen.screens.count > 1 { selectedOutput = 1 }
        modelStatus = depth.loadModel()
        statsTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateStats() }
        }
        Task { await refreshWindows() }
    }

    private func push() {
        let s = StereoSettings(
            strength: Float(strength), convergence: Float(convergence), smoothing: Float(smoothing),
            swapEyes: swapEyes, showDepth: showDepth, stretchedEyes: stretchedEyes,
            zoom: Float(zoom), offsetX: Float(offsetX), offsetY: Float(offsetY))
        settings.set(s)
        let d = UserDefaults.standard
        d.set(zoom, forKey: "zoom")
        d.set(offsetX, forKey: "offsetX")
        d.set(offsetY, forKey: "offsetY")
    }

    func refreshScreens() {
        screens = NSScreen.screens.map { s in
            let px = s.frame.size.applying(CGAffineTransform(scaleX: s.backingScaleFactor, y: s.backingScaleFactor))
            return "\(s.localizedName) (\(Int(px.width))×\(Int(px.height)))"
        }
        if selectedOutput >= screens.count { selectedOutput = -1 }
    }

    @Published var hasCapturePermission = CGPreflightScreenCaptureAccess()

    /// Fragt die Bildschirmaufnahme-Berechtigung an. Erst dieser Aufruf trägt die App
    /// in Systemeinstellungen → Bildschirmaufnahme ein; SCShareableContent allein tut das nicht.
    func requestPermission() {
        hasCapturePermission = CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess()
        if !hasCapturePermission {
            status = "Berechtigung fehlt: Systemeinstellungen → Bildschirmaufnahme → Rokid SBS 3D Viewer einschalten, dann App neu starten"
        }
    }

    func openPrivacySettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
        NSWorkspace.shared.open(url)
    }

    /// Die Berechtigung greift erst nach einem Neustart des Prozesses.
    func relaunch() {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }

    func refreshWindows() async {
        requestPermission()
        guard hasCapturePermission else { return }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            let ownPID = ProcessInfo.processInfo.processIdentifier
            let list = content.windows.filter {
                $0.owningApplication?.processID != ownPID
                    && $0.frame.width >= 200 && $0.frame.height >= 150
                    && $0.windowLayer == 0
            }
            scWindows = Dictionary(uniqueKeysWithValues: list.map { ($0.windowID, $0) })
            windows = list.map {
                let app = $0.owningApplication?.applicationName ?? "?"
                let title = ($0.title ?? "").isEmpty ? app : "\(app) – \($0.title!)"
                return WindowChoice(id: $0.windowID, title: title)
            }.sorted { $0.title < $1.title }
            if selectedWindow == nil || scWindows[selectedWindow!] == nil {
                selectedWindow = windows.first?.id
            }
            status = "\(windows.count) Fenster gefunden"
        } catch {
            status = "Keine Bildschirmaufnahme-Berechtigung? Systemeinstellungen → Datenschutz → Bildschirmaufnahme. (\(error.localizedDescription))"
        }
    }

    func start() async {
        guard !running else { return }
        guard let id = selectedWindow, let window = scWindows[id] else {
            status = "Bitte ein Fenster wählen"
            return
        }
        let depth = self.depth
        let engine = CaptureEngine(frames: frames) { pb in depth.submit(pb) }
        engine.onError = { [weak self] msg in
            Task { @MainActor in
                self?.status = msg
                self?.stop()
            }
        }
        do {
            try await engine.start(window: window)
        } catch {
            status = "Aufnahme fehlgeschlagen: \(error.localizedDescription)"
            return
        }
        capture = engine
        guard openOutput() else {
            status = "Metal-Renderer konnte nicht starten"
            await engine.stop()
            capture = nil
            return
        }
        running = true
        status = "Läuft – an der Brille den 3D-Modus einschalten"
    }

    func stop() {
        let engine = capture
        capture = nil
        Task { await engine?.stop() }
        outputWindow?.orderOut(nil)
        outputWindow = nil
        renderer = nil
        running = false
        status = "Gestoppt"
    }

    private func openOutput() -> Bool {
        let screen: NSScreen? = selectedOutput >= 0 && selectedOutput < NSScreen.screens.count
            ? NSScreen.screens[selectedOutput] : nil

        let window: NSWindow
        if let screen {
            window = OutputWindow(contentRect: screen.frame, styleMask: [.borderless],
                                  backing: .buffered, defer: false, screen: screen)
            window.setFrame(screen.frame, display: true)
            window.level = .statusBar
            window.ignoresMouseEvents = true
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        } else {
            window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 1280, height: 360),
                              styleMask: [.titled, .resizable, .closable, .miniaturizable],
                              backing: .buffered, defer: false)
            window.title = "Rokid SBS 3D Viewer – Vorschau"
            window.isReleasedWhenClosed = false
        }
        window.sharingType = .none           // nie selbst mit aufnehmen
        window.backgroundColor = .black

        let view = MTKView(frame: window.contentLayoutRect)
        view.autoresizingMask = [.width, .height]
        view.preferredFramesPerSecond = screen?.maximumFramesPerSecond ?? 60
        guard let r = StereoRenderer(view: view, frames: frames, depth: depth,
                                     settings: settings, counters: counters) else { return false }
        view.delegate = r
        window.contentView = view
        window.orderFrontRegardless()

        outputWindow = window
        renderer = r
        return true
    }

    private func updateStats() {
        var c = counters.get()
        c.captured = frames.frameCount
        let cap = c.captured - lastCounters.captured
        let dep = c.depthRuns - lastCounters.depthRuns
        let ren = c.rendered - lastCounters.rendered
        lastCounters = c
        guard running else { stats = ""; return }
        let depthPart = depth.isReady ? "Tiefe \(dep) fps (\(String(format: "%.0f", c.depthMs)) ms)" : "Tiefe: Ersatz"
        stats = "Aufnahme \(cap) fps · \(depthPart) · Ausgabe \(ren) fps"
    }
}
