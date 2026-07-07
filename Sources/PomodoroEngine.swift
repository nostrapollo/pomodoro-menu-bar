import Foundation

enum Phase: Equatable {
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

enum RunState: Equatable { case idle, running, paused }

struct PomodoroConfig: Equatable {
    var focusMinutes = 25
    var shortBreakMinutes = 5
    var longBreakMinutes = 15
    var sessionsUntilLongBreak = 4

    func duration(for phase: Phase) -> TimeInterval {
        switch phase {
        case .focus: return TimeInterval(focusMinutes * 60)
        case .shortBreak: return TimeInterval(shortBreakMinutes * 60)
        case .longBreak: return TimeInterval(longBreakMinutes * 60)
        }
    }
}

/// Reported when a phase ends, so the UI layer can notify and persist.
enum PhaseCompletion: Equatable {
    /// `counted` is false when the focus session was skipped rather than finished.
    case focusCompleted(startedBreak: Phase, counted: Bool)
    case breakCompleted
}

/// The pomodoro state machine. Pure logic with an injectable clock — no
/// AppKit, no timers, no persistence — so it can be unit tested directly.
/// Deadline-based (`endDate`) rather than decrement-based, so countdowns
/// never drift regardless of how often the owner ticks it.
final class PomodoroEngine {
    var config: PomodoroConfig

    private(set) var phase: Phase = .focus
    private(set) var runState: RunState = .idle
    /// Drives the long-break cadence; seed from persistence at launch.
    private(set) var completedFocusSessions: Int

    private var endDate: Date?
    private var pausedRemaining: TimeInterval?

    init(config: PomodoroConfig = PomodoroConfig(), completedFocusSessions: Int = 0) {
        self.config = config
        self.completedFocusSessions = completedFocusSessions
    }

    func remaining(at now: Date = Date()) -> TimeInterval {
        switch runState {
        case .idle: return config.duration(for: phase)
        case .running: return max(0, endDate?.timeIntervalSince(now) ?? 0)
        case .paused: return pausedRemaining ?? 0
        }
    }

    func start(_ newPhase: Phase, at now: Date = Date()) {
        phase = newPhase
        endDate = now.addingTimeInterval(config.duration(for: newPhase))
        pausedRemaining = nil
        runState = .running
    }

    /// Restarts the current phase from its full duration.
    /// When idle, this starts a fresh focus session.
    func restart(at now: Date = Date()) {
        start(phase, at: now)
    }

    func pause(at now: Date = Date()) {
        guard runState == .running else { return }
        pausedRemaining = remaining(at: now)
        endDate = nil
        runState = .paused
    }

    func resume(at now: Date = Date()) {
        guard runState == .paused else { return }
        endDate = now.addingTimeInterval(pausedRemaining ?? 0)
        pausedRemaining = nil
        runState = .running
    }

    func reset() {
        phase = .focus
        runState = .idle
        endDate = nil
        pausedRemaining = nil
    }

    /// Call periodically while running; returns a completion when the current
    /// phase's deadline has passed (and advances to the next phase).
    @discardableResult
    func tick(at now: Date = Date()) -> PhaseCompletion? {
        guard runState == .running, remaining(at: now) <= 0 else { return nil }
        return completeCurrentPhase(skipped: false, at: now)
    }

    /// Ends the current phase early. Skipped focus sessions don't count
    /// toward the long-break cycle.
    @discardableResult
    func skip(at now: Date = Date()) -> PhaseCompletion? {
        guard runState != .idle else { return nil }
        return completeCurrentPhase(skipped: true, at: now)
    }

    private func completeCurrentPhase(skipped: Bool, at now: Date) -> PhaseCompletion {
        switch phase {
        case .focus:
            if skipped {
                start(.shortBreak, at: now)
                return .focusCompleted(startedBreak: .shortBreak, counted: false)
            }
            completedFocusSessions += 1
            let isLongBreak = completedFocusSessions % config.sessionsUntilLongBreak == 0
            let nextBreak: Phase = isLongBreak ? .longBreak : .shortBreak
            start(nextBreak, at: now)
            return .focusCompleted(startedBreak: nextBreak, counted: true)
        case .shortBreak, .longBreak:
            phase = .focus
            runState = .idle
            endDate = nil
            pausedRemaining = nil
            return .breakCompleted
        }
    }

    /// Menu bar text, e.g. "🍅 24:59", "☕️ 4:59", "🍅 ⏸ 12:30", or "🍅" when idle.
    func statusText(at now: Date = Date()) -> String {
        switch runState {
        case .idle: return phase.symbol
        case .running: return "\(phase.symbol) \(TimeFormatting.clock(remaining(at: now)))"
        case .paused: return "\(phase.symbol) ⏸ \(TimeFormatting.clock(remaining(at: now)))"
        }
    }
}

enum TimeFormatting {
    /// "25:00", "4:59". Rounds up so a running timer shows the full duration
    /// for its first second and never displays 0:00 while time remains.
    static func clock(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval.rounded(.up)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
