import CoreGraphics
import Foundation

/// Watches for display connect/disconnect events and drives the auto-disable /
/// failsafe policy. Uses CGDisplayRegisterReconfigurationCallback as the source
/// of truth (per-display flags, fires without an AppKit run-loop assumption)
/// and debounces the bursty reconfiguration events into a single evaluation.
final class DisplayWatcher {

    private let controller: DisplayController
    private let debounceInterval: TimeInterval = 0.5
    private var pendingWork: DispatchWorkItem?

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

    /// Evaluate the desired state immediately (used at launch and after manual
    /// actions). Applies auto-disable and the failsafe.
    func evaluate() {
        let hasExternal = controller.externalDisplaysPresent()

        if !hasExternal {
            // Failsafe: never leave the built-in disabled with no external.
            if !controller.isBuiltinActive() {
                controller.setBuiltin(enabled: true)
            }
        } else if autoDisableEnabled() {
            if controller.isBuiltinActive() {
                controller.setBuiltin(enabled: false)
            }
        }

        onStateChange?()
    }

    // MARK: - Debounce

    private func scheduleEvaluation() {
        pendingWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.evaluate()
        }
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
