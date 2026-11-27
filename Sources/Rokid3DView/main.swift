import AppKit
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
            popover.contentViewController = NSHostingController(rootView: ControlPanel(model: model))

            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.button?.target = self
            item.button?.action = #selector(togglePopover(_:))
            statusItem = item
            updateIcon(running: false)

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
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "Rokid 3D View")
        image?.isTemplate = true
        statusItem?.button?.image = image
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
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        NSApp.activate(ignoringOtherApps: true)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
