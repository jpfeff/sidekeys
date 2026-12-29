// SideKeys: maps a mouse's two side buttons to global keyboard shortcuts.
// It asks macOS for extra-mouse-button events only (see `mask` below), never
// keyboard events, and it contains no networking code.

import Cocoa
import ServiceManagement

// MARK: - Shortcuts

struct Shortcut {
    let key: CGKeyCode
    let flags: CGEventFlags

    // Physical key positions on a US keyboard.
    static let keyCodes: [String: CGKeyCode] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
        "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "o": 31, "u": 32,
        "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46,
        "1": 18, "2": 19, "3": 20, "4": 21, "5": 23, "6": 22, "7": 26, "8": 28, "9": 25, "0": 29,
        "=": 24, "-": 27, "]": 30, "[": 33, "'": 39, ";": 41, "\\": 42, ",": 43, "/": 44,
        ".": 47, "`": 50,
        "return": 36, "enter": 36, "tab": 48, "space": 49, "delete": 51, "backspace": 51,
        "escape": 53, "esc": 53, "forwarddelete": 117,
        "home": 115, "end": 119, "pageup": 116, "pagedown": 121,
        "left": 123, "right": 124, "down": 125, "up": 126,
        "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100,
        "f9": 101, "f10": 109, "f11": 103, "f12": 111, "f13": 105, "f14": 107, "f15": 113,
        "f16": 106, "f17": 64, "f18": 79, "f19": 80, "f20": 90,
    ]

    static let modifiers: [String: CGEventFlags] = [
        "cmd": .maskCommand, "command": .maskCommand,
        "ctrl": .maskControl, "control": .maskControl,
        "opt": .maskAlternate, "option": .maskAlternate, "alt": .maskAlternate,
        "shift": .maskShift,
    ]

    /// Parses text such as "cmd+shift+4". Returns nil if it isn't valid.
    init?(_ text: String) {
        let parts = text.lowercased()
            .components(separatedBy: "+")
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard let name = parts.last, let code = Shortcut.keyCodes[name] else { return nil }
        var combined: CGEventFlags = []
        for part in parts.dropLast() {
            guard let flag = Shortcut.modifiers[part] else { return nil }
            combined.insert(flag)
        }
        // Real arrow keys carry these flags, and system shortcuts like ctrl+left expect them.
        if (123...126).contains(code) {
            combined.insert(.maskSecondaryFn)
            combined.insert(.maskNumericPad)
        }
        key = code
        flags = combined
    }

    func post(down: Bool) {
        let source = CGEventSource(stateID: .privateState)
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down)
        else { return }
        event.flags = flags
        event.post(tap: .cghidEventTap)
    }
}

// MARK: - Mouse button handling

final class Remapper {
    var bindings: [Int64: Shortcut] = [:]
    private var held: [Int64: Shortcut] = [:]
    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    var isRunning: Bool { tap != nil }

    func start() {
        guard tap == nil else { return }

        // The complete list of events this app receives.
        let types: [CGEventType] = [.otherMouseDown, .otherMouseUp, .otherMouseDragged]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << CGEventMask($1.rawValue)) }

        let callback: CGEventTapCallBack = { _, type, event, info in
            guard let info = info else { return Unmanaged.passUnretained(event) }
            let remapper = Unmanaged<Remapper>.fromOpaque(info).takeUnretainedValue()
            return remapper.shouldSwallow(type, event) ? nil : Unmanaged.passUnretained(event)
        }

        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque())
        else { return }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        tap = port
        runLoopSource = source
    }

    func stop() {
        releaseHeldKeys()
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        if let port = tap {
            CGEvent.tapEnable(tap: port, enable: false)
            CFMachPortInvalidate(port)
        }
        runLoopSource = nil
        tap = nil
    }

    private func releaseHeldKeys() {
        held.values.forEach { $0.post(down: false) }
        held.removeAll()
    }

    /// Returns true when the original mouse event should be hidden from other apps.
    private func shouldSwallow(_ type: CGEventType, _ event: CGEvent) -> Bool {
        // macOS switches a tap off if it ever responds slowly. Switch it back on.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            releaseHeldKeys()
            if let port = tap { CGEvent.tapEnable(tap: port, enable: true) }
            return false
        }

        let button = event.getIntegerValueField(.mouseEventButtonNumber)
        switch type {
        case .otherMouseDown:
            guard let shortcut = bindings[button] else { return false }
            held[button] = shortcut
            shortcut.post(down: true)
            return true
        case .otherMouseUp:
            guard let shortcut = held.removeValue(forKey: button) else { return false }
            shortcut.post(down: false)
            return true
        case .otherMouseDragged:
            return held[button] != nil
        default:
            return false
        }
    }
}

// MARK: - Menu bar and settings window

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    // macOS numbers buttons from 0: left, right, middle, side 1 (back), side 2 (forward).
    private let buttons: [(number: Int64, label: String, initial: String)] = [
        (4, "Side button 1", "cmd+["),
        (3, "Side button 2", "cmd+]"),
    ]
    private let remapper = Remapper()
    private let menu = NSMenu()
    private var statusItem: NSStatusItem?
    private var window: NSWindow?
    private var fields: [NSTextField] = []
    private let message = NSTextField(labelWithString: "")
    private var timer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        for button in buttons {
            UserDefaults.standard.register(defaults: [defaultsKey(button.number): button.initial])
        }
        loadBindings()

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName: "computermouse",
                                     accessibilityDescription: "SideKeys")
        menu.delegate = self
        item.menu = menu
        statusItem = item

        // Shows the macOS permission prompt if access hasn't been granted yet.
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)

        checkPermission()
        timer = Timer.scheduledTimer(timeInterval: 2, target: self,
                                     selector: #selector(checkPermission),
                                     userInfo: nil, repeats: true)
    }

    func applicationWillTerminate(_ notification: Notification) {
        remapper.stop()
    }

    /// Starts once permission is granted, and stops cleanly if it is taken away.
    @objc private func checkPermission() {
        if AXIsProcessTrusted() {
            remapper.start()
        } else if remapper.isRunning {
            remapper.stop()
        }
    }

    private func defaultsKey(_ number: Int64) -> String { "button\(number)" }

    private func savedText(_ number: Int64) -> String {
        UserDefaults.standard.string(forKey: defaultsKey(number)) ?? ""
    }

    private func loadBindings() {
        var result: [Int64: Shortcut] = [:]
        for button in buttons {
            if let shortcut = Shortcut(savedText(button.number)) { result[button.number] = shortcut }
        }
        remapper.bindings = result
    }

    // Rebuilt each time the menu opens, so the status is current.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(withTitle: remapper.isRunning ? "SideKeys is on" : "Waiting for permission",
                     action: nil, keyEquivalent: "")
        menu.addItem(.separator())
        add("Settings…", #selector(openSettings))
        let login = add("Start at Login", #selector(toggleLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(.separator())
        add("Quit SideKeys", #selector(quit))
    }

    @discardableResult
    private func add(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        return item
    }

    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSApp.activate(ignoringOtherApps: true)
            NSAlert(error: error).runModal()
        }
    }

    @objc private func openSettings() {
        if window == nil { window = makeWindow() }
        for (button, field) in zip(buttons, fields) { field.stringValue = savedText(button.number) }
        message.stringValue = ""
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        var rows: [[NSView]] = []
        for button in buttons {
            let field = NSTextField(string: "")
            field.widthAnchor.constraint(equalToConstant: 200).isActive = true
            fields.append(field)
            rows.append([NSTextField(labelWithString: button.label), field])
        }
        let grid = NSGridView(views: rows)
        grid.rowSpacing = 10
        grid.rowAlignment = .firstBaseline

        let hint = NSTextField(labelWithString:
            "Examples: cmd+c, ctrl+left, cmd+shift+4, f13\nLeave blank for normal behavior.")
        hint.textColor = .secondaryLabelColor

        let save = NSButton(title: "Save", target: self, action: #selector(saveSettings))
        save.keyEquivalent = "\r"
        let close = NSButton(title: "Close", target: self, action: #selector(closeSettings))
        close.keyEquivalent = "\u{1b}" // Escape
        let actions = NSStackView(views: [close, save])
        actions.spacing = 10

        let stack = NSStackView(views: [grid, hint, message, actions])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 220),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "SideKeys"
        window.isReleasedWhenClosed = false
        window.contentView = stack
        window.center()
        return window
    }

    /// Closes without saving. Unsaved text is replaced the next time the window opens.
    @objc private func closeSettings() { window?.close() }

    @objc private func saveSettings() {
        let texts = fields.map { $0.stringValue.trimmingCharacters(in: .whitespaces) }
        for (button, text) in zip(buttons, texts) where !text.isEmpty && Shortcut(text) == nil {
            message.textColor = .systemRed
            message.stringValue = "\(button.label): can't read \"\(text)\""
            return
        }
        for (button, text) in zip(buttons, texts) {
            UserDefaults.standard.set(text, forKey: defaultsKey(button.number))
        }
        loadBindings()
        message.textColor = .secondaryLabelColor
        message.stringValue = "Saved."
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
