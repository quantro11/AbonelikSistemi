import AVFoundation
import Flutter
import Speech
import UIKit
import UserNotifications

#if canImport(AppIntents)
import AppIntents
#endif

// MARK: - Flutter <-> Siri / Kestirmeler / Ses Tanıma Köprüsü

@MainActor
final class AssistantBridge: NSObject {
    static let shared = AssistantBridge()

    static let channelName = "com.quantro.subscription_manager/assistant"
    static let cachedSubsKey = "assistant_cached_subscriptions"

    private var methodChannel: FlutterMethodChannel?
    private var pendingInitialPayload: [String: Any]?
    private var isDartReady = false

    private let synthesizer = AVSpeechSynthesizer()
    private var audioEngine: AVAudioEngine?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var silenceTimer: Timer?

    func attach(to window: UIWindow?) {
        guard let controller = resolveFlutterController(window: window) else { return }
        if methodChannel != nil { return }

        let channel = FlutterMethodChannel(
            name: Self.channelName,
            binaryMessenger: controller.binaryMessenger
        )
        methodChannel = channel

        channel.setMethodCallHandler { [weak self] call, result in
            guard let self = self else { return }
            Task { @MainActor in
                self.handleDartMethodCall(call, result: result)
            }
        }
    }

    private func resolveFlutterController(window: UIWindow?) -> FlutterViewController? {
        if let vc = window?.rootViewController as? FlutterViewController {
            return vc
        }
        for scene in UIApplication.shared.connectedScenes {
            if let windowScene = scene as? UIWindowScene {
                for w in windowScene.windows {
                    if let vc = w.rootViewController as? FlutterViewController {
                        return vc
                    }
                }
            }
        }
        return nil
    }

    private func handleDartMethodCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "getInitialCommand":
            isDartReady = true
            let payload = pendingInitialPayload
            pendingInitialPayload = nil
            result(payload)

        case "speakText":
            if let args = call.arguments as? [String: Any],
               let text = args["text"] as? String,
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                speakTurkish(text)
            }
            result(nil)

        case "syncSubscriptions":
            if let args = call.arguments as? [String: Any],
               let subs = args["subscriptions"] as? [[String: Any]] {
                let names = subs.compactMap { $0["name"] as? String }
                UserDefaults.standard.set(names, forKey: Self.cachedSubsKey)
            }
            #if canImport(AppIntents)
            if #available(iOS 16.4, *) {
                SubscriptionAppShortcuts.updateAppShortcutParameters()
            }
            #endif
            result(nil)

        case "startVoiceListening":
            startNativeSpeechCapture(result: result)

        case "pinAssistantShortcut":
            if let shortcutsUrl = URL(string: "shortcuts://") {
                UIApplication.shared.open(shortcutsUrl, options: [:], completionHandler: nil)
                result(true)
            } else {
                result(false)
            }

        default:
            result(FlutterMethodNotImplemented)
        }
    }

    func handleIncomingURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(),
              scheme == "subscriptionmanager" || scheme == "abonelikyoneticisi" else {
            return false
        }
        if url.host?.lowercased() == "dashboard" && (url.query ?? "").isEmpty {
            return true
        }

        var payload: [String: Any] = ["source": "siri"]
        if let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let items = components.queryItems {
            for item in items {
                payload[item.name] = item.value ?? ""
            }
        }
        dispatchOrQueue(payload: payload)
        return true
    }

    func dispatchOrQueue(payload: [String: Any]) {
        attach(to: nil)
        if isDartReady, let channel = methodChannel {
            channel.invokeMethod("executeVoiceCommand", arguments: payload)
        } else {
            pendingInitialPayload = payload
        }
    }

    /// Siri AppIntent tarafından çağrılır. Uygulama soğuk başlatılıyorsa Flutter
    /// motorunun hazır olmasını bekler ve Türkçe sesli yanıt metnini döndürür.
    func executeFromSiriIntent(payload: [String: Any]) async -> String {
        var enriched = payload
        enriched["source"] = "siri"

        // Soğuk başlangıçta FlutterViewController ve Dart kanalının ayağa kalkmasını bekle (maks. 4 sn)
        for _ in 0..<40 {
            attach(to: nil)
            if isDartReady, methodChannel != nil {
                break
            }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }

        guard let channel = methodChannel else {
            pendingInitialPayload = enriched
            return "Abonelik Yöneticisi açılıyor ve komutunuz işleniyor."
        }

        return await withCheckedContinuation { continuation in
            channel.invokeMethod("executeVoiceCommand", arguments: enriched) { response in
                if let map = response as? [String: Any],
                   let spoken = map["spokenResponse"] as? String,
                   !spoken.isEmpty {
                    continuation.resume(returning: spoken)
                } else {
                    continuation.resume(returning: "Komut Abonelik Yöneticisi'ne iletildi.")
                }
            }
        }
    }

    private func speakTurkish(_ text: String) {
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "tr-TR")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        synthesizer.speak(utterance)
    }

    private func startNativeSpeechCapture(result: @escaping FlutterResult) {
        SFSpeechRecognizer.requestAuthorization { [weak self] authStatus in
            Task { @MainActor in
                guard let self = self else { return }
                guard authStatus == .authorized else {
                    result(FlutterError(
                        code: "SPEECH_DENIED",
                        message: "Konuşma tanıma izni verilmedi. Ayarlar > Gizlilik bölümünden izin verebilirsiniz.",
                        details: nil
                    ))
                    return
                }
                self.beginAudioSessionRecording(result: result)
            }
        }
    }

    private func beginAudioSessionRecording(result: @escaping FlutterResult) {
        stopSpeechCapture()
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "tr-TR")),
              recognizer.isAvailable else {
            result(FlutterError(
                code: "SPEECH_UNAVAILABLE",
                message: "Türkçe konuşma tanıma şu anda kullanılamıyor.",
                details: nil
            ))
            return
        }

        let engine = AVAudioEngine()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true

        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(.record, mode: .measurement, options: .duckOthers)
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)

            let inputNode = engine.inputNode
            let recordingFormat = inputNode.outputFormat(forBus: 0)
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { buffer, _ in
                request.append(buffer)
            }

            engine.prepare()
            try engine.start()

            self.audioEngine = engine
            self.recognitionRequest = request

            var latestTranscript = ""
            var finished = false

            let finishOnce: (String?) -> Void = { [weak self] text in
                guard !finished else { return }
                finished = true
                self?.stopSpeechCapture()
                result(text)
            }

            self.silenceTimer = Timer.scheduledTimer(withTimeInterval: 4.5, repeats: false) { _ in
                Task { @MainActor in
                    finishOnce(latestTranscript.isEmpty ? nil : latestTranscript)
                }
            }

            self.recognitionTask = recognizer.recognitionTask(with: request) { speechResult, error in
                Task { @MainActor in
                    if let speechResult = speechResult {
                        latestTranscript = speechResult.bestTranscription.formattedString
                        if speechResult.isFinal {
                            finishOnce(latestTranscript)
                        }
                    }
                    if error != nil {
                        finishOnce(latestTranscript.isEmpty ? nil : latestTranscript)
                    }
                }
            }
        } catch {
            stopSpeechCapture()
            result(FlutterError(
                code: "AUDIO_ERROR",
                message: "Mikrofon başlatılamadı: \(error.localizedDescription)",
                details: nil
            ))
        }
    }

    private func stopSpeechCapture() {
        silenceTimer?.invalidate()
        silenceTimer = nil
        audioEngine?.stop()
        audioEngine?.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        audioEngine = nil
        recognitionRequest = nil
        recognitionTask = nil
    }
}

// MARK: - Uygulama Yaşam Döngüsü (AppDelegate)

@main
@objc class AppDelegate: FlutterAppDelegate {
    override func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        GeneratedPluginRegistrant.register(with: self)
        AssistantBridge.shared.attach(to: self.window)

        #if canImport(AppIntents)
        if #available(iOS 16.4, *) {
            SubscriptionAppShortcuts.updateAppShortcutParameters()
        }
        #endif

        return super.application(application, didFinishLaunchingWithOptions: launchOptions)
    }

    override func application(
        _ app: UIApplication,
        open url: URL,
        options: [UIApplication.OpenURLOptionsKey: Any] = [:]
    ) -> Bool {
        if AssistantBridge.shared.handleIncomingURL(url) {
            return true
        }
        return super.application(app, open: url, options: options)
    }

    override func application(
        _ application: UIApplication,
        continue userActivity: NSUserActivity,
        restorationHandler: @escaping ([UIUserActivityRestoring]?) -> Void
    ) -> Bool {
        if let webpageURL = userActivity.webpageURL,
           AssistantBridge.shared.handleIncomingURL(webpageURL) {
            return true
        }
        if let cmd = userActivity.userInfo?["command"] as? String, !cmd.isEmpty {
            AssistantBridge.shared.dispatchOrQueue(payload: [
                "query": cmd,
                "source": "siri",
            ])
            return true
        }
        return super.application(
            application,
            continue: userActivity,
            restorationHandler: restorationHandler
        )
    }
}

// MARK: - Siri App Intents & AppShortcutsProvider (iOS 16.4+)

#if canImport(AppIntents)

@available(iOS 16.4, *)
struct SubscriptionEntity: AppEntity, Sendable {
    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Abonelik")
    }

    static var defaultQuery = SubscriptionEntityQuery()

    var id: String
    var name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

@available(iOS 16.4, *)
struct SubscriptionEntityQuery: EntityStringQuery, Sendable {
    private static let builtInNames: [String] = [
        "YouTube",
        "YouTube Premium",
        "YouTube Music",
        "Netflix",
        "Spotify",
        "Amazon Prime",
        "Disney+",
        "Apple Music",
        "iCloud+",
        "Google One",
        "ChatGPT Plus",
        "Claude Pro",
        "GitHub Copilot",
        "Microsoft 365",
        "Xbox Game Pass",
        "PlayStation Plus",
        "Exxen",
        "BluTV",
        "TOD",
        "GAİN",
        "MUBI",
        "Hepsiburada Premium",
        "Discord Nitro",
        "Telegram Premium",
        "Canva Pro",
        "Spor Salonu",
    ]

    private func allCandidateNames() -> [String] {
        let cached = UserDefaults.standard.stringArray(
            forKey: AssistantBridge.cachedSubsKey
        ) ?? []
        var seen = Set<String>()
        var merged: [String] = []
        for item in (cached + Self.builtInNames) {
            let trimmed = item.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let key = trimmed.lowercased()
            if !seen.contains(key) {
                seen.insert(key)
                merged.append(trimmed)
            }
        }
        return merged
    }

    func entities(for identifiers: [SubscriptionEntity.ID]) async throws -> [SubscriptionEntity] {
        return identifiers.map { SubscriptionEntity(id: $0, name: $0) }
    }

    func entities(matching string: String) async throws -> [SubscriptionEntity] {
        let query = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return try await suggestedEntities() }

        let lower = query.lowercased()
        var matches = allCandidateNames()
            .filter { $0.lowercased().contains(lower) || lower.contains($0.lowercased()) }
            .map { SubscriptionEntity(id: $0, name: $0) }

        if !matches.contains(where: { $0.name.lowercased() == lower }) {
            matches.insert(SubscriptionEntity(id: query, name: query), at: 0)
        }
        return matches
    }

    func suggestedEntities() async throws -> [SubscriptionEntity] {
        return allCandidateNames().prefix(20).map {
            SubscriptionEntity(id: $0, name: $0)
        }
    }
}

@available(iOS 16.4, *)
enum AssistantCurrencyEnum: String, AppEnum, Sendable {
    case tryCurrency = "TRY"
    case usd = "USD"
    case eur = "EUR"

    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Para Birimi")
    }

    static var caseDisplayRepresentations: [AssistantCurrencyEnum: DisplayRepresentation] = [
        .tryCurrency: "Türk Lirası (TRY)",
        .usd: "ABD Doları (USD)",
        .eur: "Euro (EUR)",
    ]
}

@available(iOS 16.4, *)
enum AssistantCycleEnum: String, AppEnum, Sendable {
    case monthly = "monthly"
    case yearly = "yearly"

    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Fatura Döngüsü")
    }

    static var caseDisplayRepresentations: [AssistantCycleEnum: DisplayRepresentation] = [
        .monthly: "Aylık",
        .yearly: "Yıllık",
    ]
}

@available(iOS 16.4, *)
enum AssistantScreenEnum: String, AppEnum, Sendable {
    case dashboard = "dashboard"
    case insights = "insights"
    case calendar = "calendar"
    case settings = "settings"
    case voiceAssistant = "voice_assistant"
    case addSubscription = "add"

    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Uygulama Ekranı")
    }

    static var caseDisplayRepresentations: [AssistantScreenEnum: DisplayRepresentation] = [
        .dashboard: "Ana Ekran",
        .insights: "İstatistikler",
        .calendar: "Yenileme Takvimi",
        .settings: "Ayarlar",
        .voiceAssistant: "Sesli Asistan",
        .addSubscription: "Abonelik Ekle",
    ]
}

// 1. Abonelik Silme ("Hey Siri, Abonelik Yöneticisi'nde YouTube aboneliğini sil")
@available(iOS 16.4, *)
struct DeleteSubscriptionAppIntent: AppIntent {
    static var title: LocalizedStringResource = "Aboneliği Sil"
    static var description = IntentDescription("Belirtilen aboneliği Abonelik Yöneticisi'nden kalıcı olarak siler.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Abonelik")
    var subscription: SubscriptionEntity

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let reply = await AssistantBridge.shared.executeFromSiriIntent(payload: [
            "action": "delete",
            "name": subscription.name,
        ])
        return .result(dialog: "\(reply)")
    }
}

// 2. Abonelik İptal Etme
@available(iOS 16.4, *)
struct CancelSubscriptionAppIntent: AppIntent {
    static var title: LocalizedStringResource = "Aboneliği İptal Et"
    static var description = IntentDescription("Belirtilen aboneliği iptal edilmiş olarak işaretler ve hatırlatmalarını durdurur.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Abonelik")
    var subscription: SubscriptionEntity

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let reply = await AssistantBridge.shared.executeFromSiriIntent(payload: [
            "action": "cancel",
            "name": subscription.name,
        ])
        return .result(dialog: "\(reply)")
    }
}

// 3. Aboneliği Yeniden Aktifleştirme
@available(iOS 16.4, *)
struct ReactivateSubscriptionAppIntent: AppIntent {
    static var title: LocalizedStringResource = "Aboneliği Aktifleştir"
    static var description = IntentDescription("İptal edilmiş bir aboneliği tekrar aktif duruma getirir.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Abonelik")
    var subscription: SubscriptionEntity

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let reply = await AssistantBridge.shared.executeFromSiriIntent(payload: [
            "action": "reactivate",
            "name": subscription.name,
        ])
        return .result(dialog: "\(reply)")
    }
}

// 4. Yeni Abonelik Ekleme (Şablondan veya Özel Fiyatla)
@available(iOS 16.4, *)
struct AddSubscriptionAppIntent: AppIntent {
    static var title: LocalizedStringResource = "Abonelik Ekle"
    static var description = IntentDescription("Hazır şablondan veya özel tutarla yeni bir abonelik ekler.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Abonelik")
    var subscription: SubscriptionEntity

    @Parameter(title: "Ücret (Boş bırakılırsa şablon fiyatı kullanılır)")
    var price: Double?

    @Parameter(title: "Para Birimi", default: .tryCurrency)
    var currency: AssistantCurrencyEnum

    @Parameter(title: "Fatura Döngüsü", default: .monthly)
    var billingCycle: AssistantCycleEnum

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        var payload: [String: Any] = [
            "action": "add",
            "name": subscription.name,
            "currency": currency.rawValue,
            "billingCycle": billingCycle.rawValue,
        ]
        if let price = price, price > 0 {
            payload["price"] = price
        }
        let reply = await AssistantBridge.shared.executeFromSiriIntent(payload: payload)
        return .result(dialog: "\(reply)")
    }
}

// 5. Abonelik Fiyatını Güncelleme
@available(iOS 16.4, *)
struct UpdateSubscriptionPriceAppIntent: AppIntent {
    static var title: LocalizedStringResource = "Abonelik Fiyatını Güncelle"
    static var description = IntentDescription("Mevcut bir aboneliğin ücretini ve fiyat geçmişini günceller.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Abonelik")
    var subscription: SubscriptionEntity

    @Parameter(title: "Yeni Ücret")
    var newPrice: Double

    @Parameter(title: "Para Birimi", default: .tryCurrency)
    var currency: AssistantCurrencyEnum

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let reply = await AssistantBridge.shared.executeFromSiriIntent(payload: [
            "action": "update_price",
            "name": subscription.name,
            "price": newPrice,
            "currency": currency.rawValue,
        ])
        return .result(dialog: "\(reply)")
    }
}

// 6. Ödeme Kaydetme
@available(iOS 16.4, *)
struct RecordPaymentAppIntent: AppIntent {
    static var title: LocalizedStringResource = "Abonelik Ödemesi Kaydet"
    static var description = IntentDescription("Seçilen abonelik için bugünün tarihiyle ödeme geçmişi kaydı ekler.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Abonelik")
    var subscription: SubscriptionEntity

    @Parameter(title: "Tutar (İsteğe Bağlı)")
    var amount: Double?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        var payload: [String: Any] = [
            "action": "record_payment",
            "name": subscription.name,
        ]
        if let amount = amount, amount > 0 {
            payload["price"] = amount
        }
        let reply = await AssistantBridge.shared.executeFromSiriIntent(payload: payload)
        return .result(dialog: "\(reply)")
    }
}

// 7. Aylık Toplam Gider Özeti
@available(iOS 16.4, *)
struct QueryMonthlySummaryAppIntent: AppIntent {
    static var title: LocalizedStringResource = "Aylık Toplam Gideri Sorgula"
    static var description = IntentDescription("Aktif abonelik sayısını, aylık toplam gideri ve bütçe durumunu söyler.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let reply = await AssistantBridge.shared.executeFromSiriIntent(payload: [
            "action": "monthly_summary",
        ])
        return .result(dialog: "\(reply)")
    }
}

// 8. Yaklaşan Ödemeleri Sorgulama
@available(iOS 16.4, *)
struct QueryUpcomingRenewalsAppIntent: AppIntent {
    static var title: LocalizedStringResource = "Yaklaşan Ödemeleri Sorgula"
    static var description = IntentDescription("Önümüzdeki 7 gün içinde yenilenecek abonelikleri listeler.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let reply = await AssistantBridge.shared.executeFromSiriIntent(payload: [
            "action": "upcoming",
            "withinDays": 7,
        ])
        return .result(dialog: "\(reply)")
    }
}

// 9. Aylık Bütçe Belirleme
@available(iOS 16.4, *)
struct SetMonthlyBudgetAppIntent: AppIntent {
    static var title: LocalizedStringResource = "Aylık Bütçe Belirle"
    static var description = IntentDescription("Aylık abonelik bütçe sınırını günceller.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Aylık Bütçe Tutarı")
    var budgetAmount: Double

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let reply = await AssistantBridge.shared.executeFromSiriIntent(payload: [
            "action": "set_budget",
            "price": budgetAmount,
        ])
        return .result(dialog: "\(reply)")
    }
}

// 10. Uygulama Ekranı Açma
@available(iOS 16.4, *)
struct OpenAssistantScreenAppIntent: AppIntent {
    static var title: LocalizedStringResource = "Uygulama Ekranını Aç"
    static var description = IntentDescription("Abonelik Yöneticisi içinde seçilen ekranı açar.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Ekran")
    var screen: AssistantScreenEnum

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let reply = await AssistantBridge.shared.executeFromSiriIntent(payload: [
            "action": "open",
            "screen": screen.rawValue,
        ])
        return .result(dialog: "\(reply)")
    }
}

// 11. Tam Yetkili Serbest Doğal Dil Komutu (Her Türlü Eylem İçin)
@available(iOS 16.4, *)
struct ExecuteFullVoiceCommandAppIntent: AppIntent {
    static var title: LocalizedStringResource = "Tam Yetkili Sesli Komut Çalıştır"
    static var description = IntentDescription("Silme, ekleme, fiyat güncelleme, ödeme, bütçe, kur, tema ve analiz dahil her türlü Türkçe/İngilizce komutu yürütür.")
    static var openAppWhenRun: Bool = true

    @Parameter(
        title: "Komut",
        requestValueDialog: IntentDialog("Abonelik Yöneticisi'nde hangi işlemi yapmamı istersiniz?")
    )
    var command: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let reply = await AssistantBridge.shared.executeFromSiriIntent(payload: [
            "query": command,
        ])
        return .result(dialog: "\(reply)")
    }
}

// MARK: - Siri Doğal Sesli Cümle Kayıtları (Maksimum 10 AppShortcut Kuralına Uyumlu)

@available(iOS 16.4, *)
struct SubscriptionAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: DeleteSubscriptionAppIntent(),
            phrases: [
                "\(.applicationName) içinde \(\.$subscription) aboneliğini sil",
                "\(.applicationName) uygulamasında \(\.$subscription) aboneliğini sil",
                "\(\.$subscription) aboneliğini \(.applicationName) ile sil",
                "Delete \(\.$subscription) subscription in \(.applicationName)",
                "\(.applicationName) içinde \(\.$subscription) aboneliğini kaldır",
                "\(.applicationName) uygulamasında \(\.$subscription) aboneliğini kaldır",
                "\(\.$subscription) aboneliğini \(.applicationName) ile kaldır"
            ],
            shortTitle: "Aboneliği Sil",
            systemImageName: "trash.fill"
        )

        AppShortcut(
            intent: CancelSubscriptionAppIntent(),
            phrases: [
                "\(.applicationName) içinde \(\.$subscription) aboneliğini iptal et",
                "\(\.$subscription) aboneliğini \(.applicationName) ile iptal et",
                "Cancel \(\.$subscription) subscription in \(.applicationName)"
            ],
            shortTitle: "Aboneliği İptal Et",
            systemImageName: "pause.circle.fill"
        )

        AppShortcut(
            intent: ReactivateSubscriptionAppIntent(),
            phrases: [
                "\(.applicationName) içinde \(\.$subscription) aboneliğini aktif et",
                "Reactivate \(\.$subscription) in \(.applicationName)"
            ],
            shortTitle: "Aboneliği Aktifleştir",
            systemImageName: "play.circle.fill"
        )

        AppShortcut(
            intent: AddSubscriptionAppIntent(),
            phrases: [
                "\(.applicationName) içine \(\.$subscription) aboneliği ekle",
                "\(\.$subscription) aboneliğini \(.applicationName) içine ekle",
                "Add \(\.$subscription) subscription in \(.applicationName)"
            ],
            shortTitle: "Abonelik Ekle",
            systemImageName: "plus.circle.fill"
        )

        AppShortcut(
            intent: RecordPaymentAppIntent(),
            phrases: [
                "\(.applicationName) içinde \(\.$subscription) ödemesini kaydet",
                "Record \(\.$subscription) payment in \(.applicationName)"
            ],
            shortTitle: "Ödeme Kaydet",
            systemImageName: "checkmark.seal.fill"
        )

        AppShortcut(
            intent: QueryMonthlySummaryAppIntent(),
            phrases: [
                "\(.applicationName) aylık giderim ne kadar",
                "\(.applicationName) toplam abonelik gideri",
                "Check monthly spend in \(.applicationName)"
            ],
            shortTitle: "Aylık Toplam Gider",
            systemImageName: "turkishlirasign.circle.fill"
        )

        AppShortcut(
            intent: QueryUpcomingRenewalsAppIntent(),
            phrases: [
                "\(.applicationName) yaklaşan ödemeler neler",
                "Show upcoming renewals in \(.applicationName)"
            ],
            shortTitle: "Yaklaşan Ödemeler",
            systemImageName: "calendar.badge.clock"
        )

        AppShortcut(
            intent: OpenAssistantScreenAppIntent(),
            phrases: [
                "\(.applicationName) içinde \(\.$screen) ekranını aç",
                "Open \(\.$screen) in \(.applicationName)"
            ],
            shortTitle: "Ekran Aç",
            systemImageName: "rectangle.grid.2x2.fill"
        )

        AppShortcut(
            intent: ExecuteFullVoiceCommandAppIntent(),
            phrases: [
                "\(.applicationName) sesli komut çalıştır",
                "\(.applicationName) tam yetki komutu",
                "Run command in \(.applicationName)"
            ],
            shortTitle: "Sesli Komut Çalıştır",
            systemImageName: "waveform.circle.fill"
        )
    }
}

#endif
