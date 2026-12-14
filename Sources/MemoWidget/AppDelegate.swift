import AppKit
import SwiftUI
import Combine

final class WidgetWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: WidgetWindow?
    private var statusItem: NSStatusItem?
    private let store = MemoStore()

    private let frameDefaultsKey = "MemoWidgetFrame"
    private let floatDefaultsKey = "MemoWidgetIsFloating"
    private let launchAgentLabel = "com.memowidget.app"

    private var isFloating: Bool = false {
        didSet {
            UserDefaults.standard.set(isFloating, forKey: floatDefaultsKey)
            updateWindowLevel()
            rebuildMenu()
        }
    }

    private var hostingController: NSHostingController<AnyView>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        isFloating = UserDefaults.standard.bool(forKey: floatDefaultsKey)

        setupMainMenu()
        setupWindow()
        setupStatusBar()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(windowDidResignKey(_:)),
            name: NSWindow.didResignKeyNotification,
            object: window
        )
    }

    func applicationWillTerminate(_ notification: Notification) {
        store.saveImmediately()
        saveWindowFrame()
    }

    // MARK: - Main Menu (Edit Shortcuts)

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "실행 취소", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "다시 실행", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "오려두기", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "복사하기", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "붙여넣기", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "모두 선택", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApp.mainMenu = mainMenu
    }

    // MARK: - Window Setup

    private func setupWindow() {
        let initialFrame = loadSavedFrame() ?? defaultWidgetFrame()

        let w = WidgetWindow(
            contentRect: initialFrame,
            styleMask: [.borderless, .resizable],
            backing: .buffered,
            defer: false
        )
        w.delegate = self
        w.backgroundColor = .clear
        w.isOpaque = false
        w.hasShadow = true
        w.isMovableByWindowBackground = true
        w.minSize = NSSize(width: 220, height: 300)
        w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window = w

        updateWindowLevel()

        let rootView = WidgetView(
            store: store,
            isFloating: Binding(
                get: { [weak self] in self?.isFloating ?? false },
                set: { [weak self] newVal in self?.isFloating = newVal }
            ),
            onToggleFloat: { [weak self] in
                self?.isFloating.toggle()
            }
        )

        let hosting = NSHostingController(rootView: AnyView(rootView))
        hosting.view.wantsLayer = true
        hosting.view.layer?.backgroundColor = NSColor.clear.cgColor
        hostingController = hosting

        window?.contentViewController = hosting
        window?.setFrame(initialFrame, display: true)
        window?.orderFrontRegardless()
    }

    private func defaultWidgetFrame() -> NSRect {
        let width: CGFloat = 280
        let height: CGFloat = 420
        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let x = screenFrame.maxX - width - 24
        let y = screenFrame.maxY - height - 24
        return NSRect(x: x, y: y, width: width, height: height)
    }

    private func loadSavedFrame() -> NSRect? {
        guard let str = UserDefaults.standard.string(forKey: frameDefaultsKey) else { return nil }
        let rect = NSRectFromString(str)
        guard rect.width >= 200, rect.height >= 260 else { return nil }
        return rect
    }

    private func saveWindowFrame() {
        guard let window else { return }
        UserDefaults.standard.set(NSStringFromRect(window.frame), forKey: frameDefaultsKey)
    }

    private func updateWindowLevel() {
        guard let window else { return }
        if isFloating {
            window.level = .floating
        } else {
            let desktopIconLevel = Int(CGWindowLevelForKey(.desktopIconWindow))
            window.level = NSWindow.Level(rawValue: desktopIconLevel + 1)
        }
    }

    func windowDidMove(_ notification: Notification) {
        saveWindowFrame()
    }

    func windowDidResize(_ notification: Notification) {
        saveWindowFrame()
    }

    @objc func windowDidResignKey(_ notification: Notification) {
        if store.isEditing {
            store.finishEditing()
        }
    }

    // MARK: - Menu Bar

    private func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem?.button {
            button.image = NSImage(systemSymbolName: "note.text", accessibilityDescription: "remind-md-widget")
        }
        rebuildMenu()
    }

    private func rebuildMenu() {
        guard let statusItem else { return }
        let menu = NSMenu()

        let toggleVisItem = NSMenuItem(
            title: window?.isVisible == true ? "위젯 숨기기" : "위젯 보이기",
            action: #selector(toggleVisibility),
            keyEquivalent: ""
        )
        toggleVisItem.target = self
        menu.addItem(toggleVisItem)

        let floatItem = NSMenuItem(
            title: "항상 위에 고정",
            action: #selector(toggleFloatMenu),
            keyEquivalent: ""
        )
        floatItem.state = isFloating ? .on : .off
        floatItem.target = self
        menu.addItem(floatItem)

        menu.addItem(.separator())

        let reloadItem = NSMenuItem(
            title: "파일에서 새로고침",
            action: #selector(reloadFromFile),
            keyEquivalent: "r"
        )
        reloadItem.target = self
        menu.addItem(reloadItem)

        let calSyncItem = NSMenuItem(
            title: "캘린더 지금 동기화",
            action: #selector(syncCalendarNow),
            keyEquivalent: ""
        )
        calSyncItem.target = self
        menu.addItem(calSyncItem)

        let openFolderItem = NSMenuItem(
            title: "메모 폴더 열기",
            action: #selector(openMemoFolder),
            keyEquivalent: ""
        )
        openFolderItem.target = self
        menu.addItem(openFolderItem)

        let chooseFileItem = NSMenuItem(
            title: "메모 파일 선택...",
            action: #selector(chooseMemoFile),
            keyEquivalent: "o"
        )
        chooseFileItem.target = self
        menu.addItem(chooseFileItem)

        let resetPosItem = NSMenuItem(
            title: "위치 및 크기 초기화 (2×3)",
            action: #selector(resetPosition),
            keyEquivalent: ""
        )
        resetPosItem.target = self
        menu.addItem(resetPosItem)

        menu.addItem(.separator())

        let loginItem = NSMenuItem(
            title: "로그인 시 자동 실행",
            action: #selector(toggleLaunchAtLogin),
            keyEquivalent: ""
        )
        loginItem.state = isLaunchAgentInstalled() ? .on : .off
        loginItem.target = self
        menu.addItem(loginItem)

        menu.addItem(.separator())

        let creatorItem = NSMenuItem(
            title: "제작자: 늠또 nmtto (www.nmtto.com)",
            action: #selector(openCreatorWebsite),
            keyEquivalent: ""
        )
        creatorItem.target = self
        menu.addItem(creatorItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "종료",
            action: #selector(quitApp),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    @objc private func toggleVisibility() {
        guard let window else { return }
        if window.isVisible {
            window.orderOut(nil)
        } else {
            window.orderFrontRegardless()
        }
        rebuildMenu()
    }

    @objc private func toggleFloatMenu() {
        isFloating.toggle()
        if isFloating {
            window?.makeKeyAndOrderFront(nil)
        }
    }

    @objc private func reloadFromFile() {
        store.loadFromDisk(force: true)
    }

    @objc private func syncCalendarNow() {
        store.syncCalendarEvents()
    }

    @objc private func openMemoFolder() {
        let folder = store.fileURL.deletingLastPathComponent()
        NSWorkspace.shared.open(folder)
    }

    @objc private func chooseMemoFile() {
        store.chooseExistingFile()
    }

    @objc private func resetPosition() {
        guard let window else { return }
        let frame = defaultWidgetFrame()
        window.setFrame(frame, display: true, animate: true)
        saveWindowFrame()
    }

    @objc private func toggleLaunchAtLogin() {
        if isLaunchAgentInstalled() {
            removeLaunchAgent()
        } else {
            installLaunchAgent()
        }
        rebuildMenu()
    }

    @objc private func openCreatorWebsite() {
        if let url = URL(string: "https://www.nmtto.com") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    // MARK: - LaunchAgent

    private var launchAgentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(launchAgentLabel).plist")
    }

    private func isLaunchAgentInstalled() -> Bool {
        FileManager.default.fileExists(atPath: launchAgentURL.path)
    }

    private func installLaunchAgent() {
        let execPath = Bundle.main.executablePath ?? ProcessInfo.processInfo.arguments[0]
        let plist: [String: Any] = [
            "Label": launchAgentLabel,
            "ProgramArguments": [execPath],
            "RunAtLoad": true,
            "KeepAlive": false
        ]
        do {
            let dir = launchAgentURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try data.write(to: launchAgentURL)
        } catch {
            // Ignore write errors silently
        }
    }

    private func removeLaunchAgent() {
        try? FileManager.default.removeItem(at: launchAgentURL)
    }
}
