import Foundation

/// All time-dependent behavior runs against a fixed reference date so results
/// don't depend on when the tests execute.
func runPomodoroEngineTests() {
    print("PomodoroEngine")
    let t0 = Date(timeIntervalSince1970: 1_750_000_000)

    func makeEngine(sessions: Int = 0) -> PomodoroEngine {
        PomodoroEngine(config: PomodoroConfig(), completedFocusSessions: sessions)
    }

    // MARK: Initial state

    TestRunner.test("starts idle on focus with the full duration remaining") {
        let engine = makeEngine()
        TestRunner.expectEqual(engine.phase, .focus)
        TestRunner.expectEqual(engine.runState, .idle)
        TestRunner.expectEqual(engine.remaining(at: t0), 25 * 60)
    }

    // MARK: Running

    TestRunner.test("countdown is deadline-based, not tick-based") {
        let engine = makeEngine()
        engine.start(.focus, at: t0)
        // No matter how irregular the ticks, remaining derives from the deadline.
        TestRunner.expectEqual(engine.remaining(at: t0.addingTimeInterval(60)), 24 * 60)
        TestRunner.expectEqual(engine.remaining(at: t0.addingTimeInterval(1000)), 25 * 60 - 1000)
    }

    TestRunner.test("remaining never goes below zero") {
        let engine = makeEngine()
        engine.start(.focus, at: t0)
        TestRunner.expectEqual(engine.remaining(at: t0.addingTimeInterval(30 * 60)), 0)
    }

    // MARK: Pause / resume

    TestRunner.test("pause freezes the countdown while wall time advances") {
        let engine = makeEngine()
        engine.start(.focus, at: t0)
        engine.pause(at: t0.addingTimeInterval(5 * 60))
        TestRunner.expectEqual(engine.runState, .paused)
        TestRunner.expectEqual(engine.remaining(at: t0.addingTimeInterval(60 * 60)), 20 * 60)
    }

    TestRunner.test("resume continues from the frozen remaining time") {
        let engine = makeEngine()
        engine.start(.focus, at: t0)
        engine.pause(at: t0.addingTimeInterval(5 * 60))
        let resumeAt = t0.addingTimeInterval(60 * 60)
        engine.resume(at: resumeAt)
        TestRunner.expectEqual(engine.remaining(at: resumeAt.addingTimeInterval(60)), 19 * 60)
    }

    TestRunner.test("pause is a no-op unless running, resume unless paused") {
        let engine = makeEngine()
        engine.pause(at: t0)
        TestRunner.expectEqual(engine.runState, .idle)
        engine.resume(at: t0)
        TestRunner.expectEqual(engine.runState, .idle)
    }

    // MARK: Tick and phase completion

    TestRunner.test("tick before the deadline reports nothing") {
        let engine = makeEngine()
        engine.start(.focus, at: t0)
        TestRunner.expect(engine.tick(at: t0.addingTimeInterval(10)) == nil)
    }

    TestRunner.test("focus completion auto-starts a short break") {
        let engine = makeEngine()
        engine.start(.focus, at: t0)
        let done = engine.tick(at: t0.addingTimeInterval(25 * 60))
        TestRunner.expectEqual(done, .focusCompleted(startedBreak: .shortBreak, counted: true))
        TestRunner.expectEqual(engine.phase, .shortBreak)
        TestRunner.expectEqual(engine.runState, .running)
        TestRunner.expectEqual(engine.completedFocusSessions, 1)
    }

    TestRunner.test("every 4th completed session starts a long break") {
        let engine = makeEngine(sessions: 3)
        engine.start(.focus, at: t0)
        let done = engine.tick(at: t0.addingTimeInterval(25 * 60))
        TestRunner.expectEqual(done, .focusCompleted(startedBreak: .longBreak, counted: true))
        TestRunner.expectEqual(engine.remaining(at: t0.addingTimeInterval(25 * 60)), 15 * 60)
    }

    TestRunner.test("break completion returns to idle focus, ready but not started") {
        let engine = makeEngine()
        engine.start(.shortBreak, at: t0)
        let done = engine.tick(at: t0.addingTimeInterval(5 * 60))
        TestRunner.expectEqual(done, .breakCompleted)
        TestRunner.expectEqual(engine.phase, .focus)
        TestRunner.expectEqual(engine.runState, .idle)
    }

    TestRunner.test("tick does nothing while idle or paused") {
        let engine = makeEngine()
        TestRunner.expect(engine.tick(at: t0) == nil)
        engine.start(.focus, at: t0)
        engine.pause(at: t0.addingTimeInterval(10))
        TestRunner.expect(engine.tick(at: t0.addingTimeInterval(26 * 60)) == nil)
    }

    // MARK: Skip

    TestRunner.test("skipping focus starts a break but does not count the session") {
        let engine = makeEngine()
        engine.start(.focus, at: t0)
        let done = engine.skip(at: t0.addingTimeInterval(60))
        TestRunner.expectEqual(done, .focusCompleted(startedBreak: .shortBreak, counted: false))
        TestRunner.expectEqual(engine.completedFocusSessions, 0)
        TestRunner.expectEqual(engine.runState, .running)
    }

    TestRunner.test("skipping a break returns to idle focus") {
        let engine = makeEngine()
        engine.start(.longBreak, at: t0)
        TestRunner.expectEqual(engine.skip(at: t0.addingTimeInterval(60)), .breakCompleted)
        TestRunner.expectEqual(engine.phase, .focus)
        TestRunner.expectEqual(engine.runState, .idle)
    }

    TestRunner.test("skip is a no-op while idle") {
        let engine = makeEngine()
        TestRunner.expect(engine.skip(at: t0) == nil)
        TestRunner.expectEqual(engine.runState, .idle)
    }

    // MARK: Restart / reset

    TestRunner.test("restart refills the current phase to its full duration") {
        let engine = makeEngine()
        engine.start(.focus, at: t0)
        engine.restart(at: t0.addingTimeInterval(10 * 60))
        TestRunner.expectEqual(engine.remaining(at: t0.addingTimeInterval(10 * 60)), 25 * 60)
    }

    TestRunner.test("restart while idle starts a fresh focus session") {
        let engine = makeEngine()
        engine.restart(at: t0)
        TestRunner.expectEqual(engine.runState, .running)
        TestRunner.expectEqual(engine.phase, .focus)
    }

    TestRunner.test("reset returns to idle focus from any state") {
        let engine = makeEngine()
        engine.start(.longBreak, at: t0)
        engine.pause(at: t0.addingTimeInterval(60))
        engine.reset()
        TestRunner.expectEqual(engine.phase, .focus)
        TestRunner.expectEqual(engine.runState, .idle)
    }

    // MARK: Config

    TestRunner.test("config changes apply to the idle countdown immediately") {
        let engine = makeEngine()
        engine.config.focusMinutes = 50
        TestRunner.expectEqual(engine.remaining(at: t0), 50 * 60)
    }

    // MARK: Status text

    TestRunner.test("status text shows phase symbol and live countdown") {
        let engine = makeEngine()
        TestRunner.expectEqual(engine.statusText(at: t0), "🍅")
        engine.start(.focus, at: t0)
        TestRunner.expectEqual(engine.statusText(at: t0.addingTimeInterval(1)), "🍅 24:59")
        engine.pause(at: t0.addingTimeInterval(1))
        TestRunner.expectEqual(engine.statusText(at: t0.addingTimeInterval(500)), "🍅 ⏸ 24:59")
        engine.reset()
        engine.start(.shortBreak, at: t0)
        TestRunner.expectEqual(engine.statusText(at: t0), "☕️ 5:00")
    }
}

func runTimeFormattingTests() {
    print("TimeFormatting")

    TestRunner.test("formats minutes and zero-padded seconds") {
        TestRunner.expectEqual(TimeFormatting.clock(25 * 60), "25:00")
        TestRunner.expectEqual(TimeFormatting.clock(61), "1:01")
        TestRunner.expectEqual(TimeFormatting.clock(0), "0:00")
    }

    TestRunner.test("rounds partial seconds up, never showing 0:00 early") {
        TestRunner.expectEqual(TimeFormatting.clock(59.2), "1:00")
        TestRunner.expectEqual(TimeFormatting.clock(0.4), "0:01")
    }

    TestRunner.test("clamps negative intervals to zero") {
        TestRunner.expectEqual(TimeFormatting.clock(-5), "0:00")
    }
}
