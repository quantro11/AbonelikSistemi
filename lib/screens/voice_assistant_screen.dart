import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../services/voice_assistant_service.dart';

/// Siri, Google Assistant ve uygulama içi tam yetkili sesli komut merkezi.
class VoiceAssistantScreen extends StatefulWidget {
  const VoiceAssistantScreen({super.key});

  @override
  State<VoiceAssistantScreen> createState() => _VoiceAssistantScreenState();
}

class _VoiceAssistantScreenState extends State<VoiceAssistantScreen> {
  static const List<String> _quickExamples = [
    'YouTube aboneliğini sil',
    'Aylık 169 TL Exxen aboneliği ekle',
    'Netflix aboneliğini iptal et',
    'Aylık toplam giderim ne kadar?',
    'Yaklaşan ödemeler neler?',
    'En pahalı aboneliğim hangisi?',
    'Zam gelen abonelikler',
    'YouTube ödemesini kaydet',
    'Aylık bütçeyi 1500 TL yap',
  ];

  final TextEditingController _commandController = TextEditingController();
  final DateFormat _timeFormat = DateFormat('dd.MM HH:mm');

  bool _enabled = true;
  bool _fullAccess = true;
  bool _bypassPin = true;
  bool _ttsEnabled = true;
  bool _loading = true;
  bool _running = false;
  AssistantExecutionResult? _lastResult;
  List<AssistantHistoryEntry> _history = const [];

  @override
  void initState() {
    super.initState();
    _loadState();
    VoiceAssistantService.instance.revision.addListener(_loadState);
  }

  @override
  void dispose() {
    VoiceAssistantService.instance.revision.removeListener(_loadState);
    _commandController.dispose();
    super.dispose();
  }

  Future<void> _loadState() async {
    final service = VoiceAssistantService.instance;
    final enabled = await service.isEnabled();
    final fullAccess = await service.isFullAccessEnabled();
    final bypassPin = await service.isBypassPinEnabled();
    final tts = await service.isTtsEnabled();
    final history = await service.getHistory();
    if (!mounted) return;
    setState(() {
      _enabled = enabled;
      _fullAccess = fullAccess;
      _bypassPin = bypassPin;
      _ttsEnabled = tts;
      _history = history;
      _loading = false;
    });
  }

  Future<void> _runTextCommand([String? preset]) async {
    final text = (preset ?? _commandController.text).trim();
    if (text.isEmpty || _running) return;
    if (preset != null) {
      _commandController.text = preset;
    }

    setState(() => _running = true);
    final res = await VoiceAssistantService.instance.executeCommand(
      text,
      source: 'in_app',
      speakReply: _ttsEnabled,
    );
    HapticFeedback.mediumImpact();
    if (!mounted) return;
    setState(() {
      _lastResult = res;
      _running = false;
    });
    await _loadState();
  }

  Future<void> _startMicListening() async {
    if (_running) return;
    setState(() => _running = true);
    final res = await VoiceAssistantService.instance.listenAndExecute();
    if (!mounted) return;
    setState(() {
      if (res != null) _lastResult = res;
      _running = false;
    });
    await _loadState();
  }

  Future<void> _pinCurrentCommandShortcut() async {
    final cmd = _commandController.text.trim().isEmpty
        ? 'YouTube aboneliğini sil'
        : _commandController.text.trim();
    final ok = await VoiceAssistantService.instance.requestPinShortcut(
      id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
      shortLabel: cmd.length > 20 ? '${cmd.substring(0, 18)}…' : cmd,
      command: cmd,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Kısayol sabitleme isteği işletim sistemine gönderildi.'
              : 'Derin bağlantı kopyalandı; Kestirmeler / Google Asistan Rutinlerine ekleyebilirsiniz.',
        ),
      ),
    );
    if (!ok) {
      final encoded = Uri.encodeQueryComponent(cmd);
      await Clipboard.setData(
        ClipboardData(text: 'subscriptionmanager://assistant?q=$encoded'),
      );
    }
  }

  Future<void> _copyDeepLink(String command) async {
    final encoded = Uri.encodeQueryComponent(command);
    final link = 'subscriptionmanager://assistant?q=$encoded';
    await Clipboard.setData(ClipboardData(text: link));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Bağlantı kopyalandı: $link')),
    );
  }

  String _sourceBadge(String source) {
    switch (source) {
      case 'siri':
        return 'Siri';
      case 'google_assistant':
        return 'Google Asistan';
      case 'in_app_voice':
        return 'Mikrofon';
      case 'shortcut':
        return 'Kısayol';
      default:
        return 'Uygulama İçi';
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Siri & Google Asistan'),
        actions: [
          IconButton(
            icon: const Icon(Icons.mic_outlined),
            tooltip: 'Sesle Komut Ver',
            onPressed: _running ? null : _startMicListening,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _buildHeroConsole(colorScheme),
                if (_lastResult != null) ...[
                  const SizedBox(height: 12),
                  _buildLastResultCard(_lastResult!, colorScheme),
                ],
                const SizedBox(height: 24),
                Text(
                  'Hızlı Komut Örnekleri (Dokun & Çalıştır)',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _quickExamples.map((example) {
                    return ActionChip(
                      avatar: const Icon(Icons.bolt, size: 16),
                      label: Text(example),
                      onPressed: _running ? null : () => _runTextCommand(example),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 28),
                Text(
                  'Yetki ve Güvenlik Ayarları',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Card(
                  child: Column(
                    children: [
                      SwitchListTile(
                        secondary: const Icon(Icons.record_voice_over_outlined),
                        title: const Text('Sesli Asistan Entegrasyonu'),
                        subtitle: const Text(
                          'Siri, Google Asistan ve derin bağlantı komutlarını kabul et',
                        ),
                        value: _enabled,
                        onChanged: (val) async {
                          await VoiceAssistantService.instance.setEnabled(val);
                          await _loadState();
                        },
                      ),
                      const Divider(height: 1),
                      SwitchListTile(
                        secondary: const Icon(Icons.verified_user_outlined),
                        title: const Text('Tam Yetki Modu'),
                        subtitle: const Text(
                          'Silme, ekleme, fiyat/bütçe/kur güncelleme ve ödeme kaydını onaysız yürüt',
                        ),
                        value: _fullAccess,
                        onChanged: _enabled
                            ? (val) async {
                                await VoiceAssistantService.instance
                                    .setFullAccessEnabled(val);
                                await _loadState();
                              }
                            : null,
                      ),
                      const Divider(height: 1),
                      SwitchListTile(
                        secondary: const Icon(Icons.lock_open_outlined),
                        title: const Text('Asistan Komutlarında PIN Kilidini Atla'),
                        subtitle: const Text(
                          'Siri ve Google Asistan cihaz doğrulamasından geçtiğinde doğrudan çalıştır',
                        ),
                        value: _bypassPin,
                        onChanged: _enabled
                            ? (val) async {
                                await VoiceAssistantService.instance
                                    .setBypassPinEnabled(val);
                                await _loadState();
                              }
                            : null,
                      ),
                      const Divider(height: 1),
                      SwitchListTile(
                        secondary: const Icon(Icons.volume_up_outlined),
                        title: const Text('Sesli Geri Bildirim (TTS)'),
                        subtitle: const Text(
                          'Komut tamamlandığında sonucu Türkçe sesli oku',
                        ),
                        value: _ttsEnabled,
                        onChanged: _enabled
                            ? (val) async {
                                await VoiceAssistantService.instance
                                    .setTtsEnabled(val);
                                await _loadState();
                              }
                            : null,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 28),
                _buildSiriGuideCard(colorScheme),
                const SizedBox(height: 16),
                _buildGoogleAssistantGuideCard(colorScheme),
                const SizedBox(height: 28),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Son Çalıştırılan Komutlar',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (_history.isNotEmpty)
                      TextButton(
                        onPressed: () async {
                          await VoiceAssistantService.instance.clearHistory();
                          await _loadState();
                        },
                        child: const Text('Temizle'),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_history.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'Henüz sesli asistan komutu çalıştırılmadı.',
                        style: TextStyle(color: colorScheme.onSurfaceVariant),
                      ),
                    ),
                  )
                else
                  Card(
                    child: Column(
                      children: [
                        for (var i = 0; i < _history.length; i++) ...[
                          if (i > 0) const Divider(height: 1),
                          ListTile(
                            leading: Icon(
                              _history[i].success
                                  ? Icons.check_circle_outline
                                  : Icons.error_outline,
                              color: _history[i].success
                                  ? Colors.green
                                  : colorScheme.error,
                            ),
                            title: Text(
                              _history[i].command,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            subtitle: Text(
                              '${_history[i].response}\n'
                              '${_sourceBadge(_history[i].source)} • ${_timeFormat.format(_history[i].timestamp)}',
                            ),
                            isThreeLine: true,
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _buildHeroConsole(ColorScheme colorScheme) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF283593), Color(0xFF1565C0)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.graphic_eq, color: Colors.white),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Tam Yetkili Sesli Komut Konsolu',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Abonelik ekleme, silme, iptal, fiyat güncelleme, ödeme kaydı, '
            'bütçe/kur ayarı ve finansal analizlerin tamamını sesle yönetin.',
            style: TextStyle(color: Colors.white70, fontSize: 13),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _commandController,
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => _runTextCommand(),
            style: const TextStyle(color: Colors.white),
            decoration: InputDecoration(
              hintText: 'Örn: YouTube aboneliğini sil',
              hintStyle: const TextStyle(color: Colors.white60),
              filled: true,
              fillColor: Colors.white.withValues(alpha: 0.14),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              suffixIcon: IconButton(
                icon: const Icon(Icons.send, color: Colors.white),
                tooltip: 'Çalıştır',
                onPressed: _running ? null : _runTextCommand,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: const Color(0xFF283593),
                ),
                onPressed: _running ? null : _startMicListening,
                icon: _running
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.mic),
                label: Text(_running ? 'İşleniyor...' : 'Mikrofonla Söyle'),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white54),
                ),
                onPressed: _pinCurrentCommandShortcut,
                icon: const Icon(Icons.push_pin_outlined, size: 18),
                label: const Text('Asistan Kısayolu Ekle'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLastResultCard(
    AssistantExecutionResult res,
    ColorScheme colorScheme,
  ) {
    final bg = res.success
        ? colorScheme.primaryContainer
        : colorScheme.errorContainer;
    final fg = res.success
        ? colorScheme.onPrimaryContainer
        : colorScheme.onErrorContainer;
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              res.success ? Icons.check_circle : Icons.warning_amber_rounded,
              color: fg,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    res.title,
                    style: TextStyle(
                      color: fg,
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    res.spokenResponse,
                    style: TextStyle(color: fg, fontSize: 13),
                  ),
                ],
              ),
            ),
            IconButton(
              icon: Icon(Icons.volume_up, color: fg),
              tooltip: 'Sesli Oku',
              onPressed: () =>
                  VoiceAssistantService.instance.speak(res.spokenResponse),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSiriGuideCard(ColorScheme colorScheme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.apple, color: colorScheme.primary),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Apple Siri & Kestirmeler (App Intents)',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Uygulama iOS 16.4+ üzerinde yerleşik AppShortcutsProvider ile '
              'ek kurulum gerektirmeden Siri\'ye kaydolur. Doğrudan şu cümleleri söyleyebilirsiniz:',
              style: TextStyle(fontSize: 13, color: colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 10),
            const Text(
              '• "Hey Siri, Abonelik Yöneticisi içinde YouTube aboneliğini sil"\n'
              '• "Hey Siri, Abonelik Yöneticisi içinde Netflix aboneliğini iptal et"\n'
              '• "Hey Siri, Abonelik Yöneticisi içine Spotify aboneliği ekle"\n'
              '• "Hey Siri, Abonelik Yöneticisi aylık giderim ne kadar"\n'
              '• "Hey Siri, Abonelik Yöneticisi sesli komut çalıştır"',
              style: TextStyle(fontSize: 13, height: 1.5),
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => _copyDeepLink('YouTube aboneliğini sil'),
                icon: const Icon(Icons.copy, size: 16),
                label: const Text('Kestirmeler URL Şemasını Kopyala'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGoogleAssistantGuideCard(ColorScheme colorScheme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.assistant_outlined, color: colorScheme.primary),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Google Asistan (App Actions & Kısayollar)',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Android App Actions (shortcuts.xml) ve aktif abonelikleriniz için '
              'otomatik üretilen dinamik kısayollar Google Asistan Rutinleri ile '
              'doğrudan çalışır:',
              style: TextStyle(fontSize: 13, color: colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 10),
            const Text(
              '• "Hey Google, Abonelik Yöneticisi\'nde YouTube aboneliğini sil"\n'
              '• "Hey Google, Abonelik Yöneticisi\'nde aylık gideri aç"\n'
              '• "Hey Google, Abonelik Yöneticisi\'nde yaklaşan ödemeleri göster"\n'
              '• "Hey Google, Abonelik Yöneticisi\'ne not al: Aylık 150 TL Exxen ekle"',
              style: TextStyle(fontSize: 13, height: 1.5),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: () => VoiceAssistantService.instance
                      .requestPinShortcut(
                        id: 'delete_youtube',
                        shortLabel: 'YouTube Sil',
                        command: 'YouTube aboneliğini sil',
                      )
                      .then((ok) {
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              ok
                                  ? '"YouTube Sil" kısayolu sabitleniyor.'
                                  : 'Bu cihazda sabitleme desteklenmiyor.',
                            ),
                          ),
                        );
                      }),
                  icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                  label: const Text('"YouTube Sil" Kısayolu Sabitle'),
                ),
                OutlinedButton.icon(
                  onPressed: () => VoiceAssistantService.instance
                      .requestPinShortcut(
                        id: 'monthly_total',
                        shortLabel: 'Aylık Gider',
                        command: 'Aylık toplam giderim ne kadar?',
                      )
                      .then((ok) {
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              ok
                                  ? '"Aylık Gider" kısayolu sabitleniyor.'
                                  : 'Bu cihazda sabitleme desteklenmiyor.',
                            ),
                          ),
                        );
                      }),
                  icon: const Icon(Icons.analytics_outlined, size: 18),
                  label: const Text('"Aylık Gider" Sabitle'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
