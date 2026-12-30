import Foundation

public enum MotionEvent: Equatable, Sendable {
    case step, takeoff, landing, contact, fade
}

/// One clock for the committed move, including the camera. Scene frames may be
/// dropped. The deadline also releases input if the renderer stops ticking.
@MainActor
public final class MotionPlayback {
    public enum End: Sendable { case completed, skip, cancel }
    public let id = UUID()
    public let plan: GrunwaldMotion
    public private(set) var end: End?
    private let emit: (MotionEvent) -> Void
    private let render: (GrunwaldMotion.Frame) -> Void
    private var next = 0
    private var start: ContinuousClock.Instant?
    private var deadline: Task<Void, Never>?
    private var waiter: CheckedContinuation<Void, Never>?

    public init(_ plan: GrunwaldMotion, emit: @escaping (MotionEvent) -> Void,
                render: @escaping (GrunwaldMotion.Frame) -> Void) {
        self.plan = plan
        self.emit = emit
        self.render = render
    }

    public func play(from start: ContinuousClock.Instant) async {
        guard end == nil, self.start == nil else { return }
        self.start = start
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                waiter = continuation
                if Task.isCancelled { finish(.cancel); return }
                let limit = start.advanced(by: .seconds(plan.unlock))
                deadline = Task { [weak self] in
                    do { try await Task.sleep(until: limit, tolerance: .zero, clock: .continuous) }
                    catch { return }
                    if let self { advance(to: plan.unlock) }
                }
                update()
            }
        } onCancel: {
            Task { @MainActor in self.finish(.cancel) }
        }
    }

    public func update() {
        guard let start, end == nil else { return }
        let elapsed = start.duration(to: .now).components
        advance(to: Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18)
    }

    public func completeImmediately() { advance(to: plan.unlock) }

    func advance(to time: Double) {
        guard end == nil else { return }
        var sample = time
        while next < plan.events.count, plan.events[next].time <= time {
            let cue = plan.events[next]
            next += 1
            // A late tick still shows the measured impact once. The next
            // tick catches up to the clock, without extending the move.
            if cue.event == .contact { sample = cue.time }
            if cue.event == .fade { sample = time }
            emit(cue.event)
            guard end == nil else { return }
        }
        if time >= plan.unlock { finish(.completed) }
        else { render(plan.frame(at: sample)) }
    }

    public func finish(_ reason: End) {
        guard end == nil else { return }
        end = reason
        deadline?.cancel()
        deadline = nil
        render(plan.frame(at: plan.unlock))
        waiter?.resume()
        waiter = nil
    }
}
