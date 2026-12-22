import Foundation
import UIKit
import BackgroundTasks

/// Keeps an explicitly started chat alive when iOS grants execution time.
/// Never creates a new chat or automatically retries side-effecting tools.
@MainActor final class ChatBackgroundWork {
    nonisolated static let continuedPreferenceKey = "slayer.chat.continuedProcessing"
    private let identifier = "com.zihnicankabukcu.slayerai.chat." + UUID().uuidString
    private var continuous: BGContinuedProcessingTask?
    private var fallback: UIBackgroundTaskIdentifier = .invalid
    private var ended = false
    private var submitted = false
    private var completedTools: Int64 = 0
    private let onExpire: () -> Void
    init(onExpire: @escaping () -> Void) { self.onExpire = onExpire }

    func start() {
        fallback = UIApplication.shared.beginBackgroundTask(withName: "SlayerAI chat") { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.endFallback()
                if self.continuous == nil { self.expire() }
            }
        }
        guard (UserDefaults.standard.object(forKey: Self.continuedPreferenceKey) as? Bool ?? true),
              UIApplication.shared.applicationState != .background,
              let permitted = Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String],
              permitted.contains("com.zihnicankabukcu.slayerai.chat.*") else { return }
        let scheduler = BGTaskScheduler.shared
        guard scheduler.register(forTaskWithIdentifier: identifier, using: nil, launchHandler: { [weak self] task in
            guard let task = task as? BGContinuedProcessingTask else { task.setTaskCompleted(success: false); return }
            Task { @MainActor in
                guard let self, !self.ended else { task.setTaskCompleted(success: false); return }
                self.continuous = task
                task.progress.totalUnitCount = 17
                task.progress.completedUnitCount = min(self.completedTools, 16)
                task.expirationHandler = { [weak self] in Task { @MainActor in self?.expire() } }
                task.updateTitle("SLAYER AI", subtitle: "Yanıt ve araç işlemleri sürüyor")
                self.endFallback()
            }
        }) else { return }
        let request = BGContinuedProcessingTaskRequest(identifier: identifier, title: "SLAYER AI", subtitle: "Sohbet işleniyor")
        request.strategy = .fail
        do { try scheduler.submit(request); submitted = true } catch { /* UIKit short-duration fallback remains active. */ }
    }

    func didCompleteTool() {
        completedTools += 1
        continuous?.progress.completedUnitCount = min(completedTools, 16)
        continuous?.updateTitle("SLAYER AI", subtitle: "\(completedTools) araç işlemi tamamlandı")
    }

    private func endFallback() {
        guard fallback != .invalid else { return }
        UIApplication.shared.endBackgroundTask(fallback)
        fallback = .invalid
    }

    private func expire() {
        guard !ended else { return }
        onExpire()
        finish(success: false)
    }

    func finish(success: Bool) {
        guard !ended else { return }
        ended = true
        if let continuous {
            if success { continuous.progress.completedUnitCount = continuous.progress.totalUnitCount }
            continuous.setTaskCompleted(success: success)
        } else if submitted {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
        }
        continuous = nil
        endFallback()
    }
}
