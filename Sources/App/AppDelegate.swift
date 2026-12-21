import AppKit
import Darwin
import Foundation

enum AppConstants {
    static let bundleIdentifier = "app.sobalabs.capsnap"
    static let openSettingsNotification = Notification.Name("app.sobalabs.capsnap.openSettings")
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusMenuController: StatusMenuController?
    private var signalSources: [any DispatchSourceSignal] = []
    private var openSettingsObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        installSignalHandlers()

        EngineCoordinator.shared.start()

        let menuController = StatusMenuController(
            coordinator: .shared,
            preferences: .shared
        )
        self.statusMenuController = menuController

        openSettingsObserver = DistributedNotificationCenter.default().addObserver(
            forName: AppConstants.openSettingsNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.statusMenuController?.openSettingsWindow()
            }
        }

        if !PreferencesStore.shared.hasCompletedWizard {
            menuController.openWizardWindow()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        performCleanShutdown()
    }

    private func installSignalHandlers() {
        for sig in [SIGINT, SIGTERM] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated {
                    self?.performCleanShutdown()
                    exit(0)
                }
            }
            source.resume()
            signalSources.append(source)
        }
    }

    private func performCleanShutdown() {
        if let observer = openSettingsObserver {
            DistributedNotificationCenter.default().removeObserver(observer)
            openSettingsObserver = nil
        }

        for source in signalSources {
            source.cancel()
        }
        signalSources.removeAll()

        statusMenuController?.teardown()
        statusMenuController = nil

        EngineCoordinator.shared.shutdown()
    }
}
