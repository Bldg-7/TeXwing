import AppKit
import Sparkle

@main struct UpdateTests {
    @MainActor static func main() throws {
        if CommandLine.arguments[1] == "--configured" {
            let updates = AppUpdates.shared
            precondition(Bundle.main.bundleIdentifier?.hasPrefix("app.texwing.update-test.") == true)
            precondition(Bundle.main.object(forInfoDictionaryKey:"SUEnableAutomaticChecks") as? Bool == false)
            updates.start()
            precondition(updates.configured && updates.canCheck && !updates.automatic)
            print("Sparkle started with a valid configuration and automatic network checks disabled.")
            return
        }
        let url = URL(fileURLWithPath:CommandLine.arguments[1])
        var info = try PropertyListSerialization.propertyList(from:Data(contentsOf:url),format:nil) as! [String:Any]
        precondition(UpdateConfiguration(info:info) == nil)
        AppUpdates.shared.start()
        precondition(!AppUpdates.shared.configured && !AppUpdates.shared.canCheck)
        let feed = "https://github.com/example/TeXwing/releases/latest/download/appcast.xml"
        let key = Data(1...32).base64EncodedString()
        info["SUFeedURL"] = feed
        info["SUPublicEDKey"] = key
        let config = UpdateConfiguration(info:info)!
        precondition(config.feed.absoluteString == feed && config.key.base64EncodedString() == key)
        precondition(info["SUEnableAutomaticChecks"] as? Bool == true)
        precondition(info["SUAutomaticallyUpdate"] as? Bool == true)
        precondition(info["SUScheduledCheckInterval"] as? Int == 86400)
        for field in ["SURequireSignedFeed","SUVerifyUpdateBeforeExtraction","SURequireFeedBundleIdentifier","SUAllowsPackageUpdates"] {
            var bad = info
            bad[field] = !(info[field] as! Bool)
            precondition(UpdateConfiguration(info:bad) == nil)
        }
        for bad in ["","$(SPARKLE_PUBLIC_KEY)",Data(repeating:0,count:32).base64EncodedString(),"short","bad-key"] {
            info["SUPublicEDKey"] = bad
            precondition(UpdateConfiguration(info:info) == nil)
        }
        info["SUPublicEDKey"] = key
        for bad in ["","$(SPARKLE_FEED_URL)","file:///appcast.xml","http"+feed.dropFirst(5),
                    feed+"?a=b",feed+"#frag",feed.replacingOccurrences(of:"github.com",with:"github.com.example.org"),
                    feed.replacingOccurrences(of:"latest",with:"draft")] {
            info["SUFeedURL"] = bad
            precondition(UpdateConfiguration(info:info) == nil)
        }
        let version = Bundle(for:SPUUpdater.self).object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String
        precondition(version == "2.11.0")
        print("Sparkle \(version!) loaded. Unconfigured builds, release URLs, keys and update policy passed.")
    }
}
