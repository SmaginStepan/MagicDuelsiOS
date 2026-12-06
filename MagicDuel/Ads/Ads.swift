import AppTrackingTransparency
import GoogleMobileAds
import UIKit
import UserMessagingPlatform

/// AdMob interstitials (Android's Ads.kt): the full-screen ad shown after "Skip (watch ad)" on the victory card.
/// One ad is loaded ahead and, once shown, the next one starts loading. The ad unit is Info.plist's AdsInterstitial
/// (Config/App.xcconfig: Google's test unit unless Secrets.xcconfig sets the real one; Debug builds always use the
/// test unit, since live ads on your own phone risk the AdMob account).
///
/// Before any ad, Google's consent SDK (UMP) asks players where the law wants it (the EEA, the UK and Switzerland,
/// some US states) whether ads may use their data; the form and its wording come from the AdMob console
/// (Privacy & messaging), and Options has "Privacy choices" to change the answer later. Then the App Tracking
/// Transparency question (iOS's own) is asked once, before the first ad request.
///
/// Everything here and every callback runs on the main thread.
final class Ads {
    private weak var presenter: UIViewController?
    private var adsStarted = false
    private var interstitial: InterstitialAd?
    private var loading = false
    private let unit: String

    private static let TEST_UNIT = "ca-app-pub-3940256099942544/4411468910"

    init(presenter: UIViewController) {
        self.presenter = presenter
        let configured = Bundle.main.object(forInfoDictionaryKey: "AdsInterstitial") as? String ?? ""
        #if DEBUG
        unit = Ads.TEST_UNIT
        #else
        unit = configured.isEmpty ? Ads.TEST_UNIT : configured
        #endif
    }

    /// Checks for consent (showing the consent form if this player must answer it now) and starts the ads once
    /// they are allowed; `ready` runs once (main thread) when the consent form is closed or not needed, or the
    /// check failed (offline: ads then go by an earlier answer, if any).
    func start(ready: @escaping () -> Void) {
        var readyCalled = false
        func done() {
            if ConsentInformation.shared.canRequestAds { startAds() }
            if !readyCalled {
                readyCalled = true
                ready()
            }
        }
        let params = RequestParameters()
        #if DEBUG
        // Debug builds can pretend to be in the EEA to see the form: launch with `-consentTestEea YES`.
        if UserDefaults.standard.bool(forKey: "consentTestEea") {
            let debug = DebugSettings()
            debug.geography = .EEA
            params.debugSettings = debug
        }
        #endif
        ConsentInformation.shared.requestConsentInfoUpdate(with: params) { [weak self] error in
            guard let self else { return done() }
            if error != nil { return done() }
            guard let vc = self.presenter else { return done() }
            ConsentForm.loadAndPresentIfRequired(from: vc) { _ in done() }
        }
        // An answer from an earlier launch lets the ads start now, without waiting for the check.
        if ConsentInformation.shared.canRequestAds { startAds() }
    }

    /// Whether this player must be able to change their consent later (Options then shows "Privacy choices").
    var privacyOptionsRequired: Bool {
        ConsentInformation.shared.privacyOptionsRequirementStatus == .required
    }

    /// Shows the consent form again to change the answer ("Privacy choices" in Options).
    func showPrivacyOptions() {
        guard let vc = presenter else { return }
        ConsentForm.presentPrivacyOptionsForm(from: vc) { [weak self] _ in
            if ConsentInformation.shared.canRequestAds { self?.startAds() }
        }
    }

    /// Asks the App Tracking Transparency question (once; it needs the app in front), starts the Mobile Ads SDK
    /// and loads the first interstitial, once.
    private func startAds() {
        if adsStarted { return }
        adsStarted = true
        askTracking { [weak self] in
            MobileAds.shared.start { _ in
                DispatchQueue.main.async { self?.load() }
            }
        }
    }

    private func askTracking(_ then: @escaping () -> Void) {
        guard ATTrackingManager.trackingAuthorizationStatus == .notDetermined else { return then() }
        // The question only shows while the app is active; wait for it if it isn't yet.
        func ask() {
            ATTrackingManager.requestTrackingAuthorization { _ in DispatchQueue.main.async(execute: then) }
        }
        if UIApplication.shared.applicationState == .active {
            ask()
        } else {
            var token: NSObjectProtocol?
            token = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
                if let token { NotificationCenter.default.removeObserver(token) }
                ask()
            }
        }
    }

    /// Loads the next interstitial, unless one is ready or on its way.
    private func load() {
        if loading || interstitial != nil { return }
        loading = true
        InterstitialAd.load(with: unit, request: Request()) { [weak self] ad, _ in
            DispatchQueue.main.async {
                self?.interstitial = ad
                self?.loading = false
            }
        }
    }

    /// Shows an interstitial and calls `done` (on the main thread) once it is closed; with none ready (no network,
    /// not loaded yet, no consent) `done` runs at once, so the game never waits on an ad.
    func showInterstitial(_ done: @escaping () -> Void) {
        guard let ad = interstitial, let vc = presenter else {
            if adsStarted { load() }
            return done()
        }
        interstitial = nil
        let delegate = Dismissal { [weak self] in
            self?.load()
            done()
        }
        dismissal = delegate // the ad only holds its delegate weakly
        ad.fullScreenContentDelegate = delegate
        ad.present(from: vc)
    }

    private var dismissal: Dismissal?

    private final class Dismissal: NSObject, FullScreenContentDelegate {
        let done: () -> Void
        init(_ done: @escaping () -> Void) { self.done = done }
        func adDidDismissFullScreenContent(_ ad: FullScreenPresentingAd) { done() }
        func ad(_ ad: FullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: Error) { done() }
    }
}
