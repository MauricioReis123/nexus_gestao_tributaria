import 'dart:async';
import 'dart:convert';
import 'package:audioplayers/audioplayers.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import '../models/music_accessibility_models.dart';

/// Contrato limpo de provedor plugável de reconhecimento musical.
/// Não contém código fictício nem SDK inventado.
abstract class MusicRecognitionProvider {
  String get providerId;
  String get label;

  /// Reconhece uma amostra de áudio (WAV/MP3/AAC) ou `chromaprintFingerprint`
  /// quando o provedor exigir impressão digital acústica pré-calculada.
  /// Retorna `null` se não houver correspondência ou se não houver suporte.
  Future<MusicMatchResult?> recognizeSample({
    required Uint8List audioBytes,
    required AudioCaptureSource source,
    int durationSec = 8,
    String? chromaprintFingerprint,
    String? proxyUrl,
    String? proxyAuthToken,
  });
}

/// Contrato limpo de provedor plugável de Libras (legenda, datilologia e avatar/WebView).
abstract class LibrasProvider {
  String get providerId;
  String get label;

  Future<LibrasDisplayPayload> translateAndDisplay(String text);
  Future<void> clear();
}

/// Contrato limpo de provedor plugável de síntese de voz (TTS).
abstract class TtsProvider {
  String get providerId;
  String get label;

  Future<bool> speak(
    String text, {
    String? voiceId,
    String? languageCode,
    double rate = 0.50,
    double pitch = 1.0,
  });

  Future<void> stop();
}

/// Exceção explícita para erros/configurações pendentes de provedores reais.
class ProviderNotConfiguredException implements Exception {
  final String providerId;
  final String message;

  const ProviderNotConfiguredException(this.providerId, this.message);

  @override
  String toString() => '[$providerId] $message';
}

// ============================================================================
// PROVEDORES DE RECONHECIMENTO MUSICAL (APIS OFICIAIS DOCUMENTADAS)
// ============================================================================

/// AudD Music Recognition API — `POST https://api.audd.io/` (`multipart/form-data`)
/// Quando `proxyUrl` está configurado (painel PHP isolado), envia através do proxy
/// server-side para manter `api_token` protegido no servidor.
class AuddMusicProvider implements MusicRecognitionProvider {
  final PluginProviderConfig config;
  const AuddMusicProvider(this.config);

  @override
  String get providerId => config.providerId;

  @override
  String get label => config.label;

  @override
  Future<MusicMatchResult?> recognizeSample({
    required Uint8List audioBytes,
    required AudioCaptureSource source,
    int durationSec = 8,
    String? chromaprintFingerprint,
    String? proxyUrl,
    String? proxyAuthToken,
  }) async {
    if (audioBytes.isEmpty) return null;

    if (proxyUrl != null && proxyUrl.trim().isNotEmpty) {
      return _recognizeViaPhpProxy(
        proxyUrl: proxyUrl.trim(),
        proxyAuthToken: proxyAuthToken,
        providerId: providerId,
        audioBytes: audioBytes,
        source: source,
        durationSec: durationSec,
        timeoutMs: config.timeoutMs,
      );
    }

    final token = (config.credentials['api_token'] ?? '').trim();
    if (token.isEmpty) {
      throw const ProviderNotConfiguredException(
        'audd',
        'Informe api_token do AudD no painel do dono ou configure o proxy PHP.',
      );
    }

    final endpoint = config.endpointUrl.trim().isNotEmpty
        ? config.endpointUrl.trim()
        : 'https://api.audd.io/';
    final uri = Uri.parse(endpoint);
    final req = http.MultipartRequest('POST', uri)
      ..fields['api_token'] = token
      ..fields['return'] =
          (config.credentials['return'] ?? 'apple_music,spotify').trim()
      ..files.add(
        http.MultipartFile.fromBytes(
          'file',
          audioBytes,
          filename: 'sample.wav',
        ),
      );

    final streamed =
        await req.send().timeout(Duration(milliseconds: config.timeoutMs));
    final body = await streamed.stream.bytesToString();
    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      throw Exception('AudD HTTP ${streamed.statusCode}');
    }
    final decoded = jsonDecode(body);
    if (decoded is! Map || decoded['status'] != 'success') return null;
    final result = decoded['result'];
    if (result is! Map) return null;

    final title = (result['title'] ?? '').toString().trim();
    final artist = (result['artist'] ?? '').toString().trim();
    if (title.isEmpty && artist.isEmpty) return null;

    final songLink = (result['song_link'] ?? '').toString();
    final matchId = songLink.isNotEmpty
        ? 'audd_${songLink.hashCode}'
        : 'audd_${title.toLowerCase()}_${artist.toLowerCase()}';

    return MusicMatchResult(
      matchId: matchId,
      title: title,
      artist: artist.isNotEmpty ? artist : 'Artista desconhecido',
      confidence: 0.90,
      source: source,
      detectedAt: DateTime.now(),
      album: (result['album'] ?? '').toString(),
      songLink: songLink,
      providerId: providerId,
    );
  }
}

/// ACRCloud Identification REST API v1 — `POST https://<host>/v1/identify`
/// Assinatura HMAC-SHA1 Base64 oficial sobre:
/// `POST\n/v1/identify\n{access_key}\n{data_type}\n1\n{timestamp}`
class AcrCloudMusicProvider implements MusicRecognitionProvider {
  final PluginProviderConfig config;
  const AcrCloudMusicProvider(this.config);

  @override
  String get providerId => config.providerId;

  @override
  String get label => config.label;

  @override
  Future<MusicMatchResult?> recognizeSample({
    required Uint8List audioBytes,
    required AudioCaptureSource source,
    int durationSec = 8,
    String? chromaprintFingerprint,
    String? proxyUrl,
    String? proxyAuthToken,
  }) async {
    if (audioBytes.isEmpty) return null;

    if (proxyUrl != null && proxyUrl.trim().isNotEmpty) {
      return _recognizeViaPhpProxy(
        proxyUrl: proxyUrl.trim(),
        proxyAuthToken: proxyAuthToken,
        providerId: providerId,
        audioBytes: audioBytes,
        source: source,
        durationSec: durationSec,
        timeoutMs: config.timeoutMs,
      );
    }

    final accessKey = (config.credentials['access_key'] ?? '').trim();
    final accessSecret = (config.credentials['access_secret'] ?? '').trim();
    final rawHost = (config.credentials['host'] ?? '').trim();
    var endpoint = config.endpointUrl.trim();
    if (endpoint.contains('<seu-host-acrcloud>') && rawHost.isNotEmpty) {
      endpoint = 'https://$rawHost/v1/identify';
    }
    if (accessKey.isEmpty ||
        accessSecret.isEmpty ||
        endpoint.isEmpty ||
        endpoint.contains('<seu-host-acrcloud>')) {
      throw const ProviderNotConfiguredException(
        'acrcloud',
        'Configure host, access_key e access_secret ACRCloud (ou proxy PHP).',
      );
    }

    const httpMethod = 'POST';
    const httpUri = '/v1/identify';
    const dataType = 'audio';
    const signatureVersion = '1';
    final timestamp =
        (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString();
    final stringToSign =
        '$httpMethod\n$httpUri\n$accessKey\n$dataType\n$signatureVersion\n$timestamp';
    final hmac = Hmac(sha1, utf8.encode(accessSecret));
    final signature = base64Encode(hmac.convert(utf8.encode(stringToSign)).bytes);

    final req = http.MultipartRequest('POST', Uri.parse(endpoint))
      ..fields['access_key'] = accessKey
      ..fields['data_type'] = dataType
      ..fields['signature_version'] = signatureVersion
      ..fields['timestamp'] = timestamp
      ..fields['signature'] = signature
      ..fields['sample_bytes'] = audioBytes.length.toString()
      ..files.add(
        http.MultipartFile.fromBytes(
          'sample',
          audioBytes,
          filename: 'sample.wav',
        ),
      );

    final streamed =
        await req.send().timeout(Duration(milliseconds: config.timeoutMs));
    final body = await streamed.stream.bytesToString();
    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      throw Exception('ACRCloud HTTP ${streamed.statusCode}');
    }
    final decoded = jsonDecode(body);
    if (decoded is! Map) return null;
    final status = decoded['status'];
    if (status is! Map || status['code'] != 0) return null;
    final musicList = decoded['metadata'] is Map
        ? (decoded['metadata'] as Map)['music']
        : null;
    if (musicList is! List || musicList.isEmpty || musicList.first is! Map) {
      return null;
    }

    final track = Map<String, dynamic>.from(musicList.first as Map);
    final title = (track['title'] ?? '').toString().trim();
    final artists = track['artists'] is List
        ? (track['artists'] as List)
            .whereType<Map>()
            .map((a) => (a['name'] ?? '').toString().trim())
            .where((s) => s.isNotEmpty)
            .join(', ')
        : '';
    final score = (double.tryParse((track['score'] ?? 0).toString()) ?? 0.0) /
        100.0;
    final acrid = (track['acrid'] ?? '').toString();

    if (title.isEmpty) return null;
    return MusicMatchResult(
      matchId: acrid.isNotEmpty
          ? 'acr_$acrid'
          : 'acr_${title.toLowerCase()}_${artists.toLowerCase()}',
      title: title,
      artist: artists.isNotEmpty ? artists : 'Artista desconhecido',
      confidence: score.clamp(0.0, 1.0),
      source: source,
      detectedAt: DateTime.now(),
      album: track['album'] is Map
          ? ((track['album'] as Map)['name'] ?? '').toString()
          : '',
      providerId: providerId,
    );
  }
}

/// AcoustID Web Service API v2 — `https://api.acoustid.org/v2/lookup`
/// Exige fingerprint Chromaprint já gerado (não inventa nem envia PCM cru).
class AcoustIdMusicProvider implements MusicRecognitionProvider {
  final PluginProviderConfig config;
  const AcoustIdMusicProvider(this.config);

  @override
  String get providerId => config.providerId;

  @override
  String get label => config.label;

  @override
  Future<MusicMatchResult?> recognizeSample({
    required Uint8List audioBytes,
    required AudioCaptureSource source,
    int durationSec = 8,
    String? chromaprintFingerprint,
    String? proxyUrl,
    String? proxyAuthToken,
  }) async {
    final fp = (chromaprintFingerprint ?? '').trim();
    if (fp.isEmpty) {
      throw const ProviderNotConfiguredException(
        'acoustid',
        'AcoustID requer fingerprint Chromaprint pré-gerado (fpcalc/libchromaprint).',
      );
    }

    final clientKey = (config.credentials['client'] ?? '').trim();
    if (clientKey.isEmpty) {
      throw const ProviderNotConfiguredException(
        'acoustid',
        'Informe a chave client do AcoustID no painel do dono.',
      );
    }

    final endpoint = config.endpointUrl.trim().isNotEmpty
        ? config.endpointUrl.trim()
        : 'https://api.acoustid.org/v2/lookup';
    final body = <String, String>{
      'client': clientKey,
      'format': 'json',
      'duration': durationSec.clamp(1, 36000).toString(),
      'fingerprint': fp,
      'meta': 'recordings releases',
    };
    final userKey = (config.credentials['user'] ?? '').trim();
    if (userKey.isNotEmpty) body['user'] = userKey;

    final resp = await http
        .post(Uri.parse(endpoint), body: body)
        .timeout(Duration(milliseconds: config.timeoutMs));
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('AcoustID HTTP ${resp.statusCode}');
    }
    final decoded = jsonDecode(resp.body);
    if (decoded is! Map || decoded['status'] != 'ok') return null;
    final results = decoded['results'];
    if (results is! List || results.isEmpty || results.first is! Map) {
      return null;
    }
    final first = Map<String, dynamic>.from(results.first as Map);
    final score = double.tryParse((first['score'] ?? 0).toString()) ?? 0.0;
    final recordings = first['recordings'];
    if (recordings is! List || recordings.isEmpty || recordings.first is! Map) {
      return null;
    }
    final rec = Map<String, dynamic>.from(recordings.first as Map);
    final title = (rec['title'] ?? '').toString().trim();
    final artists = rec['artists'] is List
        ? (rec['artists'] as List)
            .whereType<Map>()
            .map((a) => (a['name'] ?? '').toString().trim())
            .where((s) => s.isNotEmpty)
            .join(', ')
        : '';
    if (title.isEmpty) return null;

    return MusicMatchResult(
      matchId: 'acoustid_${first['id'] ?? rec['id'] ?? title}',
      title: title,
      artist: artists.isNotEmpty ? artists : 'Artista desconhecido',
      confidence: score.clamp(0.0, 1.0),
      source: source,
      detectedAt: DateTime.now(),
      providerId: providerId,
    );
  }
}

/// Provedor musical customizado configurado pelo dono via URL REST real.
class CustomHttpMusicProvider implements MusicRecognitionProvider {
  final PluginProviderConfig config;
  const CustomHttpMusicProvider(this.config);

  @override
  String get providerId => config.providerId;

  @override
  String get label => config.label;

  @override
  Future<MusicMatchResult?> recognizeSample({
    required Uint8List audioBytes,
    required AudioCaptureSource source,
    int durationSec = 8,
    String? chromaprintFingerprint,
    String? proxyUrl,
    String? proxyAuthToken,
  }) async {
    final endpoint = config.endpointUrl.trim();
    if (endpoint.isEmpty) {
      throw const ProviderNotConfiguredException(
        'music_custom',
        'Endpoint HTTPS do provedor customizado não configurado pelo dono.',
      );
    }

    final headerName =
        (config.credentials['header_name'] ?? 'Authorization').trim();
    final apiKey = (config.credentials['api_key'] ?? '').trim();
    final headers = <String, String>{'Content-Type': 'application/json'};
    if (apiKey.isNotEmpty) {
      headers[headerName.isEmpty ? 'Authorization' : headerName] =
          headerName.toLowerCase() == 'authorization' &&
                  !apiKey.toLowerCase().startsWith('bearer ')
              ? 'Bearer $apiKey'
              : apiKey;
    }

    final resp = await http
        .post(
          Uri.parse(endpoint),
          headers: headers,
          body: jsonEncode({
            'audio_base64': base64Encode(audioBytes),
            'source': source.code,
            'duration_sec': durationSec,
            if (chromaprintFingerprint != null)
              'chromaprint_fingerprint': chromaprintFingerprint,
          }),
        )
        .timeout(Duration(milliseconds: config.timeoutMs));

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('CustomMusic HTTP ${resp.statusCode}');
    }
    final decoded = jsonDecode(resp.body);
    if (decoded is! Map) return null;
    final title = (decoded['title'] ?? '').toString().trim();
    final artist = (decoded['artist'] ?? '').toString().trim();
    if (title.isEmpty) return null;
    return MusicMatchResult(
      matchId: (decoded['matchId'] ?? 'custom_${title}_$artist').toString(),
      title: title,
      artist: artist.isNotEmpty ? artist : 'Artista desconhecido',
      confidence:
          double.tryParse((decoded['confidence'] ?? 0.85).toString()) ?? 0.85,
      source: source,
      detectedAt: DateTime.now(),
      providerId: providerId,
    );
  }
}

Future<MusicMatchResult?> _recognizeViaPhpProxy({
  required String proxyUrl,
  required String? proxyAuthToken,
  required String providerId,
  required Uint8List audioBytes,
  required AudioCaptureSource source,
  required int durationSec,
  required int timeoutMs,
}) async {
  final sep = proxyUrl.contains('?') ? '&' : '?';
  final uri = Uri.parse('$proxyUrl${sep}api=proxy_recognize');
  final headers = <String, String>{'Content-Type': 'application/json'};
  if (proxyAuthToken != null && proxyAuthToken.isNotEmpty) {
    headers['Authorization'] = 'Bearer $proxyAuthToken';
  }
  final resp = await http
      .post(
        uri,
        headers: headers,
        body: jsonEncode({
          'providerId': providerId,
          'audio_base64': base64Encode(audioBytes),
          'source': source.code,
          'duration_sec': durationSec,
        }),
      )
      .timeout(Duration(milliseconds: timeoutMs));
  if (resp.statusCode < 200 || resp.statusCode >= 300) return null;
  final decoded = jsonDecode(resp.body);
  if (decoded is Map && decoded['match'] is Map) {
    return MusicMatchResult.fromJson(
      Map<String, dynamic>.from(decoded['match'] as Map),
    );
  }
  return null;
}

// ============================================================================
// PROVEDORES DE LIBRAS (WIDGET OFICIAL VLIBRAS + FALLBACK LEGENDA/DATILOLOGIA)
// ============================================================================

/// Helper real de datilologia / glosa básica em Dart puro para acessibilidade imediata.
List<String> _buildDactilology(String input) {
  final cleaned = input
      .toUpperCase()
      .replaceAll(RegExp(r'[^A-Z0-9ÁÀÂÃÉÈÊÍÌÓÒÔÕÚÙÇ\s]'), '')
      .trim();
  return cleaned
      .split('')
      .where((ch) => ch.trim().isNotEmpty)
      .take(36)
      .toList();
}

String _buildGlossPreview(String text) {
  return text
      .toUpperCase()
      .replaceAll(RegExp(r'\b(A|O|AS|OS|UM|UMA|DE|DO|DA|DOS|DAS|E)\b'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// Fallback sempre disponível: legenda imediata + glosa simplificada + datilologia.
class CaptionDactilologyLibrasProvider implements LibrasProvider {
  final PluginProviderConfig config;
  const CaptionDactilologyLibrasProvider(this.config);

  @override
  String get providerId => config.providerId;

  @override
  String get label => config.label;

  @override
  Future<LibrasDisplayPayload> translateAndDisplay(String text) async {
    return LibrasDisplayPayload(
      text: text,
      glossText: _buildGlossPreview(text),
      dactilologyLetters: _buildDactilology(text),
      providerId: providerId,
      timestamp: DateTime.now(),
    );
  }

  @override
  Future<void> clear() async {}
}

/// Adaptador oficial VLibras (`https://vlibras.gov.br/app/vlibras-plugin.js`).
/// Prepara o snippet HTML oficial pronto para WebView dedicada e mantém
/// legenda + datilologia como fallback imediato em telas nativas Flutter.
class VLibrasWidgetProvider implements LibrasProvider {
  final PluginProviderConfig config;
  const VLibrasWidgetProvider(this.config);

  @override
  String get providerId => config.providerId;

  @override
  String get label => config.label;

  @override
  Future<LibrasDisplayPayload> translateAndDisplay(String text) async {
    final scriptUrl = config.endpointUrl.trim().isNotEmpty
        ? config.endpointUrl.trim()
        : 'https://vlibras.gov.br/app/vlibras-plugin.js';
    final rootPath = (config.credentials['root_path'] ??
            'https://vlibras.gov.br/app')
        .trim();
    final avatar = (config.credentials['avatar'] ?? 'random').trim();
    final position = (config.credentials['position'] ?? 'R').trim();
    final escapedText = const HtmlEscape().convert(text);

    final snippet = '''
<!DOCTYPE html>
<html lang="pt-BR">
<head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"></head>
<body style="margin:0;background:#080A0F;color:#fff;font-family:sans-serif;padding:12px;">
  <p style="font-size:15px;">$escapedText</p>
  <div vw class="enabled">
    <div vw-access-button class="active"></div>
    <div vw-plugin-wrapper><div class="vw-plugin-top-wrapper"></div></div>
  </div>
  <script src="$scriptUrl"></script>
  <script>
    new window.VLibras.Widget({
      rootPath: '$rootPath',
      avatar: '$avatar',
      position: '$position'
    });
  </script>
</body>
</html>
''';

    return LibrasDisplayPayload(
      text: text,
      glossText: _buildGlossPreview(text),
      dactilologyLetters: _buildDactilology(text),
      providerId: providerId,
      widgetHtmlSnippet: snippet,
      timestamp: DateTime.now(),
    );
  }

  @override
  Future<void> clear() async {}
}

// ============================================================================
// PROVEDORES TTS (NATIVO FLUTTER_TTS + GOOGLE CLOUD + ELEVENLABS + AZURE + CUSTOM)
// ============================================================================

/// TTS nativo do aparelho usando `flutter_tts` já instalado no projeto.
class NativeFlutterTtsProvider implements TtsProvider {
  final FlutterTts _tts = FlutterTts();
  final String _id;
  final String _label;

  NativeFlutterTtsProvider({
    String providerId = 'tts_native_flutter',
    String label = 'TTS Nativo do Aparelho (flutter_tts)',
  })  : _id = providerId,
        _label = label;

  @override
  String get providerId => _id;

  @override
  String get label => _label;

  @override
  Future<bool> speak(
    String text, {
    String? voiceId,
    String? languageCode,
    double rate = 0.50,
    double pitch = 1.0,
  }) async {
    if (text.trim().isEmpty) return false;
    try {
      await _tts.setLanguage(
        (languageCode != null && languageCode.isNotEmpty)
            ? languageCode
            : 'pt-BR',
      );
      await _tts.setSpeechRate(rate.clamp(0.1, 1.0));
      await _tts.setPitch(pitch.clamp(0.5, 2.0));
      await _tts.setVolume(1.0);
      await _tts.speak(text);
      return true;
    } catch (e) {
      debugPrint('[NativeFlutterTtsProvider] erro: $e');
      return false;
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _tts.stop();
    } catch (_) {}
  }
}

/// Google Cloud Text-to-Speech v1 (`POST https://texttospeech.googleapis.com/v1/text:synthesize`)
class GoogleCloudTtsProvider implements TtsProvider {
  final PluginProviderConfig config;
  final AudioPlayer _player = AudioPlayer();

  GoogleCloudTtsProvider(this.config);

  @override
  String get providerId => config.providerId;

  @override
  String get label => config.label;

  @override
  Future<bool> speak(
    String text, {
    String? voiceId,
    String? languageCode,
    double rate = 1.0,
    double pitch = 0.0,
  }) async {
    final apiKey = (config.credentials['api_key'] ?? '').trim();
    if (apiKey.isEmpty) return false;
    final endpoint = config.endpointUrl.trim().isNotEmpty
        ? config.endpointUrl.trim()
        : 'https://texttospeech.googleapis.com/v1/text:synthesize';
    final lang = (languageCode ?? config.languageCode).trim().isNotEmpty
        ? (languageCode ?? config.languageCode).trim()
        : 'pt-BR';
    final voiceName =
        (voiceId ?? config.voiceId).trim().isNotEmpty
            ? (voiceId ?? config.voiceId).trim()
            : (config.credentials['voice_name'] ?? 'pt-BR-Neural2-A').trim();

    final resp = await http
        .post(
          Uri.parse(endpoint),
          headers: {
            'Content-Type': 'application/json; charset=utf-8',
            'X-Goog-Api-Key': apiKey,
          },
          body: jsonEncode({
            'input': {'text': text},
            'voice': {'languageCode': lang, 'name': voiceName},
            'audioConfig': {'audioEncoding': 'MP3'},
          }),
        )
        .timeout(Duration(milliseconds: config.timeoutMs));

    if (resp.statusCode < 200 || resp.statusCode >= 300) return false;
    final decoded = jsonDecode(resp.body);
    final b64 = decoded is Map ? (decoded['audioContent'] ?? '').toString() : '';
    if (b64.isEmpty) return false;
    await _player.stop();
    await _player.play(BytesSource(base64Decode(b64)), volume: 1.0);
    return true;
  }

  @override
  Future<void> stop() async {
    try {
      await _player.stop();
    } catch (_) {}
  }
}

/// ElevenLabs Text-to-Speech v1 (`POST https://api.elevenlabs.io/v1/text-to-speech/{voice_id}`)
class ElevenLabsTtsProvider implements TtsProvider {
  final PluginProviderConfig config;
  final AudioPlayer _player = AudioPlayer();

  ElevenLabsTtsProvider(this.config);

  @override
  String get providerId => config.providerId;

  @override
  String get label => config.label;

  @override
  Future<bool> speak(
    String text, {
    String? voiceId,
    String? languageCode,
    double rate = 0.50,
    double pitch = 1.0,
  }) async {
    final apiKey = (config.credentials['api_key'] ?? '').trim();
    final targetVoice = (voiceId ?? config.voiceId).trim();
    if (apiKey.isEmpty || targetVoice.isEmpty) return false;

    final rawEndpoint = config.endpointUrl.trim().isNotEmpty
        ? config.endpointUrl.trim()
        : 'https://api.elevenlabs.io/v1/text-to-speech/{voice_id}';
    final resolvedUrl = rawEndpoint.replaceAll('{voice_id}', targetVoice);
    final modelId =
        (config.credentials['model_id'] ?? 'eleven_multilingual_v2').trim();

    final resp = await http
        .post(
          Uri.parse(resolvedUrl),
          headers: {
            'Content-Type': 'application/json',
            'xi-api-key': apiKey,
          },
          body: jsonEncode({'text': text, 'model_id': modelId}),
        )
        .timeout(Duration(milliseconds: config.timeoutMs));

    if (resp.statusCode < 200 || resp.statusCode >= 300) return false;
    if (resp.bodyBytes.isEmpty) return false;
    await _player.stop();
    await _player.play(BytesSource(resp.bodyBytes), volume: 1.0);
    return true;
  }

  @override
  Future<void> stop() async {
    try {
      await _player.stop();
    } catch (_) {}
  }
}

/// Azure AI Speech TTS REST v1 (`POST https://<region>.tts.speech.microsoft.com/cognitiveservices/v1`)
class AzureSpeechTtsProvider implements TtsProvider {
  final PluginProviderConfig config;
  final AudioPlayer _player = AudioPlayer();

  AzureSpeechTtsProvider(this.config);

  @override
  String get providerId => config.providerId;

  @override
  String get label => config.label;

  @override
  Future<bool> speak(
    String text, {
    String? voiceId,
    String? languageCode,
    double rate = 0.50,
    double pitch = 1.0,
  }) async {
    final key = (config.credentials['subscription_key'] ?? '').trim();
    final region = (config.credentials['region'] ?? '').trim();
    if (key.isEmpty || region.isEmpty) return false;

    final rawEndpoint = config.endpointUrl.trim().isNotEmpty
        ? config.endpointUrl.trim()
        : 'https://<region>.tts.speech.microsoft.com/cognitiveservices/v1';
    final endpoint = rawEndpoint.replaceAll('<region>', region);
    final lang = (languageCode ?? config.languageCode).trim().isNotEmpty
        ? (languageCode ?? config.languageCode).trim()
        : 'pt-BR';
    final voiceName = (voiceId ?? config.voiceId).trim().isNotEmpty
        ? (voiceId ?? config.voiceId).trim()
        : 'pt-BR-FranciscaNeural';
    final escaped = const HtmlEscape().convert(text);
    final ssml =
        "<speak version='1.0' xml:lang='$lang'><voice xml:lang='$lang' name='$voiceName'>$escaped</voice></speak>";

    final resp = await http
        .post(
          Uri.parse(endpoint),
          headers: {
            'Ocp-Apim-Subscription-Key': key,
            'Content-Type': 'application/ssml+xml',
            'X-Microsoft-OutputFormat': 'audio-16khz-128kbitrate-mono-mp3',
            'User-Agent': 'NexusMusicAccessibility/1.0',
          },
          body: ssml,
        )
        .timeout(Duration(milliseconds: config.timeoutMs));

    if (resp.statusCode < 200 || resp.statusCode >= 300) return false;
    if (resp.bodyBytes.isEmpty) return false;
    await _player.stop();
    await _player.play(BytesSource(resp.bodyBytes), volume: 1.0);
    return true;
  }

  @override
  Future<void> stop() async {
    try {
      await _player.stop();
    } catch (_) {}
  }
}

/// Provedor TTS customizado via proxy PHP isolado ou endpoint REST do dono.
class CustomHttpTtsProvider implements TtsProvider {
  final PluginProviderConfig config;
  final AudioPlayer _player = AudioPlayer();

  CustomHttpTtsProvider(this.config);

  @override
  String get providerId => config.providerId;

  @override
  String get label => config.label;

  @override
  Future<bool> speak(
    String text, {
    String? voiceId,
    String? languageCode,
    double rate = 0.50,
    double pitch = 1.0,
  }) async {
    final endpoint = config.endpointUrl.trim();
    if (endpoint.isEmpty) return false;
    final headerName =
        (config.credentials['header_name'] ?? 'Authorization').trim();
    final apiKey = (config.credentials['api_key'] ?? '').trim();
    final headers = <String, String>{'Content-Type': 'application/json'};
    if (apiKey.isNotEmpty) {
      headers[headerName.isEmpty ? 'Authorization' : headerName] = apiKey;
    }

    final resp = await http
        .post(
          Uri.parse(endpoint),
          headers: headers,
          body: jsonEncode({
            'text': text,
            'voiceId': voiceId ?? config.voiceId,
            'languageCode': languageCode ?? config.languageCode,
          }),
        )
        .timeout(Duration(milliseconds: config.timeoutMs));

    if (resp.statusCode < 200 || resp.statusCode >= 300) return false;
    final ctype = (resp.headers['content-type'] ?? '').toLowerCase();
    if (ctype.contains('audio/')) {
      await _player.stop();
      await _player.play(BytesSource(resp.bodyBytes), volume: 1.0);
      return true;
    }
    final decoded = jsonDecode(resp.body);
    final b64 = decoded is Map
        ? (decoded['audio_base64'] ?? decoded['audioContent'] ?? '').toString()
        : '';
    if (b64.isEmpty) return false;
    await _player.stop();
    await _player.play(BytesSource(base64Decode(b64)), volume: 1.0);
    return true;
  }

  @override
  Future<void> stop() async {
    try {
      await _player.stop();
    } catch (_) {}
  }
}

/// Wrapper com fallback automático seguro para TTS nativo em erro/timeout.
class SafeFallbackTtsProvider implements TtsProvider {
  final TtsProvider primary;
  final TtsProvider fallback;
  final Duration timeout;

  const SafeFallbackTtsProvider({
    required this.primary,
    required this.fallback,
    this.timeout = const Duration(seconds: 12),
  });

  @override
  String get providerId => primary.providerId;

  @override
  String get label => primary.label;

  @override
  Future<bool> speak(
    String text, {
    String? voiceId,
    String? languageCode,
    double rate = 0.50,
    double pitch = 1.0,
  }) async {
    if (primary.providerId != fallback.providerId) {
      try {
        final ok = await primary
            .speak(
              text,
              voiceId: voiceId,
              languageCode: languageCode,
              rate: rate,
              pitch: pitch,
            )
            .timeout(timeout);
        if (ok) return true;
      } catch (e) {
        debugPrint(
          '[SafeFallbackTtsProvider] Falha no provedor ${primary.providerId}, acionando fallback nativo: $e',
        );
      }
    }
    return fallback.speak(
      text,
      voiceId: voiceId,
      languageCode: languageCode,
      rate: rate,
      pitch: pitch,
    );
  }

  @override
  Future<void> stop() async {
    await primary.stop();
    if (primary.providerId != fallback.providerId) {
      await fallback.stop();
    }
  }
}

/// Fábrica de adaptadores em runtime a partir do `ProviderRegistryConfig`.
class PluginProviderFactory {
  PluginProviderFactory._();

  static MusicRecognitionProvider buildMusicProvider(
    PluginProviderConfig config,
  ) {
    switch (config.providerId) {
      case 'audd':
        return AuddMusicProvider(config);
      case 'acrcloud':
        return AcrCloudMusicProvider(config);
      case 'acoustid':
        return AcoustIdMusicProvider(config);
      default:
        return CustomHttpMusicProvider(config);
    }
  }

  static LibrasProvider buildLibrasProvider(PluginProviderConfig config) {
    switch (config.providerId) {
      case 'vlibras_widget':
        return VLibrasWidgetProvider(config);
      case 'libras_fallback_caption':
      case 'libras_local_avatar':
      default:
        return CaptionDactilologyLibrasProvider(config);
    }
  }

  static TtsProvider buildTtsProvider(PluginProviderConfig config) {
    final native = NativeFlutterTtsProvider();
    switch (config.providerId) {
      case 'tts_native_flutter':
        return native;
      case 'google_cloud_tts':
        return SafeFallbackTtsProvider(
          primary: GoogleCloudTtsProvider(config),
          fallback: native,
          timeout: Duration(milliseconds: config.timeoutMs),
        );
      case 'elevenlabs_tts':
        return SafeFallbackTtsProvider(
          primary: ElevenLabsTtsProvider(config),
          fallback: native,
          timeout: Duration(milliseconds: config.timeoutMs),
        );
      case 'azure_ai_speech':
        return SafeFallbackTtsProvider(
          primary: AzureSpeechTtsProvider(config),
          fallback: native,
          timeout: Duration(milliseconds: config.timeoutMs),
        );
      case 'tts_custom':
      default:
        return SafeFallbackTtsProvider(
          primary: CustomHttpTtsProvider(config),
          fallback: native,
          timeout: Duration(milliseconds: config.timeoutMs),
        );
    }
  }
}
