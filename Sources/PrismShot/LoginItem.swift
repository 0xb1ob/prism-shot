import AppKit
import Carbon.HIToolbox
import ServiceManagement

@MainActor enum LoginItem {
    private static let configuredKey = "configuredLoginItem"

    static var isLoginLaunch: Bool {
        let event = NSAppleEventManager.shared().currentAppleEvent
        return event?.eventID == kAEOpenApplication
            && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    static func configureOnFirstLaunch() {
        // Register the installed app once. Respect later changes made here or in System Settings.
        guard !Defaults.on(configuredKey), let url = Bundle.main.executableURL,
            Bundle.main.bundleIdentifier == "local.prismshot.mac",
            FileManager.default.urls(for: .applicationDirectory, in: [.localDomainMask, .userDomainMask])
                .contains(where: { url.path.hasPrefix($0.path + "/") })
        else { return }
        let status = SMAppService.mainApp.status
        if status == .enabled || status == .requiresApproval {
            Defaults.prefs.set(true, forKey: configuredKey)
            return
        }
        do { try setEnabled(true) } catch { App.shared.toast("Check Launch at login in PrismShot Settings") }
    }

    static func setEnabled(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
        Defaults.prefs.set(true, forKey: configuredKey)
    }
}
