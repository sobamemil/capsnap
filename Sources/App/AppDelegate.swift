import AppKit
import Carbon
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
    private var launchedAsLoginItem = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        refreshLaunchedAsLoginItem()
        installMainMenu()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        refreshLaunchedAsLoginItem()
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

        let preferences = PreferencesStore.shared
        if !preferences.hasCompletedWizard {
            if !launchedAsLoginItem {
                menuController.openWizardWindow()
            }
        } else if !launchedAsLoginItem && preferences.menuBarIconMode == .hidden {
            menuController.openSettingsWindow()
        }
    }

    private func installMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu(title: "CapSnap")
        appMenu.addItem(
            NSMenuItem(
                title: "CapSnap 종료",
                action: #selector(NSApplication.terminate(_:)),
                keyEquivalent: "q"
            )
        )
        appMenuItem.submenu = appMenu

        let fileMenuItem = NSMenuItem()
        mainMenu.addItem(fileMenuItem)
        let fileMenu = NSMenu(title: "파일")
        fileMenu.addItem(
            NSMenuItem(
                title: "닫기",
                action: #selector(NSWindow.performClose(_:)),
                keyEquivalent: "w"
            )
        )
        fileMenuItem.submenu = fileMenu

        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "편집")
        editMenu.addItem(
            NSMenuItem(
                title: "오려두기",
                action: #selector(NSText.cut(_:)),
                keyEquivalent: "x"
            )
        )
        editMenu.addItem(
            NSMenuItem(
                title: "복사하기",
                action: #selector(NSText.copy(_:)),
                keyEquivalent: "c"
            )
        )
        editMenu.addItem(
            NSMenuItem(
                title: "붙여넣기",
                action: #selector(NSText.paste(_:)),
                keyEquivalent: "v"
            )
        )
        editMenu.addItem(.separator())
        editMenu.addItem(
            NSMenuItem(
                title: "전체 선택",
                action: #selector(NSText.selectAll(_:)),
                keyEquivalent: "a"
            )
        )
        editMenuItem.submenu = editMenu

        NSApp.mainMenu = mainMenu
    }

    private func refreshLaunchedAsLoginItem() {
        guard let event = NSAppleEventManager.shared().currentAppleEvent else { return }
        let isOpenApplication = event.eventClass == AEEventClass(kCoreEventClass)
            && event.eventID == AEEventID(kAEOpenApplication)
        let isLoginItemLaunch = event
            .paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?
            .enumCodeValue == DescType(keyAELaunchedAsLogInItem)
        launchedAsLoginItem = isOpenApplication && isLoginItemLaunch
    }

    func applicationShouldHandleReopen(
        _ sender: NSApplication,
        hasVisibleWindows flag: Bool
    ) -> Bool {
        statusMenuController?.openSettingsWindow()
        return true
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
