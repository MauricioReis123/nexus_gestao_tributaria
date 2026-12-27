import 'dart:async';
import 'package:firebase_database/firebase_database.dart';
import '../config/nexus_contracts.dart';

/// Ponte Centralizada de Sincronização Firebase (Realtime Database + FCM + Tópicos + Payloads)
/// Concentra paths, canais, estruturas de eventos e stream helpers compartilháveis entre módulos.
class NexusPonteSincronizacaoService {
  NexusPonteSincronizacaoService._();
  static final NexusPonteSincronizacaoService instance =
      NexusPonteSincronizacaoService._();

  // Canais FCM canônicos
  static const String fcmHighChannelId = 'nexus_tributario_high_channel';
  static const String fcmHighChannelName = 'Nexus Tributário Prioritário';
  static const String fcmHighChannelDesc =
      'Alertas de oportunidades fiscais, prazos de guias, recuperação de créditos e anúncios por voz em tempo real.';

  // Tópicos FCM para broadcast segmentado
  static const String topicOportunidadesGerais = 'nexus_oportunidades_gerais';
  static const String topicPrazosCriticos = 'nexus_prazos_criticos';
  static const String topicOwnerPriority = 'nexus_owner_priority';

  // Constantes de Paths RTDB centralizadas (paridade 1:1 com PHP & nexus_contracts.dart)
  static String get pathOportunidades => NexusRtdbPaths.oportunidades;
  static String get pathDispositivos => NexusRtdbPaths.dispositivos;
  static String get pathOwnerMode => NexusRtdbPaths.ownerMode;
  static String get pathCenariosLive => NexusRtdbPaths.cenariosLive;
  static String get pathCobrancasLive => NexusRtdbPaths.cobrancasLive;
  static String get pathImpressaoRemota => NexusRtdbPaths.impressaoRemota;
  static String get pathMarketing => NexusRtdbPaths.marketing;

  static String pathEmpresaNotificacoes(int empresaId) =>
      NexusRtdbPaths.empresaNotificacoes(empresaId);

  static String pathOportunidadeItem(String rtdbKey) =>
      NexusRtdbPaths.oportunidadeItem(rtdbKey);

  static String pathDispositivoUsuario(String usuarioId) =>
      NexusRtdbPaths.dispositivoUsuario(usuarioId);

  static String sanitizeRtdbKey(String raw) {
    final clean = raw.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    return clean.isEmpty ? 'default' : clean;
  }

  /// Estrutura canônica de payload RTDB para nova oportunidade tributária + voz
  static Map<String, dynamic> buildOpportunityRtdbPayload({
    required String rtdbKey,
    required String eixo,
    required String titulo,
    required String resumo,
    required double valorEstimado,
    required String voiceScript,
    String prioridade = 'ALTA',
    bool autoSpeak = true,
  }) {
    return {
      'rtdb_key': rtdbKey,
      'eixo': eixo,
      'titulo': titulo,
      'resumo': resumo,
      'valor_estimado': valorEstimado,
      'prioridade': prioridade,
      'voice_script': voiceScript,
      'auto_speak': autoSpeak,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    };
  }

  /// Estrutura canônica de payload FCM HTTP v1 data-message compatível com PHP
  static Map<String, dynamic> buildFcmEventPayload({
    required String type,
    required String title,
    required String body,
    required String voiceSpeech,
    String rtdbKey = '',
    bool autoSpeak = true,
  }) {
    return {
      'type': type,
      'title': title,
      'body': body,
      'rtdb_key': rtdbKey,
      'voice_alert': autoSpeak ? '1' : '0',
      'auto_speak': autoSpeak ? '1' : '0',
      'voice_speech': voiceSpeech,
      'channel_id': fcmHighChannelId,
      'click_action': 'FLUTTER_NOTIFICATION_CLICK',
    };
  }

  /// Lista de tópicos aplicáveis por perfil operacional
  static List<String> topicsForProfile(String perfil, {bool isOwner = false}) {
    final topics = <String>[
      topicOportunidadesGerais,
      topicPrazosCriticos,
      'nexus_perfil_${sanitizeRtdbKey(perfil.toLowerCase())}',
    ];
    if (isOwner) topics.add(topicOwnerPriority);
    return topics;
  }

  /// Stream seguro para qualquer path do FirebaseDatabase ativo
  Stream<Map<String, dynamic>> watchMapNode(
    FirebaseDatabase? db,
    String path,
  ) {
    if (db == null) return const Stream.empty();
    final clean = path.startsWith('/') ? path.substring(1) : path;
    return db.ref(clean).onValue.map((event) {
      final val = event.snapshot.value;
      if (val is Map) return Map<String, dynamic>.from(val);
      return <String, dynamic>{};
    });
  }

  /// Stream seguro de coleções em lista no FirebaseDatabase (ex: fila de impressão remota / marketing)
  Stream<List<Map<String, dynamic>>> watchListMapNode(
    FirebaseDatabase? db,
    String path, {
    int limitToLast = 30,
  }) {
    if (db == null) return const Stream.empty();
    final clean = path.startsWith('/') ? path.substring(1) : path;
    return db.ref(clean).limitToLast(limitToLast).onValue.map((event) {
      final val = event.snapshot.value;
      if (val is! Map) return <Map<String, dynamic>>[];
      final items = <Map<String, dynamic>>[];
      val.forEach((k, v) {
        if (v is Map) {
          items.add({'_rtdb_key': k.toString(), ...Map<String, dynamic>.from(v)});
        }
      });
      return items;
    });
  }
}
