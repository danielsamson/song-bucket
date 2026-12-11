import ServiceManagement

/// Opens Song Bucket when you log in, so notifications and updates keep arriving.
enum LoginItem {
    static var available: Bool { Notifier.available }
    static var status: SMAppService.Status { SMAppService.mainApp.status }
    static var isOn: Bool { available && status == .enabled }

    /// Returns a message if macOS wouldn't do it.
    static func set(_ on: Bool) -> String? {
        guard available else { return "This only works from the installed app." }
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            return error.localizedDescription
        }
        if on, status == .requiresApproval { return "Approve Song Bucket in System Settings → General → Login Items." }
        return nil
    }
}
