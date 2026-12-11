import AppKit
import Combine
import SwiftUI

final class Panel: NSPanel {
    var onPaste: (() -> Void)?
    var onClose: (() -> Void)?
    override var canBecomeKey: Bool { true }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // While typing a note, Cmd+V pastes text into the field rather than adding a song.
        if firstResponder is NSText { return super.performKeyEquivalent(with: event) }
        guard event.modifierFlags.contains(.command) else { return super.performKeyEquivalent(with: event) }
        switch event.charactersIgnoringModifiers {
        case "v": onPaste?()
        case "w": onClose?()
        case "q": NSApp.terminate(nil)
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }
    override func cancelOperation(_ sender: Any?) { onClose?() }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSDraggingDestination {
    let bucket = Bucket()
    private var item: NSStatusItem!
    private var panel: Panel!
    private var settings: NSWindow?
    private var updateWatch: AnyCancellable?
    private var isSetUp: Bool { UserDefaults.standard.bool(forKey: "setUp") }

    func applicationDidFinishLaunching(_ note: Notification) {
        panel = Panel(contentRect: NSRect(origin: .zero, size: panelSize),
                      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = "Song Bucket"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView: ContentView(bucket: bucket))
        panel.onPaste = { [bucket] in bucket.paste() }
        panel.onClose = { [unowned self] in hide() }

        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        updateWatch = bucket.$update.map { $0 != nil }.removeDuplicates().sink { [unowned self] waiting in
            item.button?.image = menuBarIcon(updateWaiting: waiting)
        }
        item.button?.target = self
        item.button?.action = #selector(toggle)
        // Songs can be dropped straight onto the menu bar icon.
        item.button?.window?.registerForDraggedTypes([.URL, .string])
        item.button?.window?.delegate = self

        // Clicking elsewhere closes the panel unless it is pinned.
        NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                guard let self, !self.bucket.pinned else { return }
                self.hide()
            }
        }
        Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [bucket] _ in
            Task { @MainActor in bucket.refresh() }
        }
        Notifier.listen()
        Notifier.onOpen = { [weak self] code in
            guard let self else { return }
            self.bucket.select(code)
            if !self.panel.isVisible { self.show() }
        }
        // Look for a new release at launch and a few times a day.
        let check = { [bucket] in _ = Task { @MainActor in await bucket.checkForUpdate() } }
        check()
        Timer.scheduledTimer(withTimeInterval: 6 * 60 * 60, repeats: true) { _ in Task { @MainActor in check() } }
        // Text fields need an Edit menu for copy and paste, even though a menu bar app never shows it.
        let edit = NSMenu(title: "Edit")
        for (title, action, key) in [("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"),
                                     ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a")] {
            edit.addItem(withTitle: title, action: action, keyEquivalent: key)
        }
        let holder = NSMenuItem()
        holder.submenu = edit
        NSApp.mainMenu = NSMenu()
        NSApp.mainMenu?.addItem(holder)
        bucket.openSettings = { [unowned self] in showSettings() }

        // Give the menu bar a moment to place the icon before showing anything under it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            if self.isSetUp { self.show() } else { self.showSettings() }
        }
    }

    private func hide() {
        panel.orderOut(nil)
        bucket.panelVisible = false
        bucket.dropTargeted = false
    }

    private func showSettings() {
        hide()
        let firstRun = !isSetUp
        if settings?.isVisible != true {
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: settingsSize(sharing: bucket.canShare)),
                                  styleMask: [.titled, .closable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.title = "Bucket Settings"
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isOpaque = false
            window.backgroundColor = .clear
            window.appearance = NSAppearance(named: .darkAqua)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SettingsView(bucket: bucket, firstRun: firstRun) {
                [unowned self] in
                UserDefaults.standard.set(true, forKey: "setUp")
                settings?.close()
                if firstRun { show() }
            })
            window.center()
            settings = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settings?.makeKeyAndOrderFront(nil)
    }

    @objc func toggle() {
        if !isSetUp { showSettings(); return }
        if panel.isVisible { hide() } else { show() }
    }

    private func show() {
        bucket.refresh()
        if let anchor = item.button?.window?.frame {
            let screen = item.button?.window?.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? .zero
            let x = min(max(anchor.midX - panelSize.width / 2, screen.minX + 8), screen.maxX - panelSize.width - 8)
            panel.setFrameOrigin(NSPoint(x: x, y: anchor.minY - panelSize.height - 6))
        }
        let wasHidden = !panel.isVisible
        let target = panel.frame
        if wasHidden && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            panel.alphaValue = 0
            panel.setFrameOrigin(NSPoint(x: target.minX, y: target.minY + 14))
        }
        panel.makeKeyAndOrderFront(nil)
        bucket.panelVisible = true
        if panel.alphaValue < 1 {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.22
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 1.3, 0.4, 1)
                panel.animator().alphaValue = 1
                panel.animator().setFrame(target, display: true)
            }
        }
    }

    func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        show()
        bucket.dropTargeted = true
        return .copy
    }
    func draggingExited(_ sender: NSDraggingInfo?) { bucket.dropTargeted = false }
    func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        bucket.dropTargeted = false
        // With several buckets the icon can't say which one, so ask for a drop on the panel.
        if bucket.rooms.count > 1 {
            bucket.status = "Drag it down onto the bucket you want."
            return false
        }
        guard let text = sender.draggingPasteboard.string(forType: .string)
                ?? sender.draggingPasteboard.string(forType: .URL) else { return false }
        bucket.add(text)
        return true
    }

    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool {
        show()
        return true
    }
}

@main
enum Main {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
