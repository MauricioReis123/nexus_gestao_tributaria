import 'package:flutter/foundation.dart';

/// Nível comercial/configuração de cada provedor plugável.
enum ProviderTier {
  freeTier('free_tier', 'Gratuito / Cota Inicial'),
  paid('paid', 'Pago / Enterprise'),
  custom('custom', 'Customizado');

  final String code;
  final String label;
  const ProviderTier(this.code, this.label);

  static ProviderTier fromCode(String? raw) {
    final normalized = (raw ?? '').trim().toLowerCase();
    for (final value in ProviderTier.values) {
      if (value.code == normalized) return value;
    }
    return ProviderTier.custom;
  }
}

/// Origem da captura de áudio usada no reconhecimento musical.
enum AudioCaptureSource {
  micAmbient('mic_ambient', 'Microfone Ambiente'),
  internalAudio('internal_audio', 'Áudio Interno (PlaybackCapture)'),
  manualSample('manual_sample', 'Amostra Manual / Diagnóstico');

  final String code;
  final String label;
  const AudioCaptureSource(this.code, this.label);

  static AudioCaptureSource fromCode(String? raw) {
    final normalized = (raw ?? '').trim().toLowerCase();
    for (final value in AudioCaptureSource.values) {
      if (value.code == normalized) return value;
    }
    return AudioCaptureSource.micAmbient;
  }
}

/// Flags independentes de entrada/saída do motor plugável de reconhecimento musical
/// e acessibilidade (Libras + TTS + FCM + Banner).
///
/// Regra de precedência:
/// - `ownerConfig`: define disponibilidade global (o que o dono liberou).
/// - `userConfig`: define preferência ativa dentro do que foi liberado.
/// - `applyOwnerConstraints(ownerConfig)`: retorna o resultado efetivo (AND lógico).
@immutable
class AppOutputConfig {
  final bool enableMusicRecognition;
  final bool sourceMicAmbient;
  final bool sourceInternalAudio;
  final bool outputFcmPush;
  final bool outputLocalBanner;
  final bool outputTts;
  final bool outputLibras;
  final bool outputWebhookOrLog;

  const AppOutputConfig({
    this.enableMusicRecognition = false,
    this.sourceMicAmbient = false,
    this.sourceInternalAudio = false,
    this.outputFcmPush = false,
    this.outputLocalBanner = true,
    this.outputTts = false,
    this.outputLibras = false,
    this.outputWebhookOrLog = false,
  });

  /// Padrão seguro do dono ao instalar (tudo desabilitado até o dono liberar,
  /// preservando 100% da retrocompatibilidade do app existente).
  factory AppOutputConfig.safeDisabledDefault() => const AppOutputConfig(
        enableMusicRecognition: false,
        sourceMicAmbient: false,
        sourceInternalAudio: false,
        outputFcmPush: false,
        outputLocalBanner: false,
        outputTts: false,
        outputLibras: false,
        outputWebhookOrLog: false,
      );

  /// Preferência padrão do usuário (ativa quando o dono liberar o respectivo recurso).
  factory AppOutputConfig.defaultUserPreferences() => const AppOutputConfig(
        enableMusicRecognition: true,
        sourceMicAmbient: true,
        sourceInternalAudio: false,
        outputFcmPush: true,
        outputLocalBanner: true,
        outputTts: true,
        outputLibras: true,
        outputWebhookOrLog: false,
      );

  AppOutputConfig copyWith({
    bool? enableMusicRecognition,
    bool? sourceMicAmbient,
    bool? sourceInternalAudio,
    bool? outputFcmPush,
    bool? outputLocalBanner,
    bool? outputTts,
    bool? outputLibras,
    bool? outputWebhookOrLog,
  }) {
    return AppOutputConfig(
      enableMusicRecognition:
          enableMusicRecognition ?? this.enableMusicRecognition,
      sourceMicAmbient: sourceMicAmbient ?? this.sourceMicAmbient,
      sourceInternalAudio: sourceInternalAudio ?? this.sourceInternalAudio,
      outputFcmPush: outputFcmPush ?? this.outputFcmPush,
      outputLocalBanner: outputLocalBanner ?? this.outputLocalBanner,
      outputTts: outputTts ?? this.outputTts,
      outputLibras: outputLibras ?? this.outputLibras,
      outputWebhookOrLog: outputWebhookOrLog ?? this.outputWebhookOrLog,
    );
  }

  /// Aplica precedência estrita: o usuário só ativa o que o dono liberou.
  AppOutputConfig applyOwnerConstraints(AppOutputConfig ownerFlags) {
    final masterEnabled =
        ownerFlags.enableMusicRecognition && enableMusicRecognition;
    return AppOutputConfig(
      enableMusicRecognition: masterEnabled,
      sourceMicAmbient:
          masterEnabled && ownerFlags.sourceMicAmbient && sourceMicAmbient,
      sourceInternalAudio: masterEnabled &&
          ownerFlags.sourceInternalAudio &&
          sourceInternalAudio,
      outputFcmPush:
          masterEnabled && ownerFlags.outputFcmPush && outputFcmPush,
      outputLocalBanner:
          masterEnabled && ownerFlags.outputLocalBanner && outputLocalBanner,
      outputTts: masterEnabled && ownerFlags.outputTts && outputTts,
      outputLibras: masterEnabled && ownerFlags.outputLibras && outputLibras,
      outputWebhookOrLog: masterEnabled &&
          ownerFlags.outputWebhookOrLog &&
          outputWebhookOrLog,
    );
  }

  Map<String, dynamic> toJson() => {
        'enableMusicRecognition': enableMusicRecognition,
        'sourceMicAmbient': sourceMicAmbient,
        'sourceInternalAudio': sourceInternalAudio,
        'outputFcmPush': outputFcmPush,
        'outputLocalBanner': outputLocalBanner,
        'outputTts': outputTts,
        'outputLibras': outputLibras,
        'outputWebhookOrLog': outputWebhookOrLog,
      };

  static bool _parseBool(dynamic value, bool fallback) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) {
      final low = value.trim().toLowerCase();
      if (low == '1' || low == 'true' || low == 'yes' || low == 'on') {
        return true;
      }
      if (low == '0' || low == 'false' || low == 'no' || low == 'off') {
        return false;
      }
    }
    return fallback;
  }

  factory AppOutputConfig.fromJson(
    Map<String, dynamic>? json, {
    AppOutputConfig fallback = const AppOutputConfig(),
  }) {
    if (json == null) return fallback;
    return AppOutputConfig(
      enableMusicRecognition: _parseBool(
        json['enableMusicRecognition'],
        fallback.enableMusicRecognition,
      ),
      sourceMicAmbient: _parseBool(
        json['sourceMicAmbient'],
        fallback.sourceMicAmbient,
      ),
      sourceInternalAudio: _parseBool(
        json['sourceInternalAudio'],
        fallback.sourceInternalAudio,
      ),
      outputFcmPush: _parseBool(json['outputFcmPush'], fallback.outputFcmPush),
      outputLocalBanner: _parseBool(
        json['outputLocalBanner'],
        fallback.outputLocalBanner,
      ),
      outputTts: _parseBool(json['outputTts'], fallback.outputTts),
      outputLibras: _parseBool(json['outputLibras'], fallback.outputLibras),
      outputWebhookOrLog: _parseBool(
        json['outputWebhookOrLog'],
        fallback.outputWebhookOrLog,
      ),
    );
  }
}

/// Configuração gerenciável de um provedor plugável (Música, Libras ou TTS).
@immutable
class PluginProviderConfig {
  final String providerId;
  final String label;
  final ProviderTier tier;
  final String endpointUrl;
  final String authType;
  final Map<String, String> credentials;
  final int timeoutMs;
  final String voiceId;
  final String languageCode;
  final bool enabled;
  final bool endpointVerified;
  final String pendingNote;

  const PluginProviderConfig({
    required this.providerId,
    required this.label,
    required this.tier,
    required this.endpointUrl,
    this.authType = 'none',
    this.credentials = const {},
    this.timeoutMs = 12000,
    this.voiceId = '',
    this.languageCode = 'pt-BR',
    this.enabled = false,
    this.endpointVerified = true,
    this.pendingNote = '',
  });

  PluginProviderConfig copyWith({
    String? providerId,
    String? label,
    ProviderTier? tier,
    String? endpointUrl,
    String? authType,
    Map<String, String>? credentials,
    int? timeoutMs,
    String? voiceId,
    String? languageCode,
    bool? enabled,
    bool? endpointVerified,
    String? pendingNote,
  }) {
    return PluginProviderConfig(
      providerId: providerId ?? this.providerId,
      label: label ?? this.label,
      tier: tier ?? this.tier,
      endpointUrl: endpointUrl ?? this.endpointUrl,
      authType: authType ?? this.authType,
      credentials: credentials ?? this.credentials,
      timeoutMs: timeoutMs ?? this.timeoutMs,
      voiceId: voiceId ?? this.voiceId,
      languageCode: languageCode ?? this.languageCode,
      enabled: enabled ?? this.enabled,
      endpointVerified: endpointVerified ?? this.endpointVerified,
      pendingNote: pendingNote ?? this.pendingNote,
    );
  }

  Map<String, dynamic> toJson({bool includeCredentials = true}) => {
        'providerId': providerId,
        'label': label,
        'tier': tier.code,
        'endpointUrl': endpointUrl,
        'authType': authType,
        if (includeCredentials) 'credentials': credentials,
        'timeoutMs': timeoutMs,
        'voiceId': voiceId,
        'languageCode': languageCode,
        'enabled': enabled,
        'endpointVerified': endpointVerified,
        'pendingNote': pendingNote,
      };

  factory PluginProviderConfig.fromJson(Map<String, dynamic> json) {
    final rawCreds = json['credentials'];
    final creds = <String, String>{};
    if (rawCreds is Map) {
      rawCreds.forEach((key, value) {
        creds[key.toString()] = (value ?? '').toString();
      });
    }
    return PluginProviderConfig(
      providerId: (json['providerId'] ?? '').toString(),
      label: (json['label'] ?? json['providerId'] ?? '').toString(),
      tier: ProviderTier.fromCode(json['tier']?.toString()),
      endpointUrl: (json['endpointUrl'] ?? '').toString(),
      authType: (json['authType'] ?? 'none').toString(),
      credentials: creds,
      timeoutMs: int.tryParse((json['timeoutMs'] ?? 12000).toString()) ?? 12000,
      voiceId: (json['voiceId'] ?? '').toString(),
      languageCode: (json['languageCode'] ?? 'pt-BR').toString(),
      enabled: AppOutputConfig._parseBool(json['enabled'], false),
      endpointVerified:
          AppOutputConfig._parseBool(json['endpointVerified'], true),
      pendingNote: (json['pendingNote'] ?? '').toString(),
    );
  }
}

/// Configuração consolidada do registro de provedores e duty-cycle do motor.
@immutable
class ProviderRegistryConfig {
  final List<PluginProviderConfig> musicProviders;
  final List<PluginProviderConfig> librasProviders;
  final List<PluginProviderConfig> ttsProviders;
  final String activeMusicProviderId;
  final String activeLibrasProviderId;
  final String activeTtsProviderId;
  final AppOutputConfig ownerFlags;
  final int listenDurationSec;
  final int pauseDurationSec;
  final int dedupWindowSec;
  final String webhookUrl;
  final String updatedAtIso;

  const ProviderRegistryConfig({
    required this.musicProviders,
    required this.librasProviders,
    required this.ttsProviders,
    required this.activeMusicProviderId,
    required this.activeLibrasProviderId,
    required this.activeTtsProviderId,
    required this.ownerFlags,
    this.listenDurationSec = 8,
    this.pauseDurationSec = 22,
    this.dedupWindowSec = 90,
    this.webhookUrl = '',
    this.updatedAtIso = '',
  });

  /// Catálogo padrão usando somente endpoints oficiais documentados.
  /// Itens que exigem host/região ou recurso adicional ficam marcados com
  /// `endpointVerified: false` e `pendingNote` explícita.
  factory ProviderRegistryConfig.defaults() {
    return ProviderRegistryConfig(
      ownerFlags: AppOutputConfig.safeDisabledDefault(),
      activeMusicProviderId: 'audd',
      activeLibrasProviderId: 'libras_fallback_caption',
      activeTtsProviderId: 'tts_native_flutter',
      listenDurationSec: 8,
      pauseDurationSec: 22,
      dedupWindowSec: 90,
      musicProviders: const [
        PluginProviderConfig(
          providerId: 'audd',
          label: 'AudD Music Recognition API',
          tier: ProviderTier.freeTier,
          endpointUrl: 'https://api.audd.io/',
          authType: 'api_token_form',
          credentials: {'api_token': '', 'return': 'apple_music,spotify'},
          timeoutMs: 15000,
          enabled: true,
          endpointVerified: true,
          pendingNote:
              'Token "test" tem cota limitada diária; informe seu api_token de produção no painel do dono.',
        ),
        PluginProviderConfig(
          providerId: 'acrcloud',
          label: 'ACRCloud Identification API v1',
          tier: ProviderTier.paid,
          endpointUrl: 'https://<seu-host-acrcloud>/v1/identify',
          authType: 'hmac_sha1',
          credentials: {'host': '', 'access_key': '', 'access_secret': ''},
          timeoutMs: 15000,
          enabled: false,
          endpointVerified: false,
          pendingNote:
              'Pendente: substitua <seu-host-acrcloud> pelo endpoint regional exibido no console ACRCloud (ex.: identify-us-west-2.acrcloud.com).',
        ),
        PluginProviderConfig(
          providerId: 'acoustid',
          label: 'AcoustID / Chromaprint API v2',
          tier: ProviderTier.freeTier,
          endpointUrl: 'https://api.acoustid.org/v2/lookup',
          authType: 'api_key_query',
          credentials: {'client': '', 'user': ''},
          timeoutMs: 12000,
          enabled: false,
          endpointVerified: true,
          pendingNote:
              'Requer geração prévia de fingerprint Chromaprint (fpcalc/libchromaprint) antes do envio; áudio PCM cru não é aceito diretamente.',
        ),
        PluginProviderConfig(
          providerId: 'music_custom',
          label: 'Provedor Musical Customizado (REST)',
          tier: ProviderTier.custom,
          endpointUrl: '',
          authType: 'bearer_or_apikey',
          credentials: {'api_key': '', 'header_name': 'Authorization'},
          timeoutMs: 15000,
          enabled: false,
          endpointVerified: false,
          pendingNote:
              'Pendente: informe a URL HTTPS confirmada do seu provedor customizado.',
        ),
      ],
      librasProviders: const [
        PluginProviderConfig(
          providerId: 'vlibras_widget',
          label: 'VLibras Oficial (Widget / WebView gov.br)',
          tier: ProviderTier.freeTier,
          endpointUrl: 'https://vlibras.gov.br/app/vlibras-plugin.js',
          authType: 'none',
          credentials: {
            'root_path': 'https://vlibras.gov.br/app',
            'avatar': 'random',
            'position': 'R',
          },
          timeoutMs: 15000,
          languageCode: 'pt-BR',
          enabled: false,
          endpointVerified: true,
          pendingNote:
              'Widget oficial web; no app Flutter nativo exige WebView dedicada ou página hospedada com WebGL habilitado.',
        ),
        PluginProviderConfig(
          providerId: 'libras_local_avatar',
          label: 'Avatar Local Libras (Slot Plugin)',
          tier: ProviderTier.custom,
          endpointUrl: '',
          authType: 'none',
          credentials: {'asset_bundle_path': ''},
          timeoutMs: 8000,
          languageCode: 'pt-BR',
          enabled: false,
          endpointVerified: false,
          pendingNote:
              'Pendente: forneça pacote de animações/glosa local compatível ou utilize o fallback de legenda + datilologia.',
        ),
        PluginProviderConfig(
          providerId: 'libras_fallback_caption',
          label: 'Legenda + Datilologia Local (Fallback Nativo)',
          tier: ProviderTier.freeTier,
          endpointUrl: '',
          authType: 'none',
          credentials: {},
          timeoutMs: 2000,
          languageCode: 'pt-BR',
          enabled: true,
          endpointVerified: true,
          pendingNote: 'Funciona 100% offline sem dependências externas.',
        ),
      ],
      ttsProviders: const [
        PluginProviderConfig(
          providerId: 'tts_native_flutter',
          label: 'TTS Nativo do Aparelho (flutter_tts)',
          tier: ProviderTier.freeTier,
          endpointUrl: '',
          authType: 'none',
          credentials: {},
          timeoutMs: 6000,
          voiceId: 'local_pt_br',
          languageCode: 'pt-BR',
          enabled: true,
          endpointVerified: true,
          pendingNote: 'Usa vozes instaladas no sistema Android/iOS (gratuito).',
        ),
        PluginProviderConfig(
          providerId: 'google_cloud_tts',
          label: 'Google Cloud Text-to-Speech v1',
          tier: ProviderTier.paid,
          endpointUrl: 'https://texttospeech.googleapis.com/v1/text:synthesize',
          authType: 'x_goog_api_key',
          credentials: {'api_key': '', 'voice_name': 'pt-BR-Neural2-A'},
          timeoutMs: 12000,
          voiceId: 'pt-BR-Neural2-A',
          languageCode: 'pt-BR',
          enabled: false,
          endpointVerified: true,
          pendingNote: 'Informe a API Key Google Cloud com TTS habilitado.',
        ),
        PluginProviderConfig(
          providerId: 'elevenlabs_tts',
          label: 'ElevenLabs Text-to-Speech v1',
          tier: ProviderTier.paid,
          endpointUrl: 'https://api.elevenlabs.io/v1/text-to-speech/{voice_id}',
          authType: 'xi_api_key',
          credentials: {
            'api_key': '',
            'model_id': 'eleven_multilingual_v2',
          },
          timeoutMs: 15000,
          voiceId: 'EXAVITQu4vr4xnSDxMaL',
          languageCode: 'pt-BR',
          enabled: false,
          endpointVerified: true,
          pendingNote: 'Informe xi-api-key e voice_id válido da sua conta.',
        ),
        PluginProviderConfig(
          providerId: 'azure_ai_speech',
          label: 'Azure AI Speech TTS (REST v1)',
          tier: ProviderTier.paid,
          endpointUrl:
              'https://<region>.tts.speech.microsoft.com/cognitiveservices/v1',
          authType: 'ocp_apim_subscription_key',
          credentials: {'subscription_key': '', 'region': 'brazilsouth'},
          timeoutMs: 12000,
          voiceId: 'pt-BR-FranciscaNeural',
          languageCode: 'pt-BR',
          enabled: false,
          endpointVerified: false,
          pendingNote:
              'Pendente: confirme a região Azure (ex.: brazilsouth) no endpoint e a Subscription Key.',
        ),
        PluginProviderConfig(
          providerId: 'tts_custom',
          label: 'Provedor TTS Customizado (REST)',
          tier: ProviderTier.custom,
          endpointUrl: '',
          authType: 'bearer_or_apikey',
          credentials: {'api_key': '', 'header_name': 'Authorization'},
          timeoutMs: 12000,
          voiceId: '',
          languageCode: 'pt-BR',
          enabled: false,
          endpointVerified: false,
          pendingNote:
              'Pendente: configure a URL HTTPS do seu servidor de síntese de voz.',
        ),
      ],
    );
  }

  PluginProviderConfig? findMusicProvider(String id) =>
      _findById(musicProviders, id);
  PluginProviderConfig? findLibrasProvider(String id) =>
      _findById(librasProviders, id);
  PluginProviderConfig? findTtsProvider(String id) =>
      _findById(ttsProviders, id);

  static PluginProviderConfig? _findById(
    List<PluginProviderConfig> list,
    String id,
  ) {
    for (final item in list) {
      if (item.providerId == id) return item;
    }
    return list.isNotEmpty ? list.first : null;
  }

  ProviderRegistryConfig copyWith({
    List<PluginProviderConfig>? musicProviders,
    List<PluginProviderConfig>? librasProviders,
    List<PluginProviderConfig>? ttsProviders,
    String? activeMusicProviderId,
    String? activeLibrasProviderId,
    String? activeTtsProviderId,
    AppOutputConfig? ownerFlags,
    int? listenDurationSec,
    int? pauseDurationSec,
    int? dedupWindowSec,
    String? webhookUrl,
    String? updatedAtIso,
  }) {
    return ProviderRegistryConfig(
      musicProviders: musicProviders ?? this.musicProviders,
      librasProviders: librasProviders ?? this.librasProviders,
      ttsProviders: ttsProviders ?? this.ttsProviders,
      activeMusicProviderId:
          activeMusicProviderId ?? this.activeMusicProviderId,
      activeLibrasProviderId:
          activeLibrasProviderId ?? this.activeLibrasProviderId,
      activeTtsProviderId: activeTtsProviderId ?? this.activeTtsProviderId,
      ownerFlags: ownerFlags ?? this.ownerFlags,
      listenDurationSec: listenDurationSec ?? this.listenDurationSec,
      pauseDurationSec: pauseDurationSec ?? this.pauseDurationSec,
      dedupWindowSec: dedupWindowSec ?? this.dedupWindowSec,
      webhookUrl: webhookUrl ?? this.webhookUrl,
      updatedAtIso: updatedAtIso ?? this.updatedAtIso,
    );
  }

  Map<String, dynamic> toJson({bool includeCredentials = true}) => {
        'musicProviders': musicProviders
            .map((e) => e.toJson(includeCredentials: includeCredentials))
            .toList(),
        'librasProviders': librasProviders
            .map((e) => e.toJson(includeCredentials: includeCredentials))
            .toList(),
        'ttsProviders': ttsProviders
            .map((e) => e.toJson(includeCredentials: includeCredentials))
            .toList(),
        'activeMusicProviderId': activeMusicProviderId,
        'activeLibrasProviderId': activeLibrasProviderId,
        'activeTtsProviderId': activeTtsProviderId,
        'ownerFlags': ownerFlags.toJson(),
        'listenDurationSec': listenDurationSec,
        'pauseDurationSec': pauseDurationSec,
        'dedupWindowSec': dedupWindowSec,
        'webhookUrl': webhookUrl,
        'updatedAtIso': updatedAtIso,
      };

  static List<PluginProviderConfig> _parseList(
    dynamic raw,
    List<PluginProviderConfig> fallback,
  ) {
    if (raw is! List || raw.isEmpty) return fallback;
    return raw
        .whereType<Map>()
        .map((e) => PluginProviderConfig.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  factory ProviderRegistryConfig.fromJson(
    Map<String, dynamic>? json, {
    ProviderRegistryConfig? fallback,
  }) {
    final base = fallback ?? ProviderRegistryConfig.defaults();
    if (json == null) return base;
    return ProviderRegistryConfig(
      musicProviders: _parseList(json['musicProviders'], base.musicProviders),
      librasProviders: _parseList(json['librasProviders'], base.librasProviders),
      ttsProviders: _parseList(json['ttsProviders'], base.ttsProviders),
      activeMusicProviderId:
          (json['activeMusicProviderId'] ?? base.activeMusicProviderId)
              .toString(),
      activeLibrasProviderId:
          (json['activeLibrasProviderId'] ?? base.activeLibrasProviderId)
              .toString(),
      activeTtsProviderId:
          (json['activeTtsProviderId'] ?? base.activeTtsProviderId).toString(),
      ownerFlags: AppOutputConfig.fromJson(
        json['ownerFlags'] is Map
            ? Map<String, dynamic>.from(json['ownerFlags'] as Map)
            : null,
        fallback: base.ownerFlags,
      ),
      listenDurationSec:
          (int.tryParse((json['listenDurationSec'] ?? base.listenDurationSec)
                      .toString()) ??
                  base.listenDurationSec)
              .clamp(3, 30),
      pauseDurationSec:
          (int.tryParse((json['pauseDurationSec'] ?? base.pauseDurationSec)
                      .toString()) ??
                  base.pauseDurationSec)
              .clamp(5, 600),
      dedupWindowSec:
          (int.tryParse(
                      (json['dedupWindowSec'] ?? base.dedupWindowSec).toString()) ??
                  base.dedupWindowSec)
              .clamp(10, 900),
      webhookUrl: (json['webhookUrl'] ?? base.webhookUrl).toString(),
      updatedAtIso: (json['updatedAtIso'] ?? base.updatedAtIso).toString(),
    );
  }
}

/// Resultado normalizado do reconhecimento musical.
@immutable
class MusicMatchResult {
  final String matchId;
  final String title;
  final String artist;
  final double confidence;
  final AudioCaptureSource source;
  final DateTime detectedAt;
  final String album;
  final String songLink;
  final String providerId;

  const MusicMatchResult({
    required this.matchId,
    required this.title,
    required this.artist,
    required this.confidence,
    required this.source,
    required this.detectedAt,
    this.album = '',
    this.songLink = '',
    this.providerId = '',
  });

  /// Mensagem padrão para TTS e acessibilidade.
  String get spokenAnnouncement =>
      'Foi reconhecida a música $title do artista $artist';

  /// Chave canônica para deduplicação em janela de tempo.
  String get dedupKey {
    final cleanId = matchId.trim().toLowerCase();
    if (cleanId.isNotEmpty) return cleanId;
    return '${title.trim().toLowerCase()}|${artist.trim().toLowerCase()}';
  }

  Map<String, dynamic> toJson() => {
        'matchId': matchId,
        'title': title,
        'artist': artist,
        'confidence': confidence,
        'source': source.code,
        'detectedAt': detectedAt.toIso8601String(),
        'album': album,
        'songLink': songLink,
        'providerId': providerId,
      };

  factory MusicMatchResult.fromJson(Map<String, dynamic> json) {
    return MusicMatchResult(
      matchId: (json['matchId'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      artist: (json['artist'] ?? '').toString(),
      confidence:
          double.tryParse((json['confidence'] ?? 0).toString()) ?? 0.0,
      source: AudioCaptureSource.fromCode(json['source']?.toString()),
      detectedAt:
          DateTime.tryParse((json['detectedAt'] ?? '').toString()) ??
              DateTime.now(),
      album: (json['album'] ?? '').toString(),
      songLink: (json['songLink'] ?? '').toString(),
      providerId: (json['providerId'] ?? '').toString(),
    );
  }
}

/// Payload desacoplado exibido pelo adaptador de Libras (legenda + datilologia + slot avatar/WebView).
@immutable
class LibrasDisplayPayload {
  final String text;
  final String glossText;
  final List<String> dactilologyLetters;
  final String providerId;
  final String widgetHtmlSnippet;
  final DateTime timestamp;

  const LibrasDisplayPayload({
    required this.text,
    required this.glossText,
    required this.dactilologyLetters,
    required this.providerId,
    this.widgetHtmlSnippet = '',
    required this.timestamp,
  });
}

/// Status operacional devolvido pela ponte nativa Android (ForegroundService + Captura).
@immutable
class NativeCaptureEvent {
  final String eventType;
  final AudioCaptureSource source;
  final Uint8List? wavBytes;
  final int durationMs;
  final String errorCode;
  final String message;

  const NativeCaptureEvent({
    required this.eventType,
    this.source = AudioCaptureSource.micAmbient,
    this.wavBytes,
    this.durationMs = 0,
    this.errorCode = '',
    this.message = '',
  });
}
