import CoreGraphics
import Foundation

/// Watches for display connect/disconnect events and drives the auto-disable /
/// failsafe policy. Uses CGDisplayRegisterReconfigurationCallback (per-display
/// flags, no AppKit run-loop assumption) and debounces the bursty events.
///
/// Auto-disable is keyed on *transitions* in the external-display count, not on
/// every reconfiguration. This is deliberate: the app's own enable/disable
/// calls fire reconfiguration events too, and re-running auto-disable on those
/// was the feedback loop that made the built-in impossible to keep on while an
/// external was connected.
final class DisplayWatcher {

    private let controller: DisplayController
    private let debounceInterval: TimeInterval = 0.5
    private var pendingWork: DispatchWorkItem?

    /// Previous external-display count, so we can detect a genuinely new
    /// connection. Starts at -1 so the first evaluation with an external present
    /// counts as a new connection (auto-disable at launch).
    private var lastExternalCount = -1

    /// Set by a manual menu action so the reconfiguration it triggers doesn't
    /// get treated as a new connection and auto-disable the built-in.
    private var suppressAutoDisableOnce = false

    /// Called after each debounced evaluation so the UI can refresh.
    var onStateChange: (() -> Void)?

    /// Supplies the current auto-disable preference at evaluation time.
    var autoDisableEnabled: () -> Bool = { true }

    init(controller: DisplayController) {
        self.controller = controller
    }

    func start() {
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        CGDisplayRegisterReconfigurationCallback(Self.reconfigCallback, ctx)
    }

    func stop() {
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        CGDisplayRemoveReconfigurationCallback(Self.reconfigCallback, ctx)
        pendingWork?.cancel()
    }

    /// Tell the watcher the next reconfiguration comes from a manual toggle, so
    /// it should not auto-disable in response.
    func noteManualChange() {
        suppressAutoDisableOnce = true
    }

    /// Apply the policy. Failsafe always runs; auto-disable only on a new
    /// external connection and only when not suppressed by a manual action.
    func evaluate() {
        let externals = controller.externalActiveCount()
        let suppress = suppressAutoDisableOnce
        suppressAutoDisableOnce = false

        if externals == 0 {
            // Failsafe: with no external present the built-in must be on, or the
            // machine has no active screen at all.
            if let builtin = controller.cachedBuiltinID ?? controller.builtinDisplayID(),
               !controller.isActive(builtin) {
                controller.setDisplay(builtin, enabled: true)
            }
        } else if autoDisableEnabled(), !suppress, externals > lastExternalCount {
            // A new external just connected -> auto-disable the built-in.
            if let builtin = controller.builtinDisplayID(), controller.isActive(builtin) {
                controller.setDisplay(builtin, enabled: false)
            }
        }

        lastExternalCount = externals
        onStateChange?()
    }

    // MARK: - Debounce

    private func scheduleEvaluation() {
        pendingWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.evaluate() }
        pendingWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + debounceInterval, execute: work)
    }

    // MARK: - CG callback

    private static let reconfigCallback: CGDisplayReconfigurationCallBack = {
        _, _, userInfo in
        guard let userInfo else { return }
        let watcher = Unmanaged<DisplayWatcher>.fromOpaque(userInfo).takeUnretainedValue()
        DispatchQueue.main.async {
            watcher.scheduleEvaluation()
        }
    }
}
