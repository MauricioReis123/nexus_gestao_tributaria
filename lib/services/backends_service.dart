import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../config/nexus_contracts.dart';
import '../config/nexus_theme.dart';

/// Serviço Central de Conexão Backend PHP (WordPress AJAX Router) + Cache de Domínio/IP HTTP/HTTPS + Fila Offline
class NexusBackendsService extends ChangeNotifier {
  NexusBackendsService._();
  static final NexusBackendsService instance = NexusBackendsService._();

  static const String _outboxKey = 'nexus_offline_outbox_v1';

  String _backendDomain = NexusRouterConfig.defaultDomain;
  String _backendScheme = NexusRouterConfig.defaultScheme;
  String _workingAjaxUrl = NexusRouterConfig.baseUrl;
  bool _hasCustomDomain = false;
  bool _initialized = false;
  bool _lastConnectedOk = false;
  String _lastLatencyLabel = 'Não testado';

  String? _cachedNonce;
  DateTime? _nonceObtainedAt;
  String? _sessionCookie;
  final List<Map<String, dynamic>> _outboxQueue = [];

  String get backendDomain => _backendDomain;
  String get backendScheme => _backendScheme;
  String get workingAjaxUrl => _workingAjaxUrl;
  bool get hasCustomDomain => _hasCustomDomain;
  bool get lastConnectedOk => _lastConnectedOk;
  String get lastLatencyLabel => _lastLatencyLabel;
  int get pendingOutboxCount => _outboxQueue.length;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedScheme = prefs.getString(NexusRouterConfig.schemeStorageKey);
      final savedDomain = prefs.getString(NexusRouterConfig.domainStorageKey);
      final savedWorkingUrl =
          prefs.getString(NexusRouterConfig.cachedWorkingUrlKey);

      if (savedScheme != null && savedScheme.isNotEmpty) {
        _backendScheme = NexusRouterConfig.normalizeScheme(savedScheme);
      }
      if (savedDomain != null && savedDomain.trim().isNotEmpty) {
        _backendDomain = NexusRouterConfig.normalizeBackendDomain(
          savedDomain,
          preferredScheme: _backendScheme,
        );
        _hasCustomDomain = true;
      } else {
        _backendDomain = NexusRouterConfig.normalizeBackendDomain(
          NexusRouterConfig.defaultDomain,
          preferredScheme: _backendScheme,
        );
      }
      _workingAjaxUrl = (savedWorkingUrl != null && savedWorkingUrl.isNotEmpty)
          ? savedWorkingUrl
          : NexusRouterConfig.resolveAjaxEndpointFromDomain(
              _backendDomain,
              preferredScheme: _backendScheme,
            );

      final rawOutbox = prefs.getString(_outboxKey);
      if (rawOutbox != null && rawOutbox.isNotEmpty) {
        final decoded = jsonDecode(rawOutbox);
        if (decoded is List) {
          _outboxQueue
            ..clear()
            ..addAll(decoded.whereType<Map>().map(
                  (e) => Map<String, dynamic>.from(e),
                ));
        }
      }
    } catch (_) {}
    notifyListeners();
  }

  Future<Map<String, String>> setBackendScheme(
    String scheme, {
    String? currentRawDomain,
  }) async {
    await init();
    _backendScheme = NexusRouterConfig.normalizeScheme(scheme);
    _backendDomain = NexusRouterConfig.normalizeBackendDomain(
      currentRawDomain ?? _backendDomain,
      preferredScheme: _backendScheme,
    );
    _workingAjaxUrl = NexusRouterConfig.resolveAjaxEndpointFromDomain(
      _backendDomain,
      preferredScheme: _backendScheme,
    );
    _cachedNonce = null;
    _nonceObtainedAt = null;
    _sessionCookie = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(NexusRouterConfig.schemeStorageKey, _backendScheme);
    await prefs.setString(NexusRouterConfig.domainStorageKey, _backendDomain);
    await prefs.setString(
        NexusRouterConfig.cachedWorkingUrlKey, _workingAjaxUrl);
    notifyListeners();
    return {
      'scheme': _backendScheme,
      'domain': _backendDomain,
      'ajaxUrl': _workingAjaxUrl,
    };
  }

  Future<Map<String, String>> saveBackendDomain(
    String rawInput, {
    String? scheme,
  }) async {
    await init();
    final targetScheme =
        NexusRouterConfig.normalizeScheme(scheme ?? _backendScheme);
    if (!NexusRouterConfig.isValidBackendDomainInput(
      rawInput,
      preferredScheme: targetScheme,
    )) {
      throw const FormatException(
          'Domínio ou IP inválido. Ex: 192.168.12.9/servshop');
    }

    _backendScheme = targetScheme;
    _backendDomain = NexusRouterConfig.normalizeBackendDomain(
      rawInput,
      preferredScheme: _backendScheme,
    );
    _workingAjaxUrl = NexusRouterConfig.resolveAjaxEndpointFromDomain(
      _backendDomain,
      preferredScheme: _backendScheme,
    );
    _hasCustomDomain = true;
    _cachedNonce = null;
    _nonceObtainedAt = null;
    _sessionCookie = null;

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(NexusRouterConfig.schemeStorageKey, _backendScheme);
    await prefs.setString(NexusRouterConfig.domainStorageKey, _backendDomain);
    await prefs.setString(
        NexusRouterConfig.cachedWorkingUrlKey, _workingAjaxUrl);
    notifyListeners();
    return {
      'scheme': _backendScheme,
      'domain': _backendDomain,
      'ajaxUrl': _workingAjaxUrl,
    };
  }

  Future<Map<String, String>> resetBackendDomain() async {
    await init();
    _backendScheme = NexusRouterConfig.defaultScheme;
    _backendDomain = NexusRouterConfig.defaultDomain;
    _workingAjaxUrl = NexusRouterConfig.baseUrl;
    _hasCustomDomain = false;
    _cachedNonce = null;
    _nonceObtainedAt = null;
    _sessionCookie = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(NexusRouterConfig.domainStorageKey);
    await prefs.remove(NexusRouterConfig.cachedWorkingUrlKey);
    await prefs.setString(NexusRouterConfig.schemeStorageKey, _backendScheme);
    notifyListeners();
    return {
      'scheme': _backendScheme,
      'domain': _backendDomain,
      'ajaxUrl': _workingAjaxUrl,
    };
  }

  Future<Map<String, dynamic>> testBackendConnection() async {
    await init();
    final sw = Stopwatch()..start();
    final candidates = NexusRouterConfig.candidateAjaxEndpoints(
      _backendDomain,
      preferredScheme: _backendScheme,
    );

    for (final endpoint in candidates) {
      try {
        final uri = Uri.parse(
            '$endpoint?action=${NexusRouterConfig.nonceAction}');
        final resp = await http
            .get(uri)
            .timeout(NexusRouterConfig.probeNonceTimeout);
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          final parsed = _tryDecodeJson(resp.body);
          final nonce = (parsed?['nonce'] ??
                  parsed?['data']?['nonce'] ??
                  '')
              .toString();
          if (nonce.isNotEmpty || parsed?['success'] == true) {
            sw.stop();
            _captureSessionCookies(resp.headers);
            _workingAjaxUrl = endpoint;
            _cachedNonce = nonce.isNotEmpty ? nonce : null;
            _nonceObtainedAt = nonce.isNotEmpty ? DateTime.now() : null;
            _lastConnectedOk = true;
            _lastLatencyLabel = '${sw.elapsedMilliseconds}ms';

            final prefs = await SharedPreferences.getInstance();
            await prefs.setString(
                NexusRouterConfig.cachedWorkingUrlKey, endpoint);
            notifyListeners();

            return {
              'ok': true,
              'domain': _backendDomain,
              'ajaxUrl': endpoint,
              'latency_ms': sw.elapsedMilliseconds,
              'message':
                  'Conectado com sucesso (${sw.elapsedMilliseconds}ms) em $endpoint',
            };
          }
        }
      } catch (_) {}
    }

    sw.stop();
    _lastConnectedOk = false;
    _lastLatencyLabel = 'Sem resposta';
    notifyListeners();
    return {
      'ok': false,
      'domain': _backendDomain,
      'ajaxUrl': _workingAjaxUrl,
      'message':
          'Não foi possível obter nonce em $_workingAjaxUrl. Verifique o IP/domínio e se o Laragon/WordPress está acessível.',
    };
  }

  void _captureSessionCookies(Map<String, String> headers) {
    final rawSetCookie = headers['set-cookie'];
    if (rawSetCookie == null || rawSetCookie.trim().isEmpty) return;
    final parts = rawSetCookie
        .split(RegExp(r',(?=\s*[^;=,\s]+=)'))
        .map((segment) => segment.split(';').first.trim())
        .where((pair) => pair.contains('='))
        .toList();
    if (parts.isEmpty) return;
    final merged = <String, String>{};
    if (_sessionCookie != null && _sessionCookie!.isNotEmpty) {
      for (final existing in _sessionCookie!.split(';')) {
        final idx = existing.indexOf('=');
        if (idx > 0) {
          merged[existing.substring(0, idx).trim()] =
              existing.substring(idx + 1).trim();
        }
      }
    }
    for (final pair in parts) {
      final idx = pair.indexOf('=');
      if (idx > 0) {
        merged[pair.substring(0, idx).trim()] = pair.substring(idx + 1).trim();
      }
    }
    _sessionCookie =
        merged.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  Map<String, String> _requestHeaders() {
    final headers = <String, String>{
      'Accept': 'application/json',
    };
    if (_sessionCookie != null && _sessionCookie!.isNotEmpty) {
      headers['Cookie'] = _sessionCookie!;
    }
    return headers;
  }

  Future<String?> _fetchRouterNonce(
    String endpoint, {
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh &&
        _cachedNonce != null &&
        _cachedNonce!.isNotEmpty &&
        _nonceObtainedAt != null &&
        DateTime.now().difference(_nonceObtainedAt!).inMinutes < 15) {
      return _cachedNonce;
    }
    try {
      final uri =
          Uri.parse('$endpoint?action=${NexusRouterConfig.nonceAction}');
      final resp = await http
          .get(uri, headers: _requestHeaders())
          .timeout(NexusRouterConfig.probeNonceTimeout);
      _captureSessionCookies(resp.headers);
      final parsed = _tryDecodeJson(resp.body);
      final nonce =
          (parsed?['nonce'] ?? parsed?['data']?['nonce'] ?? '').toString();
      if (nonce.isNotEmpty) {
        _cachedNonce = nonce;
        _nonceObtainedAt = DateTime.now();
        return nonce;
      }
    } catch (_) {}
    return null;
  }

  bool _isInvalidNonceResponse(int statusCode, Map<String, dynamic>? parsed) {
    if (statusCode == 403) return true;
    final msg = (parsed?['message'] ?? parsed?['data']?['message'] ?? '')
        .toString()
        .toLowerCase();
    return msg.contains('nonce');
  }

  /// Executa chamada segura ao método PHP em `backend-nexusTributario.php` via `omni_global_router`
  Future<Map<String, dynamic>> executar({
    required String targetMethod,
    Map<String, dynamic> arguments = const {},
    bool queueIfOffline = false,
  }) async {
    await init();
    final endpoint = _workingAjaxUrl;

    try {
      final routerArgs = arguments.containsKey('dados')
          ? <String, dynamic>{'dados': arguments}
          : arguments;
      final jsonPayload = jsonEncode(<String, dynamic>{
        'backend_file': NexusRouterConfig.backendFile,
        'class_name': NexusRouterConfig.className,
        'target_method': targetMethod,
        'args': routerArgs,
      });

      Future<http.Response> sendWithNonce(String nonce) {
        final formBody = <String, String>{
          'action': NexusRouterConfig.routerAction,
          'nonce': nonce,
          'payload': jsonPayload,
        };
        return http
            .post(
              Uri.parse(endpoint),
              headers: _requestHeaders(),
              body: formBody,
            )
            .timeout(NexusRouterConfig.routerRequestTimeout);
      }

      var nonce = await _fetchRouterNonce(endpoint);
      if (nonce == null || nonce.isEmpty) {
        if (queueIfOffline) await _enqueueOffline(targetMethod, arguments);
        _lastConnectedOk = false;
        return {
          'success': false,
          'sucesso': false,
          'offline_queued': queueIfOffline,
          'message':
              'Não foi possível obter nonce do servidor ($endpoint?action=${NexusRouterConfig.nonceAction}).',
        };
      }

      var resp = await sendWithNonce(nonce);
      _captureSessionCookies(resp.headers);
      var parsed = _tryDecodeJson(resp.body);

      // Se o nonce expirou ou foi rejeitado (HTTP 403 / "Nonce invalido ou ausente."), renova e tenta 1 vez
      if (_isInvalidNonceResponse(resp.statusCode, parsed)) {
        _cachedNonce = null;
        _nonceObtainedAt = null;
        final freshNonce =
            await _fetchRouterNonce(endpoint, forceRefresh: true);
        if (freshNonce != null && freshNonce.isNotEmpty) {
          nonce = freshNonce;
          resp = await sendWithNonce(nonce);
          _captureSessionCookies(resp.headers);
          parsed = _tryDecodeJson(resp.body);
        }
      }

      if (parsed != null) {
        // Desembrulha padrão WordPress wp_send_json_success ou envelope ok() preservando chaves do nível raiz e de data
        if (parsed['data'] is Map) {
          final dataMap = Map<String, dynamic>.from(parsed['data'] as Map);
          final merged = <String, dynamic>{...parsed, ...dataMap};
          merged['sucesso'] = parsed['sucesso'] ?? dataMap['sucesso'] ?? (parsed['success'] == true);
          merged['success'] = parsed['success'] ?? merged['sucesso'];
          merged['message'] ??= dataMap['message'];
          merged['data'] = dataMap;
          _lastConnectedOk = resp.statusCode < 400 && merged['sucesso'] == true;
          return merged;
        }
        if (resp.statusCode >= 400 && parsed['sucesso'] == null) {
          parsed['sucesso'] = false;
          parsed['success'] = false;
        }
        _lastConnectedOk = resp.statusCode < 400;
        return parsed;
      }
      return {
        'success': false,
        'sucesso': false,
        'message': 'Resposta não-JSON do servidor (HTTP ${resp.statusCode}).',
      };
    } on TimeoutException {
      if (queueIfOffline) await _enqueueOffline(targetMethod, arguments);
      return {
        'success': false,
        'sucesso': false,
        'offline_queued': queueIfOffline,
        'message': 'Tempo limite excedido ao comunicar com $endpoint.',
      };
    } on SocketException catch (e) {
      if (queueIfOffline) await _enqueueOffline(targetMethod, arguments);
      return {
        'success': false,
        'sucesso': false,
        'offline_queued': queueIfOffline,
        'message': 'Servidor offline/inalcançável (${e.message}).',
      };
    } catch (e) {
      if (queueIfOffline) await _enqueueOffline(targetMethod, arguments);
      return {
        'success': false,
        'sucesso': false,
        'offline_queued': queueIfOffline,
        'message': 'Falha na comunicação com backend: $e',
      };
    }
  }

  Future<void> _enqueueOffline(
    String targetMethod,
    Map<String, dynamic> arguments,
  ) async {
    _outboxQueue.add({
      'target_method': targetMethod,
      'arguments': arguments,
      'queued_at': DateTime.now().toIso8601String(),
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_outboxKey, jsonEncode(_outboxQueue));
    notifyListeners();
  }

  Future<int> flushOfflineOutbox() async {
    await init();
    if (_outboxQueue.isEmpty) return 0;
    final copy = List<Map<String, dynamic>>.from(_outboxQueue);
    int flushed = 0;
    for (final item in copy) {
      final res = await executar(
        targetMethod: (item['target_method'] ?? '').toString(),
        arguments: Map<String, dynamic>.from(item['arguments'] as Map? ?? {}),
        queueIfOffline: false,
      );
      if (res['sucesso'] == true || res['success'] == true) {
        _outboxQueue.remove(item);
        flushed++;
      } else {
        break;
      }
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_outboxKey, jsonEncode(_outboxQueue));
    notifyListeners();
    return flushed;
  }

  static const String _selicRatePrefKey = 'nexus_selic_monthly_pct_v1';
  static const String _selicUpdatedAtPrefKey = 'nexus_selic_updated_at_v1';

  /// Obtém taxa SELIC mensal acumulada oficial (Banco Central SGS série 4390) com cache de 6h
  Future<({double monthlyPct, String source, String referenceDate})>
      fetchSelicMonthlyRate({bool forceRefresh = false}) async {
    final prefs = await SharedPreferences.getInstance();
    if (!forceRefresh) {
      final cachedVal = prefs.getDouble(_selicRatePrefKey);
      final cachedTs = prefs.getInt(_selicUpdatedAtPrefKey) ?? 0;
      if (cachedVal != null &&
          DateTime.now().millisecondsSinceEpoch - cachedTs < 6 * 3600 * 1000) {
        return (
          monthlyPct: cachedVal,
          source: 'BCB_SGS_4390_CACHE',
          referenceDate: prefs.getString('${_selicUpdatedAtPrefKey}_date') ?? '',
        );
      }
    }

    try {
      final uri = Uri.parse(
        'https://api.bcb.gov.br/dados/serie/bcdata.sgs.4390/dados/ultimos/1?formato=json',
      );
      final resp = await http.get(uri).timeout(const Duration(seconds: 10));
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        final decoded = jsonDecode(resp.body);
        if (decoded is List && decoded.isNotEmpty && decoded.first is Map) {
          final first = Map<String, dynamic>.from(decoded.first as Map);
          final parsedVal = double.tryParse(
                (first['valor'] ?? '').toString().replaceAll(',', '.'),
              ) ??
              0.0;
          final refDate = (first['data'] ?? '').toString();
          if (parsedVal > 0 && parsedVal < 10) {
            await prefs.setDouble(_selicRatePrefKey, parsedVal);
            await prefs.setInt(
              _selicUpdatedAtPrefKey,
              DateTime.now().millisecondsSinceEpoch,
            );
            await prefs.setString('${_selicUpdatedAtPrefKey}_date', refDate);
            return (
              monthlyPct: parsedVal,
              source: 'BCB_SGS_4390',
              referenceDate: refDate,
            );
          }
        }
      }
    } catch (_) {}

    final phpRes = await executar(
      targetMethod: NexusBackendMethods.selicTaxaObter,
      arguments: const {},
    );
    final phpVal = (phpRes['monthly_pct'] as num?)?.toDouble() ?? 0.0;
    if (phpRes['sucesso'] == true && phpVal > 0) {
      await prefs.setDouble(_selicRatePrefKey, phpVal);
      return (
        monthlyPct: phpVal,
        source: (phpRes['source'] ?? 'PHP_BCB_4390').toString(),
        referenceDate: (phpRes['reference_date'] ?? '').toString(),
      );
    }

    final fallback = prefs.getDouble(_selicRatePrefKey) ?? 0.97;
    return (
      monthlyPct: fallback,
      source: 'FALLBACK_BCB_REFERENCIA',
      referenceDate: '',
    );
  }

  /// Fallback direto público multi-provedor para CNPJ (BrasilAPI -> publica.cnpj.ws -> ReceitaWS)
  Future<Map<String, dynamic>> lookupCnpjDirectFallback(String rawCnpj) async {
    final digits = rawCnpj.replaceAll(RegExp(r'\D'), '');
    if (digits.length != 14) {
      return {'sucesso': false, 'message': 'CNPJ inválido.'};
    }

    // 1. BrasilAPI
    try {
      final resp = await http
          .get(Uri.parse('https://brasilapi.com.br/api/cnpj/v1/$digits'))
          .timeout(const Duration(seconds: 12));
      final parsed = _tryDecodeJson(resp.body);
      if (resp.statusCode >= 200 &&
          resp.statusCode < 300 &&
          parsed != null &&
          parsed['razao_social'] != null) {
        return {
          'sucesso': true,
          'tipo': 'CNPJ',
          'fonte': 'brasilapi.com.br',
          'dados': parsed,
        };
      }
    } catch (_) {}

    // 2. publica.cnpj.ws
    try {
      final resp = await http
          .get(Uri.parse('https://publica.cnpj.ws/cnpj/$digits'))
          .timeout(const Duration(seconds: 12));
      final parsed = _tryDecodeJson(resp.body);
      if (resp.statusCode >= 200 &&
          resp.statusCode < 300 &&
          parsed != null &&
          parsed['razao_social'] != null) {
        final est = parsed['estabelecimento'] is Map
            ? Map<String, dynamic>.from(parsed['estabelecimento'] as Map)
            : <String, dynamic>{};
        final ativ = est['atividade_principal'] is Map
            ? Map<String, dynamic>.from(est['atividade_principal'] as Map)
            : <String, dynamic>{};
        final cidade = est['cidade'] is Map
            ? Map<String, dynamic>.from(est['cidade'] as Map)
            : <String, dynamic>{};
        final estado = est['estado'] is Map
            ? Map<String, dynamic>.from(est['estado'] as Map)
            : <String, dynamic>{};
        final simples = parsed['simples'] is Map
            ? Map<String, dynamic>.from(parsed['simples'] as Map)
            : <String, dynamic>{};
        final normalized = <String, dynamic>{
          'cnpj': digits,
          'razao_social': parsed['razao_social'],
          'nome_fantasia': est['nome_fantasia'] ?? parsed['razao_social'],
          'municipio': cidade['nome'] ?? '',
          'uf': estado['sigla'] ?? '',
          'cnae_fiscal': ativ['id'] ?? '',
          'cnae_fiscal_descricao': ativ['descricao'] ?? '',
          'email': est['email'] ?? '',
          'ddd_telefone_1':
              '${est['ddd1'] ?? ''}${est['telefone1'] ?? ''}'.trim(),
          'opcao_pelo_simples':
              (simples['simples'] ?? '').toString().toLowerCase() == 'sim',
          'opcao_pelo_mei':
              (simples['mei'] ?? '').toString().toLowerCase() == 'sim',
          'descricao_situacao_cadastral':
              est['situacao_cadastral'] ?? 'ATIVA',
        };
        return {
          'sucesso': true,
          'tipo': 'CNPJ',
          'fonte': 'publica.cnpj.ws',
          'dados': normalized,
        };
      }
    } catch (_) {}

    // 3. ReceitaWS
    try {
      final resp = await http
          .get(Uri.parse('https://receitaws.com.br/v1/cnpj/$digits'))
          .timeout(const Duration(seconds: 12));
      final parsed = _tryDecodeJson(resp.body);
      if (resp.statusCode >= 200 &&
          resp.statusCode < 300 &&
          parsed != null &&
          parsed['nome'] != null &&
          parsed['status'] != 'ERROR') {
        final ativList = parsed['atividade_principal'] is List
            ? parsed['atividade_principal'] as List
            : const [];
        final ativ0 = ativList.isNotEmpty && ativList.first is Map
            ? Map<String, dynamic>.from(ativList.first as Map)
            : <String, dynamic>{};
        final simples = parsed['simples'] is Map
            ? Map<String, dynamic>.from(parsed['simples'] as Map)
            : <String, dynamic>{};
        final simei = parsed['simei'] is Map
            ? Map<String, dynamic>.from(parsed['simei'] as Map)
            : <String, dynamic>{};
        final normalized = <String, dynamic>{
          'cnpj': digits,
          'razao_social': parsed['nome'],
          'nome_fantasia': (parsed['fantasia'] ?? '').toString().isNotEmpty
              ? parsed['fantasia']
              : parsed['nome'],
          'municipio': parsed['municipio'] ?? '',
          'uf': parsed['uf'] ?? '',
          'cnae_fiscal': (ativ0['code'] ?? '')
              .toString()
              .replaceAll(RegExp(r'\D'), ''),
          'cnae_fiscal_descricao': ativ0['text'] ?? '',
          'email': parsed['email'] ?? '',
          'ddd_telefone_1': parsed['telefone'] ?? '',
          'opcao_pelo_simples': simples['optante'] == true,
          'opcao_pelo_mei': simei['optante'] == true,
          'descricao_situacao_cadastral': parsed['situacao'] ?? 'ATIVA',
        };
        return {
          'sucesso': true,
          'tipo': 'CNPJ',
          'fonte': 'receitaws.com.br',
          'dados': normalized,
        };
      }
    } catch (_) {}

    return {
      'sucesso': false,
      'message':
          'Falha ao consultar CNPJ nas bases BrasilAPI, CNPJ.ws e ReceitaWS.',
    };
  }

  Map<String, dynamic>? _tryDecodeJson(String raw) {
    try {
      final d = jsonDecode(raw.trim());
      if (d is Map) return Map<String, dynamic>.from(d);
    } catch (_) {}
    return null;
  }
}

/// Card Neon Ciano de Configuração de Domínio/IP Backend em Cache (reutilizável fora de painéis admin)
class NexusBackendDomainConfigCard extends StatefulWidget {
  final bool compact;
  final void Function(String domain, String ajaxUrl)? onSaved;

  const NexusBackendDomainConfigCard({
    super.key,
    this.compact = false,
    this.onSaved,
  });

  @override
  State<NexusBackendDomainConfigCard> createState() =>
      _NexusBackendDomainConfigCardState();
}

class _NexusBackendDomainConfigCardState
    extends State<NexusBackendDomainConfigCard> {
  late final TextEditingController _controller;
  late String _selectedScheme;
  bool _saving = false;
  bool _testing = false;
  String? _feedbackText;
  String _feedbackType = 'success';

  @override
  void initState() {
    super.initState();
    final svc = NexusBackendsService.instance;
    _selectedScheme = svc.backendScheme;
    _controller = TextEditingController(text: svc.backendDomain);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _selectScheme(String scheme) async {
    if (_saving || _testing) return;
    final res = await NexusBackendsService.instance
        .setBackendScheme(scheme, currentRawDomain: _controller.text);
    setState(() {
      _selectedScheme = res['scheme'] ?? scheme;
      _controller.text = res['domain'] ?? _controller.text;
      _feedbackType = 'success';
      _feedbackText =
          'Protocolo ${_selectedScheme.toUpperCase()} salvo em cache.';
    });
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _feedbackText = null;
    });
    try {
      final res = await NexusBackendsService.instance
          .saveBackendDomain(_controller.text, scheme: _selectedScheme);
      _controller.text = res['domain'] ?? _controller.text;
      setState(() {
        _feedbackType = 'success';
        _feedbackText = 'Domínio salvo em cache: ${res['ajaxUrl']}';
      });
      widget.onSaved?.call(res['domain']!, res['ajaxUrl']!);
    } catch (e) {
      setState(() {
        _feedbackType = 'error';
        _feedbackText = e.toString().replaceFirst('FormatException: ', '');
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _test() async {
    setState(() {
      _testing = true;
      _feedbackText = null;
    });
    try {
      await NexusBackendsService.instance
          .saveBackendDomain(_controller.text, scheme: _selectedScheme);
      final res = await NexusBackendsService.instance.testBackendConnection();
      setState(() {
        _feedbackType = res['ok'] == true ? 'success' : 'warning';
        _feedbackText = (res['message'] ?? '').toString();
      });
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final svc = NexusBackendsService.instance;
    final preview = NexusRouterConfig.resolveAjaxEndpointFromDomain(
      _controller.text,
      preferredScheme: _selectedScheme,
    );
    Color fbColor = NexusTheme.neonEmerald;
    if (_feedbackType == 'warning') fbColor = NexusTheme.amber400;
    if (_feedbackType == 'error') fbColor = NexusTheme.neonRose;

    return Container(
      padding: EdgeInsets.all(widget.compact ? 12 : 16),
      decoration: NexusTheme.neonCardDecoration(active: svc.hasCustomDomain),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.dns_rounded, color: NexusTheme.neonCyan, size: 19),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Servidor Backend PHP / Domínio em Cache',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900),
                ),
              ),
              NexusPillBadge(
                text: '${_selectedScheme.toUpperCase()} • ${svc.lastLatencyLabel}',
                color: svc.lastConnectedOk
                    ? NexusTheme.neonEmerald
                    : NexusTheme.neonCyan,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: ['http', 'https'].map((val) {
              final sel = _selectedScheme == val;
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: val == 'http' ? 8 : 0),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => _selectScheme(val),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: sel
                            ? NexusTheme.alpha(NexusTheme.neonCyan, 0.14)
                            : NexusTheme.slate950,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: sel ? NexusTheme.neonCyan : NexusTheme.slate700,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            sel
                                ? Icons.radio_button_checked_rounded
                                : Icons.radio_button_off_rounded,
                            size: 16,
                            color: sel
                                ? NexusTheme.neonCyan
                                : NexusTheme.slate400,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            val.toUpperCase(),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: sel ? NexusTheme.neonCyan : Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _controller,
            onChanged: (_) => setState(() {}),
            style: NexusTheme.monoStyle(fontSize: 12, color: Colors.white),
            decoration: const InputDecoration(
              labelText: 'Domínio ou IP do Servidor (ex: 192.168.12.9/servshop)',
              labelStyle: TextStyle(fontSize: 11, color: NexusTheme.slate400),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Endpoint AJAX: $preview',
            style: NexusTheme.monoStyle(fontSize: 10.5, color: NexusTheme.neonCyan),
          ),
          if (_feedbackText != null) ...[
            const SizedBox(height: 8),
            Text(_feedbackText!, style: TextStyle(fontSize: 11, color: fbColor)),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ElevatedButton.icon(
                onPressed: _saving || _testing ? null : _save,
                icon: const Icon(Icons.save_rounded, size: 15),
                label: Text(_saving ? 'Salvando...' : 'Salvar em Cache'),
              ),
              OutlinedButton.icon(
                onPressed: _saving || _testing ? null : _test,
                icon: const Icon(Icons.wifi_tethering_rounded,
                    size: 15, color: NexusTheme.neonCyan),
                label: Text(_testing ? 'Testando...' : 'Testar Conexão'),
              ),
              TextButton.icon(
                onPressed: () async {
                  final res =
                      await NexusBackendsService.instance.resetBackendDomain();
                  _controller.text = res['domain']!;
                  setState(() {
                    _selectedScheme = res['scheme']!;
                    _feedbackType = 'warning';
                    _feedbackText = 'Restaurado padrão Laragon (${res['domain']}).';
                  });
                },
                icon: const Icon(Icons.restart_alt_rounded,
                    size: 15, color: NexusTheme.slate400),
                label: const Text('Padrão',
                    style: TextStyle(color: NexusTheme.slate400)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

Future<void> showNexusBackendDomainDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: NexusTheme.bgDark,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: NexusTheme.alpha(NexusTheme.neonCyan, 0.5)),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Icon(Icons.public_rounded,
                    color: NexusTheme.neonCyan, size: 18),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Conexão & Servidor Backend (Cache)',
                    style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  icon: const Icon(Icons.close_rounded, color: NexusTheme.slate400),
                ),
              ],
            ),
            const NexusBackendDomainConfigCard(compact: true),
          ],
        ),
      ),
    ),
  );
}
