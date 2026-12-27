import 'dart:async';
import 'dart:convert';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:workmanager/workmanager.dart';
import '../config/nexus_contracts.dart';
import 'ai_tax_service.dart';
import 'backends_service.dart';
import 'ponte_sincronizacao_service.dart';
import 'sql_service.dart';

const String kNexusHighChannelId =
    NexusPonteSincronizacaoService.fcmHighChannelId;
const String kNexusHighChannelName =
    NexusPonteSincronizacaoService.fcmHighChannelName;
const String kNexusHighChannelDesc =
    NexusPonteSincronizacaoService.fcmHighChannelDesc;
const String kNexusScannerTaskName = 'nexus_periodic_opportunity_scan_task';

final FlutterLocalNotificationsPlugin _bgLocalPlugin =
    FlutterLocalNotificationsPlugin();
bool _bgChannelReady = false;

Future<void> _ensureNexusNotificationChannels(
  FlutterLocalNotificationsPlugin plugin,
) async {
  final androidPlugin = plugin.resolvePlatformSpecificImplementation<
      AndroidFlutterLocalNotificationsPlugin>();
  if (androidPlugin == null) return;
  await androidPlugin.createNotificationChannel(
    const AndroidNotificationChannel(
      kNexusHighChannelId,
      kNexusHighChannelName,
      description: kNexusHighChannelDesc,
      importance: Importance.max,
      playSound: true,
      enableVibration: true,
      showBadge: true,
    ),
  );
}

/// Handler Top-Level FCM v1 com App Fechado / Background
@pragma('vm:entry-point')
Future<void> nexusFirebaseMessagingBackgroundHandler(
  RemoteMessage message,
) async {
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(options: NexusRtdbConfig.firebaseOptions);
    }
  } catch (_) {}

  try {
    if (!_bgChannelReady) {
      await _bgLocalPlugin.initialize(
        const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          iOS: DarwinInitializationSettings(),
        ),
      );
      await _ensureNexusNotificationChannels(_bgLocalPlugin);
      _bgChannelReady = true;
    }

    final title = (message.notification?.title ??
            message.data['title'] ??
            'Nexus Tributário')
        .toString();
    final body = (message.notification?.body ??
            message.data['body'] ??
            'Nova oportunidade fiscal detectada.')
        .toString();

    await _bgLocalPlugin.show(
      DateTime.now().millisecondsSinceEpoch ~/ 1000,
      title,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          kNexusHighChannelId,
          kNexusHighChannelName,
          channelDescription: kNexusHighChannelDesc,
          importance: Importance.max,
          priority: Priority.high,
          playSound: true,
          enableVibration: true,
          styleInformation: BigTextStyleInformation(body, contentTitle: title),
        ),
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      ),
      payload: jsonEncode(message.data),
    );

    final voiceSpeech = (message.data['voice_speech'] ?? '').toString();
    if (message.data['auto_speak'] == '1' && voiceSpeech.isNotEmpty) {
      await NexusVoiceEngine.instance.speak(voiceSpeech, withChime: true);
    }
  } catch (_) {}
}

/// Dispatcher Workmanager em Background (roda periodicamente mesmo com aplicativo fechado)
@pragma('vm:entry-point')
void nexusWorkmanagerCallbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    try {
      await NexusBackendsService.instance.init();
      await NexusAiTaxService.instance.runOpportunityScanNow(
        uf: (inputData?['uf'] ?? 'SP').toString(),
        speakImmediately: true,
      );
      return true;
    } catch (_) {
      return false;
    }
  });
}

/// Serviço Unificado Firebase RTDB + FCM HTTP v1 + Notificações Locais + Scanner Background + Voz em Tempo Real
class NexusFirebaseService extends ChangeNotifier {
  NexusFirebaseService._();
  static final NexusFirebaseService instance = NexusFirebaseService._();

  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;
  FirebaseDatabase? _database;
  String? _fcmToken;
  StreamSubscription<DatabaseEvent>? _rtdbOpportunitiesSub;
  StreamSubscription<DatabaseEvent>? _rtdbCenariosSub;
  StreamSubscription<DatabaseEvent>? _rtdbCobrancasSub;
  StreamSubscription<DatabaseEvent>? _rtdbCobrancasAddedSub;
  StreamSubscription<DatabaseEvent>? _rtdbNotifsSub;
  StreamSubscription<RemoteMessage>? _fcmForegroundSub;
  StreamSubscription<String>? _fcmTokenRefreshSub;

  bool get isInitialized => _initialized;
  FirebaseDatabase? get database => _database;
  String? get fcmToken => _fcmToken;

  Future<void> _registerTokenWithBackend({
    required String token,
    required String usuarioId,
    required String perfil,
    required String uf,
  }) async {
    await NexusBackendsService.instance.executar(
      targetMethod: NexusBackendMethods.fcmRegistrar,
      arguments: {
        'usuario_id': usuarioId,
        'perfil': perfil,
        'uf': uf,
        'fcm_token': token,
        'tts_ativo': NexusVoiceEngine.instance.autoSpeakOpportunities ? 1 : 0,
      },
      queueIfOffline: true,
    );
  }

  Future<void> subscribeToRoleTopics(
    String perfil, {
    bool isOwner = false,
  }) async {
    try {
      final messaging = FirebaseMessaging.instance;
      final topics = NexusPonteSincronizacaoService.topicsForProfile(
        perfil,
        isOwner: isOwner,
      );
      for (final topic in topics) {
        await messaging.subscribeToTopic(topic);
      }
    } catch (_) {}
  }

  Future<void> initialize({
    String usuarioId = 'usr_demo',
    String perfil = 'CONTADOR',
    String uf = 'SP',
    int empresaId = 1,
    bool isOwner = false,
    void Function(Map<String, dynamic> opportunity)? onNewOpportunity,
    void Function(Map<String, dynamic> notification)? onNewNotification,
  }) async {
    if (_initialized) return;

    try {
      tz_data.initializeTimeZones();
    } catch (_) {}

    try {
      if (Firebase.apps.isEmpty) {
        try {
          await Firebase.initializeApp();
        } catch (_) {
          await Firebase.initializeApp(options: NexusRtdbConfig.firebaseOptions);
        }
      }

      if (Firebase.apps.isNotEmpty) {
        _database = FirebaseDatabase.instanceFor(
          app: Firebase.app(),
          databaseURL: NexusRtdbConfig.baseUrl,
        );
        try {
          _database!.setPersistenceEnabled(true);
        } catch (_) {}
      }

      FirebaseMessaging.onBackgroundMessage(
          nexusFirebaseMessagingBackgroundHandler);

      await _localNotifications.initialize(
        const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          iOS: DarwinInitializationSettings(),
        ),
      );
      await _ensureNexusNotificationChannels(_localNotifications);

      try {
        final messaging = FirebaseMessaging.instance;
        await messaging.requestPermission(alert: true, badge: true, sound: true);
        _fcmToken = await messaging.getToken();
        if (_fcmToken != null && _fcmToken!.isNotEmpty) {
          await _registerTokenWithBackend(
            token: _fcmToken!,
            usuarioId: usuarioId,
            perfil: perfil,
            uf: uf,
          );
        }
        await subscribeToRoleTopics(perfil, isOwner: isOwner);

        _fcmTokenRefreshSub?.cancel();
        _fcmTokenRefreshSub = messaging.onTokenRefresh.listen((newToken) async {
          _fcmToken = newToken;
          if (newToken.isNotEmpty) {
            await _registerTokenWithBackend(
              token: newToken,
              usuarioId: usuarioId,
              perfil: perfil,
              uf: uf,
            );
          }
        });

        _fcmForegroundSub?.cancel();
        _fcmForegroundSub = FirebaseMessaging.onMessage.listen((msg) async {
          final title =
              (msg.notification?.title ?? msg.data['title'] ?? 'Nexus Alerta')
                  .toString();
          final body =
              (msg.notification?.body ?? msg.data['body'] ?? '').toString();
          await showLocalAlert(title: title, body: body, data: msg.data);

          final rtdbKey =
              (msg.data['rtdb_key'] ?? msg.messageId ?? '').toString();
          await NexusSqlService.instance.saveNotification({
            'empresa_id': empresaId,
            'usuario_id': usuarioId,
            'titulo': title,
            'mensagem': body,
            'tipo': (msg.data['type'] ?? 'FCM_ALERT').toString(),
            'nivel': 'ALTA',
            'rtdb_key': rtdbKey,
            'voice_spoken': msg.data['auto_speak'] == '1' ? 1 : 0,
          });

          final voiceSpeech =
              (msg.data['voice_speech'] ?? body).toString().trim();
          if (msg.data['auto_speak'] == '1' && voiceSpeech.isNotEmpty) {
            await NexusVoiceEngine.instance.speak(voiceSpeech, withChime: true);
          }
        });
      } catch (e) {
        debugPrint('[NexusFirebaseService] FCM parcial/offline: $e');
      }

      // Escuta RTDB em tempo real de oportunidades, notificações da empresa, cenários e cobranças
      if (_database != null) {
        _rtdbOpportunitiesSub?.cancel();
        _rtdbOpportunitiesSub = _database!
            .ref(NexusRtdbPaths.oportunidades)
            .limitToLast(5)
            .onChildAdded
            .listen((event) async {
          final val = event.snapshot.value;
          if (val is Map) {
            final map = <String, dynamic>{
              'rtdb_key': event.snapshot.key ?? '',
              ...Map<String, dynamic>.from(val),
            };
            await NexusSqlService.instance.saveOpportunity(map);
            onNewOpportunity?.call(map);
            final speech = (map['voice_script'] ?? '').toString();
            if (map['auto_speak'] == true &&
                speech.isNotEmpty &&
                NexusVoiceEngine.instance.autoSpeakOpportunities) {
              await NexusVoiceEngine.instance.speak(speech, withChime: true);
            }
          }
        });

        _rtdbNotifsSub?.cancel();
        _rtdbNotifsSub = _database!
            .ref(NexusRtdbPaths.empresaNotificacoes(empresaId))
            .limitToLast(10)
            .onChildAdded
            .listen((event) async {
          final val = event.snapshot.value;
          if (val is Map) {
            final map = <String, dynamic>{
              'empresa_id': empresaId,
              'rtdb_key': event.snapshot.key ?? '',
              ...Map<String, dynamic>.from(val),
            };
            await NexusSqlService.instance.saveNotification(map);
            onNewNotification?.call(map);
          }
        });

        _rtdbCenariosSub?.cancel();
        _rtdbCenariosSub = _database!
            .ref(NexusRtdbPaths.cenariosLive)
            .limitToLast(5)
            .onChildAdded
            .listen((event) async {
          final val = event.snapshot.value;
          if (val is Map) {
            await NexusSqlService.instance.saveScenario(
              Map<String, dynamic>.from(val),
            );
          }
        });

        Future<void> handleRtdbCharge(DatabaseEvent event) async {
          final val = event.snapshot.value;
          if (val is Map) {
            final map = Map<String, dynamic>.from(val);
            if ((map['referencia'] ?? '').toString().isNotEmpty) {
              await NexusSqlService.instance.savePixCharge(map);
            }
          }
        }

        _rtdbCobrancasAddedSub?.cancel();
        _rtdbCobrancasAddedSub = _database!
            .ref(NexusRtdbPaths.cobrancasLive)
            .limitToLast(10)
            .onChildAdded
            .listen(handleRtdbCharge);

        _rtdbCobrancasSub?.cancel();
        _rtdbCobrancasSub = _database!
            .ref(NexusRtdbPaths.cobrancasLive)
            .limitToLast(10)
            .onChildChanged
            .listen(handleRtdbCharge);
      }

      // Registra tarefa periódica Workmanager para scanner contínuo mesmo fechado
      try {
        await Workmanager().initialize(
          nexusWorkmanagerCallbackDispatcher,
          isInDebugMode: kDebugMode,
        );
        await Workmanager().registerPeriodicTask(
          kNexusScannerTaskName,
          kNexusScannerTaskName,
          frequency: const Duration(minutes: 30),
          inputData: {'uf': uf, 'empresa_id': empresaId},
          existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
        );
      } catch (_) {}

      _initialized = true;
    } catch (e) {
      debugPrint('[NexusFirebaseService] Modo resiliente REST ativo: $e');
    }
    notifyListeners();
  }

  Future<void> showLocalAlert({
    required String title,
    required String body,
    Map<String, dynamic> data = const {},
  }) async {
    try {
      await _localNotifications.show(
        DateTime.now().millisecondsSinceEpoch ~/ 1000,
        title,
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            kNexusHighChannelId,
            kNexusHighChannelName,
            channelDescription: kNexusHighChannelDesc,
            importance: Importance.max,
            priority: Priority.high,
            playSound: true,
            enableVibration: true,
            styleInformation: BigTextStyleInformation(body, contentTitle: title),
          ),
          iOS: const DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
          ),
        ),
        payload: jsonEncode(data),
      );
    } catch (_) {}
  }

  DatabaseReference? ref(String path) {
    if (_database == null) return null;
    final clean = path.startsWith('/') ? path.substring(1) : path;
    return _database!.ref(clean);
  }

  Stream<DatabaseEvent>? watchPath(String path) => ref(path)?.onValue;

  Stream<Map<String, dynamic>> watchMap(String path) =>
      NexusPonteSincronizacaoService.instance.watchMapNode(_database, path);

  @override
  void dispose() {
    _rtdbOpportunitiesSub?.cancel();
    _rtdbCenariosSub?.cancel();
    _rtdbCobrancasSub?.cancel();
    _rtdbCobrancasAddedSub?.cancel();
    _rtdbNotifsSub?.cancel();
    _fcmForegroundSub?.cancel();
    _fcmTokenRefreshSub?.cancel();
    super.dispose();
  }
}
