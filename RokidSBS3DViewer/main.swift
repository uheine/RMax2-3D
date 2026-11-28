import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI

/// Menüleisten-App: Symbol oben rechts, Klick öffnet das Bedienfeld als Popover.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private var model: AppModel?
    private var runningObserver: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            let model = AppModel()
            self.model = model

            popover.behavior = .transient
            let host = NSHostingController(rootView: ControlPanel(model: model))
            host.sizingOptions = []          // Größe setzt showPopover passend zum Bildschirm
            popover.contentViewController = host

            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.button?.target = self
            item.button?.action = #selector(togglePopover(_:))
            statusItem = item
            updateIcon(running: false)
            GlobalHotKey.register { [weak self] in
                MainActor.assumeIsolated { self?.togglePopover(nil) }
            }

            // Symbol zeigt an, ob die 3D-Ausgabe läuft.
            runningObserver = model.$running
                .receive(on: RunLoop.main)
                .sink { [weak self] running in
                    MainActor.assumeIsolated { self?.updateIcon(running: running) }
                }

            // Beim ersten Start (oder ohne Berechtigung) das Bedienfeld gleich zeigen.
            if !model.hasCapturePermission {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                    MainActor.assumeIsolated { self?.showPopover() }
                }
            }
        }
    }

    @MainActor
    private func updateIcon(running: Bool) {
        let name = running ? "cube.transparent.fill" : "cube.transparent"
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "Rokid SBS 3D Viewer")
        image?.isTemplate = true
        statusItem?.button?.image = image
    }

    /// Inhaltshöhe, höchstens so viel, wie unter der Menüleiste Platz ist; der Rest scrollt.
    @MainActor
    private func panelSize(for button: NSStatusBarButton) -> NSSize {
        guard let model else { return NSSize(width: ControlPanel.width, height: 400) }
        let ideal = NSHostingView(rootView: ControlPanel(model: model, fitted: true)).fittingSize.height
        let screen = button.window?.screen ?? NSScreen.main
        let available = (screen?.visibleFrame.height ?? 800) - 40
        return NSSize(width: ControlPanel.width, height: min(ideal, available))
    }

    @objc private func togglePopover(_ sender: Any?) {
        MainActor.assumeIsolated {
            if popover.isShown { popover.performClose(sender) } else { showPopover() }
        }
    }

    @MainActor
    private func showPopover() {
        guard let button = statusItem?.button else { return }
        Task { await model?.refreshWindows() }
        model?.refreshScreens()
        popover.contentSize = panelSize(for: button)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        NSApp.activate(ignoringOtherApps: true)
    }
}

/// Systemweiter Tastaturkurzbefehl ⌃⌥3 (Carbon, braucht keine Bedienungshilfen-Berechtigung).
enum GlobalHotKey {
    nonisolated(unsafe) private static var action: (() -> Void)?
    nonisolated(unsafe) private static var ref: EventHotKeyRef?

    static func register(_ handler: @escaping () -> Void) {
        action = handler
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { GlobalHotKey.action?() }
            return noErr
        }, 1, &spec, nil, nil)
        let id = EventHotKeyID(signature: OSType(0x524B_3344), id: 1)   // "RK3D"
        let status = RegisterEventHotKey(UInt32(kVK_ANSI_3), UInt32(controlKey | optionKey), id,
                                         GetApplicationEventTarget(), 0, &ref)
        if status != noErr { NSLog("RokidSBS3DViewer: Hotkey ⌃⌥3 nicht registriert (%d)", status) }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
