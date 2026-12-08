package com.quantro.subscription_manager

import android.app.Activity
import android.app.SearchManager
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.speech.RecognizerIntent
import android.speech.tts.TextToSpeech
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

/**
 * Ana Android Activity + Google Assistant (App Actions, Dinamik Kısayollar,
 * Sesli Arama / Komut Intent'leri), Biyometrik kilit desteği ve yerel Türkçe Ses Tanıma / TTS köprüsü.
 */
class MainActivity : FlutterFragmentActivity(), TextToSpeech.OnInitListener {

    companion object {
        private const val CHANNEL = "com.quantro.subscription_manager/assistant"
        private const val REQ_VOICE_RECOGNITION = 4901
    }

    private var assistantChannel: MethodChannel? = null
    private var pendingCommandPayload: Map<String, Any?>? = null
    private var pendingVoiceResult: MethodChannel.Result? = null
    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private var queuedSpeech: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        extractCommandPayload(intent)?.let { payload ->
            pendingCommandPayload = payload
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val payload = extractCommandPayload(intent) ?: return
        val channel = assistantChannel
        if (channel != null) {
            channel.invokeMethod("executeVoiceCommand", payload)
        } else {
            pendingCommandPayload = payload
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        assistantChannel = channel

        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialCommand" -> {
                    val initial = pendingCommandPayload
                    pendingCommandPayload = null
                    result.success(initial)
                }

                "startVoiceListening" -> {
                    startSystemSpeechRecognizer(result)
                }

                "speakText" -> {
                    val text = call.argument<String>("text")?.trim()
                    if (!text.isNullOrEmpty()) {
                        speakTurkish(text)
                    }
                    result.success(null)
                }

                "syncSubscriptions" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: true
                    val rawList = call.argument<List<Map<String, Any?>>>("subscriptions")
                        ?: emptyList()
                    updateDynamicAssistantShortcuts(enabled, rawList)
                    result.success(null)
                }

                "pinAssistantShortcut" -> {
                    val id = call.argument<String>("id") ?: "custom_voice_cmd"
                    val shortLabel = call.argument<String>("shortLabel") ?: "Sesli Komut"
                    val command = call.argument<String>("command") ?: ""
                    val pinned = requestPinAssistantShortcut(id, shortLabel, command)
                    result.success(pinned)
                }

                else -> result.notImplemented()
            }
        }
    }

    private fun startSystemSpeechRecognizer(result: MethodChannel.Result) {
        if (pendingVoiceResult != null) {
            result.error("BUSY", "Ses dinleme zaten aktif.", null)
            return
        }
        val speechIntent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(
                RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                RecognizerIntent.LANGUAGE_MODEL_FREE_FORM,
            )
            putExtra(RecognizerIntent.EXTRA_LANGUAGE, "tr-TR")
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE, "tr-TR")
            putExtra(
                RecognizerIntent.EXTRA_PROMPT,
                "Komut söyleyin (örn: YouTube aboneliğini sil)",
            )
            putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 3)
        }
        try {
            pendingVoiceResult = result
            @Suppress("DEPRECATION")
            startActivityForResult(speechIntent, REQ_VOICE_RECOGNITION)
        } catch (_: ActivityNotFoundException) {
            pendingVoiceResult = null
            result.error(
                "NO_SPEECH_ACTIVITY",
                "Bu cihazda Google Ses Tanıma servisi bulunamadı.",
                null,
            )
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQ_VOICE_RECOGNITION) return

        val callback = pendingVoiceResult ?: return
        pendingVoiceResult = null

        if (resultCode == Activity.RESULT_OK && data != null) {
            val matches = data.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)
            val best = matches?.firstOrNull { it.isNotBlank() }
            callback.success(best)
        } else {
            callback.success(null)
        }
    }

    private fun speakTurkish(text: String) {
        if (tts == null) {
            queuedSpeech = text
            tts = TextToSpeech(applicationContext, this)
            return
        }
        if (!ttsReady) {
            queuedSpeech = text
            return
        }
        tts?.speak(text, TextToSpeech.QUEUE_FLUSH, null, "assistant_reply")
    }

    override fun onInit(status: Int) {
        if (status == TextToSpeech.SUCCESS) {
            val trLocale = Locale.forLanguageTag("tr-TR")
            tts?.language = trLocale
            ttsReady = true
            queuedSpeech?.let { pending ->
                queuedSpeech = null
                tts?.speak(pending, TextToSpeech.QUEUE_FLUSH, null, "assistant_reply")
            }
        }
    }

    /**
     * Kullanıcının aktif aboneliklerini Android ShortcutManager üzerinden
     * Google Assistant ve sistem başlatıcısına dinamik kısayol olarak bildirir.
     */
    private fun updateDynamicAssistantShortcuts(
        enabled: Boolean,
        subscriptions: List<Map<String, Any?>>,
    ) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N_MR1) return
        val shortcutManager = getSystemService(ShortcutManager::class.java) ?: return

        if (!enabled) {
            shortcutManager.removeAllDynamicShortcuts()
            return
        }

        val dynamicList = mutableListOf<ShortcutInfo>()
        val maxAllowed = (shortcutManager.maxShortcutCountPerActivity - 4).coerceAtLeast(2)

        val activeSubs = subscriptions.filter {
            (it["status"] as? String) != "cancelled" &&
                !(it["name"] as? String).isNullOrBlank()
        }

        for (sub in activeSubs.take(maxAllowed)) {
            val subId = sub["id"]?.toString() ?: continue
            val name = (sub["name"] as String).trim()
            val uri = Uri.Builder()
                .scheme("subscriptionmanager")
                .authority("assistant")
                .appendQueryParameter("action", "delete")
                .appendQueryParameter("name", name)
                .appendQueryParameter("source", "google_assistant")
                .build()

            val shortcutIntent = Intent(Intent.ACTION_VIEW, uri, this, MainActivity::class.java)
            val shortText = if (name.length > 14) "${name.take(12)}… Sil" else "$name Sil"
            val shortcut = ShortcutInfo.Builder(this, "dyn_delete_$subId")
                .setShortLabel(shortText)
                .setLongLabel("$name aboneliğini sil")
                .setIcon(Icon.createWithResource(this, R.mipmap.ic_launcher))
                .setIntent(shortcutIntent)
                .build()
            dynamicList.add(shortcut)
        }

        try {
            shortcutManager.dynamicShortcuts = dynamicList
        } catch (_: Exception) {
            // Cihaz başlatıcısı sınırı aşılırsa uygulama akışını bozma.
        }
    }

    private fun requestPinAssistantShortcut(
        id: String,
        shortLabel: String,
        command: String,
    ): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        val shortcutManager = getSystemService(ShortcutManager::class.java) ?: return false
        if (!shortcutManager.isRequestPinShortcutSupported) return false

        val uri = Uri.Builder()
            .scheme("subscriptionmanager")
            .authority("assistant")
            .appendQueryParameter("q", command)
            .appendQueryParameter("source", "google_assistant")
            .build()

        val shortcutIntent = Intent(Intent.ACTION_VIEW, uri, this, MainActivity::class.java)
        val info = ShortcutInfo.Builder(this, "pin_${id.replace(Regex("[^a-zA-Z0-9_]"), "_")}")
            .setShortLabel(shortLabel.take(24))
            .setLongLabel(command.take(48).ifEmpty { shortLabel })
            .setIcon(Icon.createWithResource(this, R.mipmap.ic_launcher))
            .setIntent(shortcutIntent)
            .build()

        return try {
            shortcutManager.requestPinShortcut(info, null)
        } catch (_: Exception) {
            false
        }
    }

    /**
     * Google Assistant App Actions (BII / Custom Intent), Android Kısayolları,
     * Sesli Arama (`SEARCH_ACTION`), Not/Metin Gönderimi (`ACTION_SEND`) ve
     * Derin Bağlantılardan (`subscriptionmanager://assistant?...`) gelen
     * parametreleri tek bir komut haritasına çevirir.
     */
    private fun extractCommandPayload(intent: Intent?): Map<String, Any?>? {
        if (intent == null) return null
        val action = intent.action ?: ""
        val extras = intent.extras

        // 1) Derin bağlantı URI kontrolü
        val data: Uri? = intent.data
        if (data != null) {
            val scheme = data.scheme?.lowercase(Locale.ROOT) ?: ""
            val host = data.host?.lowercase(Locale.ROOT) ?: ""
            val path = data.path?.lowercase(Locale.ROOT) ?: ""

            // Widget'ın normal ana ekran açılışını sesli komut sayma
            if (scheme == "subscriptionmanager" && host == "dashboard" && data.query.isNullOrEmpty()) {
                return null
            }

            val isAssistantUri = scheme == "subscriptionmanager" ||
                scheme == "abonelikyoneticisi" ||
                (host == "quantro11.github.io" && path.contains("assistant"))

            if (isAssistantUri) {
                val map = mutableMapOf<String, Any?>(
                    "source" to (data.getQueryParameter("source") ?: "google_assistant"),
                )
                for (name in data.queryParameterNames) {
                    map[name] = data.getQueryParameter(name)
                }

                // App Actions BII parametrelerini URI ile birleştir
                val bii = data.getQueryParameter("bii")
                val extraFeature = extras?.getString("feature")?.trim()
                val extraThing = extras?.getString("thing_name")?.trim()
                val extraSub = extras?.getString("subscription_name")?.trim()
                val extraCmd = extras?.getString("voice_command")?.trim()

                if (!extraCmd.isNullOrEmpty()) {
                    map["query"] = extraCmd
                } else if (!extraSub.isNullOrEmpty() && map["name"] == null) {
                    map["name"] = extraSub
                } else if (!extraThing.isNullOrEmpty()) {
                    if (containsExplicitVerb(extraThing)) {
                        map["query"] = extraThing
                    } else if (bii == "create_thing") {
                        map["action"] = "add"
                        map["name"] = extraThing
                    } else {
                        map["action"] = "detail"
                        map["name"] = extraThing
                    }
                } else if (!extraFeature.isNullOrEmpty()) {
                    applyFeatureParameter(map, extraFeature)
                }

                if (map.size > 1) return map
            }
        }

        // 2) Google Assistant Sesli Arama ("Hey Google, Abonelik Yöneticisi'nde ... ara")
        if (action == "com.google.android.gms.actions.SEARCH_ACTION" ||
            action == Intent.ACTION_SEARCH
        ) {
            val query = intent.getStringExtra(SearchManager.QUERY)?.trim()
            if (!query.isNullOrEmpty()) {
                return mapOf(
                    "query" to query,
                    "source" to "google_assistant",
                )
            }
        }

        // 3) Google Assistant Not / Metin Gönderimi ("Abonelik Yöneticisi'ne not al: ...")
        if (action == "com.google.android.gms.actions.CREATE_NOTE" ||
            action == Intent.ACTION_SEND
        ) {
            val sharedText = intent.getStringExtra(Intent.EXTRA_TEXT)?.trim()
            if (!sharedText.isNullOrEmpty()) {
                return mapOf(
                    "query" to sharedText,
                    "source" to "google_assistant",
                )
            }
        }

        // 4) Doğrudan Intent Extra ile gelen App Action parametreleri
        if (extras != null && action != Intent.ACTION_MAIN) {
            val voiceCmd = extras.getString("voice_command")?.trim()
            if (!voiceCmd.isNullOrEmpty()) {
                return mapOf("query" to voiceCmd, "source" to "google_assistant")
            }
            val subName = extras.getString("subscription_name")?.trim()
            val intentOp = extras.getString("assistant_action")?.trim()
            if (!subName.isNullOrEmpty() && !intentOp.isNullOrEmpty()) {
                return mapOf(
                    "action" to intentOp,
                    "name" to subName,
                    "source" to "google_assistant",
                )
            }
            val feature = extras.getString("feature")?.trim()
            if (!feature.isNullOrEmpty()) {
                val map = mutableMapOf<String, Any?>("source" to "google_assistant")
                applyFeatureParameter(map, feature)
                return map
            }
        }

        return null
    }

    private fun applyFeatureParameter(map: MutableMap<String, Any?>, feature: String) {
        when (feature.lowercase(Locale.ROOT)) {
            "monthly_summary", "summary" -> map["action"] = "monthly_summary"
            "upcoming_renewals", "upcoming" -> map["action"] = "upcoming"
            "price_increases", "zam" -> map["action"] = "price_increases"
            "voice_assistant" -> {
                map["action"] = "open"
                map["screen"] = "voice_assistant"
            }
            "add_subscription" -> {
                map["action"] = "open"
                map["screen"] = "add"
            }
            "insights" -> {
                map["action"] = "open"
                map["screen"] = "insights"
            }
            "calendar" -> {
                map["action"] = "open"
                map["screen"] = "calendar"
            }
            "delete_youtube" -> {
                map["action"] = "delete"
                map["name"] = "YouTube"
            }
            else -> map["query"] = feature
        }
    }

    private fun containsExplicitVerb(text: String): Boolean {
        val lower = text.lowercase(Locale.forLanguageTag("tr-TR"))
        val verbs = listOf(
            "sil", "kaldır", "kaldir", "iptal", "ekle", "oluştur", "olustur",
            "fiyat", "güncelle", "guncelle", "ödeme", "odeme", "bütçe", "butce",
            "gider", "toplam", "listele", "aktif", "durdur", "delete", "cancel", "add",
        )
        return verbs.any { lower.contains(it) }
    }

    override fun onDestroy() {
        tts?.stop()
        tts?.shutdown()
        tts = null
        super.onDestroy()
    }
}
