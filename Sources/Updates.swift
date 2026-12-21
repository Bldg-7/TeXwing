import AppKit
import Sparkle

/// A build without a release repository and public key must never contact a feed.
struct UpdateConfiguration {
    let feed: URL
    let key: Data

    init?(info: [String:Any]) {
        guard let value = info["SUFeedURL"] as? String,
              let url = URL(string:value), url.scheme == "https", url.host == "github.com",
              url.user == nil, url.password == nil, url.port == nil,
              url.query == nil, url.fragment == nil,
              url.path.range(of:#"^/[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9_][A-Za-z0-9_.-]*/releases/latest/download/appcast\.xml$"#,
                             options:.regularExpression) != nil,
              let encoded = info["SUPublicEDKey"] as? String,
              let decoded = Data(base64Encoded:encoded), decoded.count == 32,
              decoded.base64EncodedString() == encoded, decoded.contains(where: { $0 != 0 }),
              info["SURequireSignedFeed"] as? Bool == true,
              info["SUVerifyUpdateBeforeExtraction"] as? Bool == true,
              info["SURequireFeedBundleIdentifier"] as? Bool == true,
              info["SUAllowsPackageUpdates"] as? Bool == false else { return nil }
        feed = url
        key = decoded
    }
}

@MainActor final class AppUpdates: NSObject, @MainActor SPUStandardUserDriverDelegate {
    static let shared = AppUpdates()
    private var controller: SPUStandardUpdaterController?
    private var observations: [NSKeyValueObservation] = []
    private var updater: SPUUpdater? { controller?.updater }
    var onStatusChange: (() -> Void)?
    var onSettingsChange: (() -> Void)?
    private(set) var pendingVersion: String? {
        didSet { onStatusChange?(); onSettingsChange?() }
    }

    var configured: Bool { controller != nil }
    var canCheck: Bool { updater?.canCheckForUpdates == true }
    var automatic: Bool {
        get { updater?.automaticallyChecksForUpdates == true }
        set {
            guard let updater else { return }
            updater.automaticallyChecksForUpdates = newValue
            if newValue && updater.allowsAutomaticUpdates { updater.automaticallyDownloadsUpdates = true }
            onSettingsChange?()
        }
    }
    func start() {
        guard controller == nil, UpdateConfiguration(info:Bundle.main.infoDictionary ?? [:]) != nil else { return }
        let driver = SPUStandardUpdaterController(startingUpdater:false, updaterDelegate:nil, userDriverDelegate:self)
        controller = driver
        driver.startUpdater()
        observations = [\SPUUpdater.canCheckForUpdates, \SPUUpdater.automaticallyChecksForUpdates].map { key in
            driver.updater.observe(key, options:[.new]) { [weak self] _, _ in
                Task { @MainActor in self?.onSettingsChange?() }
            }
        }
    }

    @objc func check(_ sender: Any?) {
        guard canCheck else { return }
        controller?.checkForUpdates(sender)
    }

    // Dockless apps must offer a route back to a scheduled update without stealing focus.
    var supportsGentleScheduledUpdateReminders: Bool { true }
    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem,
                                                             andInImmediateFocus immediateFocus: Bool) -> Bool {
        immediateFocus || update.isCriticalUpdate
    }
    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem,
                                                  state: SPUUserUpdateState) {
        if !handleShowingUpdate { pendingVersion = update.displayVersionString }
    }
    func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        pendingVersion = nil
    }
    func standardUserDriverWillFinishUpdateSession() { pendingVersion = nil }
}
