import AppKit
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, UNUserNotificationCenterDelegate {

    enum Phase {
        case focus, shortBreak, longBreak

        var label: String {
            switch self {
            case .focus: return "Focus"
            case .shortBreak: return "Break"
            case .longBreak: return "Long break"
            }
        }

        var symbol: String {
            switch self {
            case .focus: return "🍅"
            case .shortBreak, .longBreak: return "☕️"
            }
        }
    }

    enum RunState { case idle, running, paused }

    private var statusItem: NSStatusItem!
    private var menu: NSMenu!
    private var tickTimer: Timer?
    private var clickTimer: Timer?

    private var phase: Phase = .focus
    private var runState: RunState = .idle
    private var endDate: Date?
    private var pausedRemaining: TimeInterval?

    private let defaults = UserDefaults.standard
    private let sessionsUntilLongBreak = 4

    // MARK: - Settings (persisted)

    private var focusMinutes: Int {
        get { defaults.object(forKey: "focusMinutes") as? Int ?? 25 }
        set { defaults.set(newValue, forKey: "focusMinutes") }
    }

    private var shortBreakMinutes: Int {
        get { defaults.object(forKey: "shortBreakMinutes") as? Int ?? 5 }
        set { defaults.set(newValue, forKey: "shortBreakMinutes") }
    }

    private var longBreakMinutes: Int {
        get { defaults.object(forKey: "longBreakMinutes") as? Int ?? 15 }
        set { defaults.set(newValue, forKey: "longBreakMinutes") }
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

    /// Restarts the current phase from its full duration (double-click).
    /// When idle, this kicks off a fresh focus session.
    @objc private func restart() {
        start(phase)
    }

    // MARK: - Engine

    private func duration(for phase: Phase) -> TimeInterval {
        switch phase {
        case .focus: return TimeInterval(focusMinutes * 60)
        case .shortBreak: return TimeInterval(shortBreakMinutes * 60)
        case .longBreak: return TimeInterval(longBreakMinutes * 60)
        }
    }

    private var remaining: TimeInterval {
        switch runState {
        case .idle: return duration(for: phase)
        case .running: return max(0, endDate?.timeIntervalSinceNow ?? 0)
        case .paused: return pausedRemaining ?? 0
        }
    }

    private func start(_ newPhase: Phase) {
        phase = newPhase
        endDate = Date().addingTimeInterval(duration(for: newPhase))
        pausedRemaining = nil
        runState = .running
        updateTitle()
    }

    @objc private func startFocus() { start(.focus) }

    @objc private func pause() {
        guard runState == .running else { return }
        pausedRemaining = remaining
        endDate = nil
        runState = .paused
        updateTitle()
    }

    @objc private func resume() {
        guard runState == .paused else { return }
        endDate = Date().addingTimeInterval(pausedRemaining ?? 0)
        pausedRemaining = nil
        runState = .running
        updateTitle()
    }

    @objc private func skip() {
        completeCurrentPhase(skipped: true)
    }

    @objc private func reset() {
        runState = .idle
        phase = .focus
        endDate = nil
        pausedRemaining = nil
        updateTitle()
    }

    private func tick() {
        guard runState == .running else { return }
        if remaining <= 0 {
            completeCurrentPhase(skipped: false)
        } else {
            updateTitle()
        }
    }

    private func completeCurrentPhase(skipped: Bool) {
        switch phase {
        case .focus:
            if !skipped {
                sessionsToday += 1
                let isLong = sessionsToday % sessionsUntilLongBreak == 0
                notify(title: "Focus session complete 🍅",
                       body: isLong ? "Great work — take a \(longBreakMinutes)-minute long break."
                                    : "Take a \(shortBreakMinutes)-minute break.")
                start(isLong ? .longBreak : .shortBreak)
            } else {
                // A skipped focus session doesn't count toward the long-break cycle.
                start(.shortBreak)
            }
        case .shortBreak, .longBreak:
            if !skipped {
                notify(title: "Break's over ☕️",
                       body: "Ready for another \(focusMinutes)-minute focus session?")
            }
            phase = .focus
            runState = .idle
            endDate = nil
            pausedRemaining = nil
        }
        updateTitle()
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

    private func format(_ interval: TimeInterval) -> String {
        let total = Int(interval.rounded(.up))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private func updateTitle() {
        var text = phase.symbol
        switch runState {
        case .idle: break
        case .running: text += " " + format(remaining)
        case .paused: text += " ⏸ " + format(remaining)
        }
        statusItem.button?.attributedTitle = NSAttributedString(
            string: text,
            attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)]
        )
    }

    // MARK: - Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let status: String
        switch runState {
        case .idle: status = "Ready to focus (\(focusMinutes) min)"
        case .running: status = "\(phase.label) — \(format(remaining)) left"
        case .paused: status = "\(phase.label) paused — \(format(remaining)) left"
        }
        menu.addItem(disabled(status))
        menu.addItem(disabled("Sessions today: \(sessionsToday)"))
        menu.addItem(.separator())

        switch runState {
        case .idle:
            menu.addItem(item("Start Focus", #selector(startFocus), key: "s"))
        case .running:
            menu.addItem(item("Pause", #selector(pause), key: "p"))
        case .paused:
            menu.addItem(item("Resume", #selector(resume), key: "p"))
        }

        if runState != .idle {
            menu.addItem(item(phase == .focus ? "Skip to Break" : "Skip Break", #selector(skip)))
            menu.addItem(item("Restart \(phase.label) (double-click 🍅)", #selector(restart)))
            menu.addItem(item("Reset", #selector(reset), key: "r"))
        }

        menu.addItem(.separator())
        menu.addItem(durationsMenu(title: "Focus Duration", options: [15, 20, 25, 30, 45, 50],
                                   current: focusMinutes, action: #selector(setFocusDuration(_:))))
        menu.addItem(durationsMenu(title: "Break Duration", options: [3, 5, 10],
                                   current: shortBreakMinutes, action: #selector(setShortBreakDuration(_:))))
        menu.addItem(durationsMenu(title: "Long Break Duration", options: [10, 15, 20, 30],
                                   current: longBreakMinutes, action: #selector(setLongBreakDuration(_:))))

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
        focusMinutes = sender.tag
        if runState == .idle { updateTitle() }
    }

    @objc private func setShortBreakDuration(_ sender: NSMenuItem) {
        shortBreakMinutes = sender.tag
    }

    @objc private func setLongBreakDuration(_ sender: NSMenuItem) {
        longBreakMinutes = sender.tag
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
