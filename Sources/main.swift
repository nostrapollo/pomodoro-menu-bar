import AppKit
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, UNUserNotificationCenterDelegate {

    private var statusItem: NSStatusItem!
    private var menu: NSMenu!
    private var tickTimer: Timer?
    private var clickTimer: Timer?

    private let defaults = UserDefaults.standard
    private var engine: PomodoroEngine!

    // MARK: - Persistence

    private var config: PomodoroConfig {
        get {
            PomodoroConfig(
                focusMinutes: defaults.object(forKey: "focusMinutes") as? Int ?? 25,
                shortBreakMinutes: defaults.object(forKey: "shortBreakMinutes") as? Int ?? 5,
                longBreakMinutes: defaults.object(forKey: "longBreakMinutes") as? Int ?? 15
            )
        }
        set {
            defaults.set(newValue.focusMinutes, forKey: "focusMinutes")
            defaults.set(newValue.shortBreakMinutes, forKey: "shortBreakMinutes")
            defaults.set(newValue.longBreakMinutes, forKey: "longBreakMinutes")
            engine.config = newValue
        }
    }

    // Daily session counter, resets when the date changes.
    private var sessionsToday: Int {
        get {
            guard defaults.string(forKey: "sessionsDate") == Self.todayKey() else { return 0 }
            return defaults.integer(forKey: "sessionsCount")
        }
        set {
            defaults.set(Self.todayKey(), forKey: "sessionsDate")
            defaults.set(newValue, forKey: "sessionsCount")
        }
    }

    private static func todayKey() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        engine = PomodoroEngine(config: config, completedFocusSessions: sessionsToday)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        menu = NSMenu()
        menu.delegate = self
        // The menu is not permanently attached: clicks go to our action so we
        // can tell single clicks (open menu) from double clicks (restart timer).
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(statusItemClicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        UNUserNotificationCenter.current().delegate = self
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }

        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        tickTimer = timer

        updateTitle()
    }

    // MARK: - Status item clicks

    @objc private func statusItemClicked() {
        guard let event = NSApp.currentEvent else { return }

        // Right-click opens the menu immediately.
        if event.type == .rightMouseUp {
            clickTimer?.invalidate()
            clickTimer = nil
            showMenu()
            return
        }

        if event.clickCount >= 2 {
            // Double click: cancel the pending menu and restart the timer.
            clickTimer?.invalidate()
            clickTimer = nil
            restart()
        } else {
            // Single click: wait out the double-click interval before opening
            // the menu, in case a second click turns this into a restart.
            clickTimer?.invalidate()
            clickTimer = Timer.scheduledTimer(withTimeInterval: NSEvent.doubleClickInterval, repeats: false) { [weak self] _ in
                self?.clickTimer = nil
                self?.showMenu()
            }
        }
    }

    private func showMenu() {
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
    }

    func menuDidClose(_ menu: NSMenu) {
        // Detach so the next click reaches our action instead of the menu.
        statusItem.menu = nil
    }

    // MARK: - Timer actions

    @objc private func startFocus() {
        engine.start(.focus)
        updateTitle()
    }

    @objc private func pause() {
        engine.pause()
        updateTitle()
    }

    @objc private func resume() {
        engine.resume()
        updateTitle()
    }

    @objc private func restart() {
        engine.restart()
        updateTitle()
    }

    @objc private func skip() {
        handle(completion: engine.skip())
        updateTitle()
    }

    @objc private func reset() {
        engine.reset()
        updateTitle()
    }

    private func tick() {
        handle(completion: engine.tick())
        updateTitle()
    }

    private func handle(completion: PhaseCompletion?) {
        switch completion {
        case .focusCompleted(let startedBreak, counted: true):
            sessionsToday = engine.completedFocusSessions
            let minutes = startedBreak == .longBreak ? engine.config.longBreakMinutes : engine.config.shortBreakMinutes
            notify(title: "Focus session complete 🍅",
                   body: startedBreak == .longBreak
                        ? "Great work — take a \(minutes)-minute long break."
                        : "Take a \(minutes)-minute break.")
        case .breakCompleted:
            notify(title: "Break's over ☕️",
                   body: "Ready for another \(engine.config.focusMinutes)-minute focus session?")
        case .focusCompleted(_, counted: false), nil:
            break // Skips are silent.
        }
    }

    // MARK: - Notifications

    private func notify(title: String, body: String) {
        NSSound(named: "Glass")?.play()
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    // MARK: - Status item title

    private func updateTitle() {
        statusItem.button?.attributedTitle = NSAttributedString(
            string: engine.statusText(),
            attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)]
        )
    }

    // MARK: - Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let status: String
        switch engine.runState {
        case .idle: status = "Ready to focus (\(engine.config.focusMinutes) min)"
        case .running: status = "\(engine.phase.label) — \(TimeFormatting.clock(engine.remaining())) left"
        case .paused: status = "\(engine.phase.label) paused — \(TimeFormatting.clock(engine.remaining())) left"
        }
        menu.addItem(disabled(status))
        menu.addItem(disabled("Sessions today: \(sessionsToday)"))
        menu.addItem(.separator())

        switch engine.runState {
        case .idle:
            menu.addItem(item("Start Focus", #selector(startFocus), key: "s"))
        case .running:
            menu.addItem(item("Pause", #selector(pause), key: "p"))
        case .paused:
            menu.addItem(item("Resume", #selector(resume), key: "p"))
        }

        if engine.runState != .idle {
            menu.addItem(item(engine.phase == .focus ? "Skip to Break" : "Skip Break", #selector(skip)))
            menu.addItem(item("Restart \(engine.phase.label) (double-click 🍅)", #selector(restart)))
            menu.addItem(item("Reset", #selector(reset), key: "r"))
        }

        menu.addItem(.separator())
        menu.addItem(durationsMenu(title: "Focus Duration", options: [15, 20, 25, 30, 45, 50],
                                   current: engine.config.focusMinutes, action: #selector(setFocusDuration(_:))))
        menu.addItem(durationsMenu(title: "Break Duration", options: [3, 5, 10],
                                   current: engine.config.shortBreakMinutes, action: #selector(setShortBreakDuration(_:))))
        menu.addItem(durationsMenu(title: "Long Break Duration", options: [10, 15, 20, 30],
                                   current: engine.config.longBreakMinutes, action: #selector(setLongBreakDuration(_:))))

        menu.addItem(.separator())
        menu.addItem(item("Quit Pomodoro", #selector(quit), key: "q"))
    }

    private func disabled(_ title: String) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        i.isEnabled = false
        return i
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = self
        return i
    }

    private func durationsMenu(title: String, options: [Int], current: Int, action: Selector) -> NSMenuItem {
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        for minutes in options {
            let i = NSMenuItem(title: "\(minutes) minutes", action: action, keyEquivalent: "")
            i.target = self
            i.tag = minutes
            i.state = minutes == current ? .on : .off
            submenu.addItem(i)
        }
        parent.submenu = submenu
        return parent
    }

    @objc private func setFocusDuration(_ sender: NSMenuItem) {
        var updated = config
        updated.focusMinutes = sender.tag
        config = updated
        updateTitle()
    }

    @objc private func setShortBreakDuration(_ sender: NSMenuItem) {
        var updated = config
        updated.shortBreakMinutes = sender.tag
        config = updated
    }

    @objc private func setLongBreakDuration(_ sender: NSMenuItem) {
        var updated = config
        updated.longBreakMinutes = sender.tag
        config = updated
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
