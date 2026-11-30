import AppKit
import AppConfiguration

// Run the real SettingsStore inside a bundle, where Bundle.main has the same
// identifier as the settings domain. An ordinary SwiftPM test misses this case.
@main
struct SettingsStartupCheck {
    @MainActor
    static func main() {
        let arguments = CommandLine.arguments
        if arguments[1] == ExpressionMCPServer.launchArgument {
            ExpressionMCPServer.run(at: arguments[2])
            return
        }
        if arguments[1] == "--serve-expressions" {
            let home = URL(fileURLWithPath: arguments[3]).resolvingSymlinksInPath()
            precondition(SettingsStore.mediaRoot.resolvingSymlinksInPath().path.hasPrefix(home.path + "/"))
            let settings = SettingsStore()
            let listener = try! ExpressionAgentListener(path: arguments[2]) { request in
                await request.perform(in: settings)
            }
            withExtendedLifetime(listener) { RunLoop.main.run() }
            return
        }
        let bundleID = arguments[1]
        let fixture = try! Data(contentsOf: URL(fileURLWithPath: arguments[2]))
        let values = try! PropertyListSerialization.propertyList(from: fixture, format: nil) as! [String: Any]
        let expectedEnabled = arguments[3] == "true"
        let expectedDuration = Double(arguments[4])!
        let expectedDisplay = arguments[5]
        let isolatedHome = URL(fileURLWithPath: arguments[6]).resolvingSymlinksInPath()
        let expectedNotificationScale = Double(arguments[7])
        let expectedFilter = Set(arguments[8].split(separator: ",").map(String.init))
        let expectedRestrictsApps = arguments[9] == "true"
        let expectedMenuIcon = arguments.count > 10 ? arguments[10] : nil
        let expectedDockIcon = arguments.count > 11 ? arguments[11] : nil
        precondition(FileManager.default.homeDirectoryForCurrentUser.resolvingSymlinksInPath() == isolatedHome)
        precondition(Bundle.main.bundleIdentifier == bundleID)
        precondition(AppIdentity.current.bundleIdentifier == bundleID)

        // The argument domain is process-local. Never write persistent settings:
        // cfprefsd may access the user's real preferences even with a fixed home.
        UserDefaults.standard.setVolatileDomain(values, forName: UserDefaults.argumentDomain)
        let settings = SettingsStore()
        precondition(settings.enabled == expectedEnabled, "Saved enabled setting was lost")
        precondition(settings.duration == expectedDuration, "Saved duration setting was lost")
        precondition(settings.displayID == expectedDisplay, "Saved display setting was lost")
        precondition(settings.notificationAppFilter.restrictsApps == expectedRestrictsApps)
        precondition(settings.notificationAppFilter.selectedBundleIDs == expectedFilter)
        if let expectedNotificationScale {
            precondition(settings.notificationScale == expectedNotificationScale, "Unexpected notification scale")
        }
        if let expectedMenuIcon {
            precondition(settings.useCharacterMenuBarIcon == (expectedMenuIcon == "true"), "Saved useCharacterMenuBarIcon setting was lost")
        }
        if let expectedDockIcon {
            precondition(settings.useCharacterDockIcon == (expectedDockIcon == "true"), "Saved useCharacterDockIcon setting was lost")
        }

        print("Settings startup passed: \(bundleID)")
    }
}
