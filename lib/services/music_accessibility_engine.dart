import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../config/nexus_theme.dart';
import '../models/music_accessibility_models.dart';
import 'backends_service.dart';
import 'firebase_service.dart';
import 'music_accessibility_contracts.dart';

/// Motor plugável de reconhecimento musical e acessibilidade (Libras + TTS + FCM + Banner).
///
/// Características:
/// - Inicializa junto com o ciclo de vida do aplicativo (sem exigir abertura prévia de Ajuda).
/// - Respeita precedência estrita: `ownerFlags` (painel PHP isolado / espelho Dart) define
///   disponibilidade; `userPreferences` define preferência ativa dentro do liberado.
/// - Troca dinâmica de provedores em runtime.
/// - Deduplicação por `matchId` / janela de tempo (`dedupWindowSec`).
/// - Ponte Kotlin via `MethodChannel` e `EventChannel` com controle explícito de
///   `ForegroundService`, duty-cycle e fallback DRM/permissão.
class NexusMusicAccessibilityEngine extends ChangeNotifier
    with WidgetsBindingObserver {
  NexusMusicAccessibilityEngine._();
  static final NexusMusicAccessibilityEngine instance =
      NexusMusicAccessibilityEngine._();

  static const String methodChannelName =
      'com.nexus.gestaotributaria/music_accessibility';
  static const String eventChannelName =
      'com.nexus.gestaotributaria/music_accessibility_events';
  static const String isolatedPhpPanelFile =
      'painel_dono_musica_acessibilidade.php';

  static const String _prefRegistryKey = 'nexus_music_acc_registry_v1';
  static const String _prefUserCfgKey = 'nexus_music_acc_user_cfg_v1';
  static const String _prefPanelUrlKey = 'nexus_music_acc_panel_url_v1';

  static const MethodChannel _methodChannel = MethodChannel(methodChannelName);
  static const EventChannel _eventChannel = EventChannel(eventChannelName);

  ProviderRegistryConfig _registry = ProviderRegistryConfig.defaults();
  AppOutputConfig _userPreferences = AppOutputConfig.defaultUserPreferences();

  late MusicRecognitionProvider _musicProvider =
      PluginProviderFactory.buildMusicProvider(
    _registry.findMusicProvider(_registry.activeMusicProviderId)!,
  );
  late LibrasProvider _librasProvider =
      PluginProviderFactory.buildLibrasProvider(
    _registry.findLibrasProvider(_registry.activeLibrasProviderId)!,
  );
  late TtsProvider _ttsProvider = PluginProviderFactory.buildTtsProvider(
    _registry.findTtsProvider(_registry.activeTtsProviderId)!,
  );

  bool _bootstrapped = false;
  bool _serviceRunning = false;
  bool _drmBlocked = false;
  String _lastStatusMessage = 'Motor pronto (aguardando liberação do dono).';
  String _panelBaseUrl = '';
  String _ownerPanelBearerToken = '';
  bool _recognizingInFlight = false;

  MusicMatchResult? _activeBannerMatch;
  LibrasDisplayPayload? _activeLibrasPayload;
  Timer? _bannerAutoDismissTimer;
  StreamSubscription<dynamic>? _nativeEventSub;

  final Map<String, DateTime> _recentMatchTimestamps = {};
  final List<Map<String, dynamic>> _eventLog = [];

  bool get isBootstrapped => _bootstrapped;
  bool get isServiceRunning => _serviceRunning;
  bool get isDrmBlocked => _drmBlocked;
  bool get isRecognizing => _recognizingInFlight;
  String get lastStatusMessage => _lastStatusMessage;
  String get ownerPanelUrl => _resolvePanelUrl();
  ProviderRegistryConfig get registry => _registry;
  AppOutputConfig get ownerFlags => _registry.ownerFlags;
  AppOutputConfig get userPreferences => _userPreferences;
  AppOutputConfig get effectiveConfig =>
      _userPreferences.applyOwnerConstraints(_registry.ownerFlags);
  MusicMatchResult? get activeBannerMatch => _activeBannerMatch;
  LibrasDisplayPayload? get activeLibrasPayload => _activeLibrasPayload;
  List<Map<String, dynamic>> get eventLog => List.unmodifiable(_eventLog);

  String _resolvePanelUrl() {
    if (_panelBaseUrl.trim().isNotEmpty) return _panelBaseUrl.trim();
    final domain = NexusBackendsService.instance.backendDomain
        .replaceAll(RegExp(r'/+$'), '');
    return '$domain/$isolatedPhpPanelFile';
  }

  Future<void> setCustomPanelUrl(String url) async {
    _panelBaseUrl = url.trim();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefPanelUrlKey, _panelBaseUrl);
    notifyListeners();
  }

  /// Bootstrap seguro acionado junto à inicialização do app.
  Future<void> bootstrap({bool syncRemote = true}) async {
    if (_bootstrapped) {
      if (syncRemote) {
        unawaited(syncPublicConfigFromPhp());
      }
      return;
    }
    _bootstrapped = true;

    try {
      WidgetsBinding.instance.addObserver(this);
    } catch (_) {}

    await _loadLocalState();
    _rebuildProviders();
    _attachNativeEventStream();

    if (syncRemote) {
      unawaited(syncPublicConfigFromPhp());
    }

    // Inicia serviço nativo apenas se já estiver efetivamente habilitado.
    if (effectiveConfig.enableMusicRecognition &&
        (effectiveConfig.sourceMicAmbient ||
            effectiveConfig.sourceInternalAudio)) {
      unawaited(startNativeForegroundService());
    }

    notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _bootstrapped) {
      unawaited(refreshNativeServiceStatus());
      unawaited(syncPublicConfigFromPhp());
    }
  }

  Future<void> _loadLocalState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _panelBaseUrl = prefs.getString(_prefPanelUrlKey) ?? '';

      final rawRegistry = prefs.getString(_prefRegistryKey);
      if (rawRegistry != null && rawRegistry.isNotEmpty) {
        final decoded = jsonDecode(rawRegistry);
        if (decoded is Map) {
          _registry = ProviderRegistryConfig.fromJson(
            Map<String, dynamic>.from(decoded),
            fallback: ProviderRegistryConfig.defaults(),
          );
        }
      }

      final rawUser = prefs.getString(_prefUserCfgKey);
      if (rawUser != null && rawUser.isNotEmpty) {
        final decoded = jsonDecode(rawUser);
        if (decoded is Map) {
          _userPreferences = AppOutputConfig.fromJson(
            Map<String, dynamic>.from(decoded),
            fallback: AppOutputConfig.defaultUserPreferences(),
          );
        }
      }
    } catch (e) {
      debugPrint('[MusicAccessibilityEngine] loadLocalState fallback: $e');
    }
  }

  Future<void> _persistLocalState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // Nunca grava credenciais privadas no SharedPreferences em texto claro.
      await prefs.setString(
        _prefRegistryKey,
        jsonEncode(_registry.toJson(includeCredentials: false)),
      );
      await prefs.setString(
        _prefUserCfgKey,
        jsonEncode(_userPreferences.toJson()),
      );
    } catch (_) {}
  }

  void _rebuildProviders() {
    final mCfg =
        _registry.findMusicProvider(_registry.activeMusicProviderId) ??
            _registry.musicProviders.first;
    final lCfg =
        _registry.findLibrasProvider(_registry.activeLibrasProviderId) ??
            _registry.librasProviders.first;
    final tCfg = _registry.findTtsProvider(_registry.activeTtsProviderId) ??
        _registry.ttsProviders.first;

    _musicProvider = PluginProviderFactory.buildMusicProvider(mCfg);
    _librasProvider = PluginProviderFactory.buildLibrasProvider(lCfg);
    _ttsProvider = PluginProviderFactory.buildTtsProvider(tCfg);
  }

  /// Atualiza as preferências do usuário (limitadas pela precedência do dono).
  Future<void> updateUserPreferences(AppOutputConfig next) async {
    _userPreferences = next;
    await _persistLocalState();

    final eff = effectiveConfig;
    if (!eff.enableMusicRecognition && _serviceRunning) {
      await stopNativeForegroundService();
    } else if (_serviceRunning) {
      await updateNativeDutyCycle(
        listenDurationSec: _registry.listenDurationSec,
        pauseDurationSec: _registry.pauseDurationSec,
      );
    }
    if (!eff.outputLibras) {
      _activeLibrasPayload = null;
    }
    if (!eff.outputLocalBanner) {
      _activeBannerMatch = null;
    }
    if (!eff.outputTts) {
      await _ttsProvider.stop();
    }
    notifyListeners();
  }

  /// Troca dinâmica de provedores e/ou flags globais do dono em runtime.
  Future<void> applyRegistry(
    ProviderRegistryConfig nextRegistry, {
    bool persist = true,
  }) async {
    _registry = nextRegistry;
    _rebuildProviders();
    if (persist) {
      await _persistLocalState();
    }
    final eff = effectiveConfig;
    if (!eff.enableMusicRecognition && _serviceRunning) {
      await stopNativeForegroundService();
    } else if (_serviceRunning) {
      await updateNativeDutyCycle(
        listenDurationSec: _registry.listenDurationSec,
        pauseDurationSec: _registry.pauseDurationSec,
      );
    }
    _appendLog(
      'registry_updated',
      'Registro atualizado: music=${_musicProvider.providerId}, libras=${_librasProvider.providerId}, tts=${_ttsProvider.providerId}',
    );
    notifyListeners();
  }

  /// Sincroniza apenas flags públicas + metadados de provedores (SEM credenciais).
  Future<bool> syncPublicConfigFromPhp() async {
    try {
      final url = _resolvePanelUrl();
      final sep = url.contains('?') ? '&' : '?';
      final resp = await http
          .get(Uri.parse('$url${sep}api=public_config'))
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode < 200 || resp.statusCode >= 300) return false;
      final decoded = jsonDecode(resp.body);
      if (decoded is Map && decoded['registry'] is Map) {
        final merged = ProviderRegistryConfig.fromJson(
          Map<String, dynamic>.from(decoded['registry'] as Map),
          fallback: _registry,
        );
        await applyRegistry(merged, persist: true);
        _lastStatusMessage = 'Configuração sincronizada com o painel do dono.';
        notifyListeners();
        return true;
      }
    } catch (_) {
      // Silencioso em modo offline/local.
    }
    return false;
  }

  /// Autentica sessão de dono no painel PHP isolado (usuário e senha WP Admin).
  Future<Map<String, dynamic>> loginOwnerPanel({
    required String username,
    required String password,
  }) async {
    try {
      final url = _resolvePanelUrl();
      final sep = url.contains('?') ? '&' : '?';
      final resp = await http
          .post(
            Uri.parse('$url${sep}api=owner_login'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'username': username.trim(),
              'password': password,
            }),
          )
          .timeout(const Duration(seconds: 15));
      final decoded = jsonDecode(resp.body);
      if (decoded is Map) {
        final map = Map<String, dynamic>.from(decoded);
        if (map['ok'] == true && (map['token'] ?? '').toString().isNotEmpty) {
          _ownerPanelBearerToken = map['token'].toString();
          await fetchOwnerConfigFromPhp();
        }
        return map;
      }
      return {'ok': false, 'error': 'Resposta inválida do painel PHP.'};
    } catch (e) {
      return {'ok': false, 'error': 'Falha de conexão com painel PHP: $e'};
    }
  }

  Future<Map<String, dynamic>> fetchOwnerConfigFromPhp() async {
    if (_ownerPanelBearerToken.isEmpty) {
      return {'ok': false, 'error': 'Autentique-se como dono (WP Admin) primeiro.'};
    }
    try {
      final url = _resolvePanelUrl();
      final sep = url.contains('?') ? '&' : '?';
      final resp = await http.get(
        Uri.parse('$url${sep}api=owner_config'),
        headers: {'Authorization': 'Bearer $_ownerPanelBearerToken'},
      ).timeout(const Duration(seconds: 12));
      final decoded = jsonDecode(resp.body);
      if (decoded is Map && decoded['registry'] is Map) {
        final reg = ProviderRegistryConfig.fromJson(
          Map<String, dynamic>.from(decoded['registry'] as Map),
          fallback: _registry,
        );
        await applyRegistry(reg, persist: true);
        return {'ok': true, 'registry': reg};
      }
      return decoded is Map
          ? Map<String, dynamic>.from(decoded)
          : {'ok': false, 'error': 'Resposta inválida.'};
    } catch (e) {
      return {'ok': false, 'error': '$e'};
    }
  }

  Future<Map<String, dynamic>> saveOwnerConfigToPhp(
    ProviderRegistryConfig nextRegistry,
  ) async {
    // Atualiza localmente o espelho Dart imediatamente (prioridade local de sessão dona).
    await applyRegistry(nextRegistry, persist: true);

    if (_ownerPanelBearerToken.isEmpty) {
      return {
        'ok': false,
        'local_saved': true,
        'error':
            'Espelho salvo localmente no app. Entre com usuário/senha WP Admin para persistir no painel PHP isolado.',
      };
    }
    try {
      final url = _resolvePanelUrl();
      final sep = url.contains('?') ? '&' : '?';
      final resp = await http
          .post(
            Uri.parse('$url${sep}api=owner_save'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $_ownerPanelBearerToken',
            },
            body: jsonEncode({
              'registry': nextRegistry.toJson(includeCredentials: true),
            }),
          )
          .timeout(const Duration(seconds: 15));
      final decoded = jsonDecode(resp.body);
      if (decoded is Map) {
        final map = Map<String, dynamic>.from(decoded);
        if (map['ok'] == true && map['registry'] is Map) {
          await applyRegistry(
            ProviderRegistryConfig.fromJson(
              Map<String, dynamic>.from(map['registry'] as Map),
              fallback: nextRegistry,
            ),
            persist: true,
          );
        }
        return map;
      }
      return {'ok': false, 'error': 'Resposta inválida ao salvar no PHP.'};
    } catch (e) {
      return {'ok': false, 'local_saved': true, 'error': 'Falha HTTP: $e'};
    }
  }

  // ==========================================================================
  // PIPELINE DE RECONHECIMENTO, DEDUPLICAÇÃO E DISPATCH PLUGÁVEL
  // ==========================================================================

  Future<MusicMatchResult?> processAudioSample({
    required Uint8List wavBytes,
    required AudioCaptureSource source,
    int durationSec = 8,
    String? chromaprintFingerprint,
    bool usePhpProxy = true,
  }) async {
    final eff = effectiveConfig;
    if (!eff.enableMusicRecognition) return null;
    if (_recognizingInFlight) return null;

    _recognizingInFlight = true;
    notifyListeners();
    try {
      final match = await _musicProvider.recognizeSample(
        audioBytes: wavBytes,
        source: source,
        durationSec: durationSec,
        chromaprintFingerprint: chromaprintFingerprint,
        proxyUrl: usePhpProxy ? _resolvePanelUrl() : null,
        proxyAuthToken:
            _ownerPanelBearerToken.isNotEmpty ? _ownerPanelBearerToken : null,
      );
      if (match != null) {
        await dispatchRecognizedMatch(match);
      } else {
        _lastStatusMessage =
            'Amostra analisada (${source.label}): nenhuma música identificada.';
      }
      return match;
    } catch (e) {
      _lastStatusMessage = 'Falha no provedor ${_musicProvider.providerId}: $e';
      _appendLog('recognition_error', _lastStatusMessage);
      return null;
    } finally {
      _recognizingInFlight = false;
      notifyListeners();
    }
  }

  /// Dispara apenas os canais efetivamente habilitados após deduplicação por
  /// `matchId` / janela de tempo (`dedupWindowSec`).
  Future<bool> dispatchRecognizedMatch(MusicMatchResult match) async {
    final eff = effectiveConfig;
    if (!eff.enableMusicRecognition) return false;

    final now = DateTime.now();
    final window = Duration(seconds: _registry.dedupWindowSec);
    _recentMatchTimestamps.removeWhere((_, ts) => now.difference(ts) > window);

    final key = match.dedupKey;
    final previous = _recentMatchTimestamps[key];
    if (previous != null && now.difference(previous) <= window) {
      _appendLog(
        'dedup_skipped',
        'Ignorado em janela (${_registry.dedupWindowSec}s): ${match.title} — ${match.artist}',
      );
      return false;
    }
    _recentMatchTimestamps[key] = now;

    final spokenText = match.spokenAnnouncement;
    _lastStatusMessage = spokenText;
    _appendLog('match_dispatched', '$spokenText [${match.source.code}]');

    // 1) Banner imediato local no topo (sem depender de rede)
    if (eff.outputLocalBanner) {
      _activeBannerMatch = match;
      _bannerAutoDismissTimer?.cancel();
      _bannerAutoDismissTimer = Timer(const Duration(seconds: 9), () {
        _activeBannerMatch = null;
        notifyListeners();
      });
      unawaited(
        NexusFirebaseService.instance.showLocalAlert(
          title: 'Música Reconhecida',
          body: '${match.title} — ${match.artist}',
          data: {
            'type': 'MUSIC_RECOGNIZED',
            ...match.toJson(),
          },
        ),
      );
    }

    // 2) Push FCM via endpoint/proxy do painel PHP isolado (quando configurado)
    if (eff.outputFcmPush) {
      unawaited(_dispatchFcmEventToPhp(match));
    }

    // 3) Acessibilidade em Libras (legenda + datilologia + slot VLibras/avatar)
    if (eff.outputLibras) {
      try {
        _activeLibrasPayload =
            await _librasProvider.translateAndDisplay(spokenText);
      } catch (e) {
        _appendLog('libras_error', '$e');
      }
    }

    // 4) Síntese de voz TTS (com fallback seguro para TTS nativo do aparelho)
    if (eff.outputTts) {
      final activeTtsCfg =
          _registry.findTtsProvider(_registry.activeTtsProviderId);
      unawaited(
        _ttsProvider.speak(
          spokenText,
          voiceId: activeTtsCfg?.voiceId,
          languageCode: activeTtsCfg?.languageCode ?? 'pt-BR',
        ),
      );
    }

    // 5) Webhook / Log opcional
    if (eff.outputWebhookOrLog) {
      unawaited(_dispatchOptionalWebhook(match));
    }

    notifyListeners();
    return true;
  }

  Future<void> _dispatchFcmEventToPhp(MusicMatchResult match) async {
    try {
      final url = _resolvePanelUrl();
      final sep = url.contains('?') ? '&' : '?';
      await http
          .post(
            Uri.parse('$url${sep}api=fcm_dispatch'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'match': match.toJson(),
              'title': 'Música Reconhecida',
              'body': '${match.title} — ${match.artist}',
              'spokenText': match.spokenAnnouncement,
            }),
          )
          .timeout(const Duration(seconds: 8));
    } catch (_) {}
  }

  Future<void> _dispatchOptionalWebhook(MusicMatchResult match) async {
    final target = _registry.webhookUrl.trim();
    if (target.isEmpty) return;
    try {
      await http
          .post(
            Uri.parse(target),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'event': 'music_recognized',
              'match': match.toJson(),
              'spokenText': match.spokenAnnouncement,
            }),
          )
          .timeout(const Duration(seconds: 8));
    } catch (_) {}
  }

  void dismissBanner() {
    _bannerAutoDismissTimer?.cancel();
    _activeBannerMatch = null;
    notifyListeners();
  }

  Future<void> dismissLibrasOverlay() async {
    _activeLibrasPayload = null;
    await _librasProvider.clear();
    notifyListeners();
  }

  void _appendLog(String type, String message) {
    _eventLog.insert(0, {
      'type': type,
      'message': message,
      'at': DateTime.now().toIso8601String(),
    });
    if (_eventLog.length > 40) {
      _eventLog.removeRange(40, _eventLog.length);
    }
  }

  // ==========================================================================
  // PONTE ANDROID NATIVA (KOTLIN METHODCHANNEL / EVENTCHANNEL)
  // ==========================================================================

  void _attachNativeEventStream() {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    _nativeEventSub?.cancel();
    try {
      _nativeEventSub = _eventChannel.receiveBroadcastStream().listen(
        (dynamic rawEvent) async {
          if (rawEvent is! Map) return;
          final map = Map<String, dynamic>.from(rawEvent);
          final eventType = (map['eventType'] ?? '').toString();
          final source = AudioCaptureSource.fromCode(map['source']?.toString());
          final message = (map['message'] ?? '').toString();

          if (eventType == 'audio_clip_ready' && map['wavBytes'] is Uint8List) {
            final bytes = map['wavBytes'] as Uint8List;
            final durSec =
                ((int.tryParse((map['durationMs'] ?? 8000).toString()) ?? 8000) /
                        1000)
                    .round()
                    .clamp(1, 30);
            _drmBlocked = false;
            await processAudioSample(
              wavBytes: bytes,
              source: source,
              durationSec: durSec,
            );
          } else if (eventType == 'drm_or_capture_blocked') {
            _drmBlocked = true;
            _lastStatusMessage = message.isNotEmpty
                ? message
                : 'Áudio interno bloqueado por DRM/sistema; fallback para microfone ambiente ativo.';
            _appendLog('drm_fallback', _lastStatusMessage);
            notifyListeners();
          } else if (eventType == 'permission_denied') {
            _lastStatusMessage = message.isNotEmpty
                ? message
                : 'Permissão de áudio/notificação negada pelo usuário.';
            _serviceRunning = false;
            _appendLog('permission_denied', _lastStatusMessage);
            notifyListeners();
          } else if (eventType == 'service_state') {
            _serviceRunning = map['running'] == true;
            if (message.isNotEmpty) _lastStatusMessage = message;
            notifyListeners();
          }
        },
        onError: (Object err) {
          debugPrint('[MusicAccessibilityEngine] EventChannel erro: $err');
        },
      );
    } catch (_) {}
  }

  Future<bool> startNativeForegroundService() async {
    final eff = effectiveConfig;
    if (!eff.enableMusicRecognition) {
      _lastStatusMessage =
          'Recurso desabilitado pelas flags do dono ou preferências do usuário.';
      notifyListeners();
      return false;
    }
    if (defaultTargetPlatform != TargetPlatform.android) {
      _lastStatusMessage =
          'ForegroundService disponível apenas em Android; use captura manual ou proxy PHP.';
      notifyListeners();
      return false;
    }
    try {
      final ok = await _methodChannel.invokeMethod<bool>('startService', {
        'enableMic': eff.sourceMicAmbient,
        'enableInternalAudio': eff.sourceInternalAudio,
        'listenDurationMs': _registry.listenDurationSec * 1000,
        'pauseDurationMs': _registry.pauseDurationSec * 1000,
      });
      _serviceRunning = ok == true;
      _lastStatusMessage = _serviceRunning
          ? 'Serviço ativo (ciclo ${_registry.listenDurationSec}s escuta / ${_registry.pauseDurationSec}s pausa).'
          : 'Não foi possível iniciar o serviço nativo (verifique permissões).';
      notifyListeners();
      return _serviceRunning;
    } on PlatformException catch (e) {
      _serviceRunning = false;
      _lastStatusMessage = 'Erro nativo Android: ${e.message ?? e.code}';
      notifyListeners();
      return false;
    } catch (e) {
      _serviceRunning = false;
      _lastStatusMessage = 'Bridge Android indisponível: $e';
      notifyListeners();
      return false;
    }
  }

  Future<void> stopNativeForegroundService() async {
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        await _methodChannel.invokeMethod('stopService');
      } catch (_) {}
    }
    _serviceRunning = false;
    _lastStatusMessage = 'Serviço de reconhecimento pausado.';
    notifyListeners();
  }

  Future<void> updateNativeDutyCycle({
    required int listenDurationSec,
    required int pauseDurationSec,
  }) async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _methodChannel.invokeMethod('updateDutyCycle', {
        'listenDurationMs': listenDurationSec * 1000,
        'pauseDurationMs': pauseDurationSec * 1000,
      });
    } catch (_) {}
  }

  Future<void> requestInternalAudioProjection() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _methodChannel.invokeMethod('requestMediaProjection');
    } catch (e) {
      _lastStatusMessage = 'AudioPlaybackCapture indisponível: $e';
      notifyListeners();
    }
  }

  Future<void> refreshNativeServiceStatus() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final res = await _methodChannel.invokeMapMethod<String, dynamic>(
        'getServiceStatus',
      );
      if (res != null) {
        _serviceRunning = res['running'] == true;
        _drmBlocked = res['drmBlocked'] == true;
        notifyListeners();
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _bannerAutoDismissTimer?.cancel();
    _nativeEventSub?.cancel();
    try {
      WidgetsBinding.instance.removeObserver(this);
    } catch (_) {}
    super.dispose();
  }
}

// ============================================================================
// OVERLAYS DESACOPLADOS (BANNER NO TOPO + SLOT DE LIBRAS / DATILOLOGIA)
// ============================================================================

/// Banner imediato exibido no topo da aplicação quando `outputLocalBanner` está ativo.
class NexusTopMusicBanner extends StatelessWidget {
  const NexusTopMusicBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: NexusMusicAccessibilityEngine.instance,
      builder: (context, _) {
        final engine = NexusMusicAccessibilityEngine.instance;
        final match = engine.activeBannerMatch;
        if (match == null || !engine.effectiveConfig.outputLocalBanner) {
          return const SizedBox.shrink();
        }
        return SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Material(
              color: Colors.transparent,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: NexusTheme.slate950,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: NexusTheme.neonCyan,
                    width: 1.4,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: NexusTheme.alpha(NexusTheme.neonCyan, 0.25),
                      blurRadius: 18,
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.graphic_eq_rounded,
                      color: NexusTheme.neonCyan,
                      size: 22,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'MÚSICA RECONHECIDA · ${match.source.label.toUpperCase()}',
                            style: const TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              color: NexusTheme.neonEmerald,
                            ),
                          ),
                          Text(
                            '${match.title} — ${match.artist}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w900,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: engine.dismissBanner,
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: NexusTheme.slate400,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Slot desacoplado de Libras (legenda + glosa + datilologia + indicador VLibras).
class NexusLibrasOverlaySlot extends StatelessWidget {
  const NexusLibrasOverlaySlot({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: NexusMusicAccessibilityEngine.instance,
      builder: (context, _) {
        final engine = NexusMusicAccessibilityEngine.instance;
        final payload = engine.activeLibrasPayload;
        if (payload == null || !engine.effectiveConfig.outputLibras) {
          return const SizedBox.shrink();
        }
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Material(
              color: Colors.transparent,
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: NexusTheme.bgCardElevated,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: NexusTheme.neonViolet,
                    width: 1.3,
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.sign_language_rounded,
                          size: 18,
                          color: NexusTheme.neonViolet,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'LIBRAS · ${payload.providerId.toUpperCase()}',
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w900,
                              color: NexusTheme.neonViolet,
                            ),
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: engine.dismissLibrasOverlay,
                          icon: const Icon(
                            Icons.close_rounded,
                            size: 16,
                            color: NexusTheme.slate400,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      payload.text,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'GLOSA: ${payload.glossText}',
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: NexusTheme.neonCyan,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: payload.dactilologyLetters
                          .map(
                            (ch) => Container(
                              width: 22,
                              height: 22,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: NexusTheme.slate950,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: NexusTheme.slate700),
                              ),
                              child: Text(
                                ch,
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w900,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          )
                          .toList(),
                    ),
                    if (payload.widgetHtmlSnippet.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      const Text(
                        'Snippet oficial VLibras preparado para WebView dedicada (vlibras.gov.br).',
                        style: TextStyle(
                          fontSize: 10,
                          color: NexusTheme.slate400,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
