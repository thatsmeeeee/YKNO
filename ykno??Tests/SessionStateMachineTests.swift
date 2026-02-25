import XCTest
@testable import ykno__

// MARK: - SessionStateMachine Tests

final class SessionStateMachineTests: XCTestCase {

    // MARK: Valid transitions — idle

    func test_idle_to_preparing_succeeds() {
        var sm = SessionStateMachine()
        XCTAssertTrue(sm.transition(to: .preparing))
        XCTAssertEqual(sm.current, .preparing)
    }

    // MARK: Valid transitions — preparing

    func test_preparing_to_running_succeeds() {
        var sm = makeInState(.preparing)
        XCTAssertTrue(sm.transition(to: .running))
        XCTAssertEqual(sm.current, .running)
    }

    func test_preparing_to_idle_succeeds() {
        var sm = makeInState(.preparing)
        XCTAssertTrue(sm.transition(to: .idle))
        XCTAssertEqual(sm.current, .idle)
    }

    func test_preparing_to_failed_succeeds() {
        var sm = makeInState(.preparing)
        XCTAssertTrue(sm.transition(to: .failed))
        XCTAssertEqual(sm.current, .failed)
    }

    func test_preparing_to_aborted_succeeds() {
        var sm = makeInState(.preparing)
        XCTAssertTrue(sm.transition(to: .aborted))
        XCTAssertEqual(sm.current, .aborted)
    }

    // MARK: Valid transitions — running

    func test_running_to_completed_succeeds() {
        var sm = makeInState(.running)
        XCTAssertTrue(sm.transition(to: .completed))
        XCTAssertEqual(sm.current, .completed)
    }

    func test_running_to_aborted_succeeds() {
        var sm = makeInState(.running)
        XCTAssertTrue(sm.transition(to: .aborted))
        XCTAssertEqual(sm.current, .aborted)
    }

    func test_running_to_failed_succeeds() {
        var sm = makeInState(.running)
        XCTAssertTrue(sm.transition(to: .failed))
        XCTAssertEqual(sm.current, .failed)
    }

    // MARK: Valid transitions — terminal states → restart

    func test_completed_to_idle_succeeds() {
        var sm = makeInState(.completed)
        XCTAssertTrue(sm.transition(to: .idle))
        XCTAssertEqual(sm.current, .idle)
    }

    func test_completed_to_preparing_succeeds() {
        var sm = makeInState(.completed)
        XCTAssertTrue(sm.transition(to: .preparing))
        XCTAssertEqual(sm.current, .preparing)
    }

    func test_aborted_to_idle_succeeds() {
        var sm = makeInState(.aborted)
        XCTAssertTrue(sm.transition(to: .idle))
        XCTAssertEqual(sm.current, .idle)
    }

    func test_aborted_to_preparing_succeeds() {
        var sm = makeInState(.aborted)
        XCTAssertTrue(sm.transition(to: .preparing))
        XCTAssertEqual(sm.current, .preparing)
    }

    func test_failed_to_idle_succeeds() {
        var sm = makeInState(.failed)
        XCTAssertTrue(sm.transition(to: .idle))
        XCTAssertEqual(sm.current, .idle)
    }

    func test_failed_to_preparing_succeeds() {
        var sm = makeInState(.failed)
        XCTAssertTrue(sm.transition(to: .preparing))
        XCTAssertEqual(sm.current, .preparing)
    }

    // MARK: Invalid transitions — state unchanged on failure

    func test_idle_to_running_fails_stateUnchanged() {
        var sm = SessionStateMachine()
        XCTAssertFalse(sm.transition(to: .running))
        XCTAssertEqual(sm.current, .idle)
    }

    func test_idle_to_completed_fails() {
        var sm = SessionStateMachine()
        XCTAssertFalse(sm.transition(to: .completed))
        XCTAssertEqual(sm.current, .idle)
    }

    func test_idle_to_aborted_fails() {
        var sm = SessionStateMachine()
        XCTAssertFalse(sm.transition(to: .aborted))
        XCTAssertEqual(sm.current, .idle)
    }

    func test_idle_to_failed_fails() {
        var sm = SessionStateMachine()
        XCTAssertFalse(sm.transition(to: .failed))
        XCTAssertEqual(sm.current, .idle)
    }

    func test_running_to_idle_fails_stateUnchanged() {
        var sm = makeInState(.running)
        XCTAssertFalse(sm.transition(to: .idle))
        XCTAssertEqual(sm.current, .running)
    }

    func test_running_to_preparing_fails() {
        var sm = makeInState(.running)
        XCTAssertFalse(sm.transition(to: .preparing))
        XCTAssertEqual(sm.current, .running)
    }

    func test_completed_to_running_fails() {
        var sm = makeInState(.completed)
        XCTAssertFalse(sm.transition(to: .running))
        XCTAssertEqual(sm.current, .completed)
    }

    func test_completed_to_aborted_fails() {
        var sm = makeInState(.completed)
        XCTAssertFalse(sm.transition(to: .aborted))
        XCTAssertEqual(sm.current, .completed)
    }

    func test_aborted_to_running_fails() {
        var sm = makeInState(.aborted)
        XCTAssertFalse(sm.transition(to: .running))
        XCTAssertEqual(sm.current, .aborted)
    }

    func test_aborted_to_completed_fails() {
        var sm = makeInState(.aborted)
        XCTAssertFalse(sm.transition(to: .completed))
        XCTAssertEqual(sm.current, .aborted)
    }

    func test_failed_to_running_fails() {
        var sm = makeInState(.failed)
        XCTAssertFalse(sm.transition(to: .running))
        XCTAssertEqual(sm.current, .failed)
    }

    // MARK: forceSet — bypasses transition table

    func test_forceSet_idleTo_running_bypasses_table() {
        var sm = SessionStateMachine()
        // idle → running is invalid via transition(), but forceSet must succeed
        sm.forceSet(.running)
        XCTAssertEqual(sm.current, .running)
    }

    func test_forceSet_idleTo_completed_bypasses_table() {
        var sm = SessionStateMachine()
        sm.forceSet(.completed)
        XCTAssertEqual(sm.current, .completed)
    }

    func test_forceSet_runningTo_idle_bypasses_table() {
        var sm = makeInState(.running)
        sm.forceSet(.idle)
        XCTAssertEqual(sm.current, .idle)
    }

    // MARK: Initial state

    func test_initialState_is_idle() {
        let sm = SessionStateMachine()
        XCTAssertEqual(sm.current, .idle)
    }

    // MARK: Self-loop rejection

    func test_idle_to_idle_fails() {
        var sm = SessionStateMachine()
        XCTAssertFalse(sm.transition(to: .idle))
        XCTAssertEqual(sm.current, .idle)
    }

    func test_running_to_running_fails() {
        var sm = makeInState(.running)
        XCTAssertFalse(sm.transition(to: .running))
        XCTAssertEqual(sm.current, .running)
    }

    // MARK: Helpers

    /// Builds a machine in the requested state using forceSet (bypasses table).
    private func makeInState(_ state: SessionState) -> SessionStateMachine {
        var sm = SessionStateMachine()
        sm.forceSet(state)
        return sm
    }
}
