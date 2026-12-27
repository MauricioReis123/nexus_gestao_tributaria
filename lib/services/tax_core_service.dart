import 'package:flutter/foundation.dart';
import '../config/nexus_contracts.dart';
import '../models/nexus_models.dart';
import 'ai_tax_service.dart';
import 'backends_service.dart';
import 'entitlements_and_billing_service.dart';
import 'firebase_service.dart';
import 'mercadopago_service.dart';
import 'sql_service.dart';

/// Orquestrador Central dos 3 Eixos de Gestão Tributária Automática + Sincronia 1:1 PHP/RTDB
class NexusTaxCoreService extends ChangeNotifier {
  NexusTaxCoreService._();
  static final NexusTaxCoreService instance = NexusTaxCoreService._();

  bool _bootstrapped = false;
  NexusUserSession? _session;
  final List<TaxCompanyProfile> _companies = [];
  final List<TaxOpportunityItem> _opportunities = [];

  bool get bootstrapped => _bootstrapped;
  NexusUserSession? get session => _session;
  List<TaxCompanyProfile> get companies => List.unmodifiable(_companies);
  List<TaxOpportunityItem> get opportunities =>
      List.unmodifiable(_opportunities);

  Future<void> bootstrapAll() async {
    if (_bootstrapped) return;
    await NexusBackendsService.instance.init();
    await NexusSqlService.instance.database;
    await NexusEntitlementsAndBillingService.instance.init();
    await NexusVoiceEngine.instance.init();
    await NexusAiTaxService.instance.initPreferences();
    await NexusFirebaseService.instance.initialize(
      onNewOpportunity: (raw) {
        final item = TaxOpportunityItem.fromJson(raw);
        final exists = _opportunities.any(
          (o) =>
              (item.rtdbKey.isNotEmpty && o.rtdbKey == item.rtdbKey) ||
              (o.titulo == item.titulo &&
                  (o.valorEstimado - item.valorEstimado).abs() < 0.01),
        );
        if (!exists) {
          _opportunities.insert(0, item);
          notifyListeners();
        }
      },
    );
    await loadLocalState();
    _bootstrapped = true;
    notifyListeners();
  }

  Future<void> loadLocalState() async {
    final compRows = await NexusSqlService.instance.listCompanies();
    _companies
      ..clear()
      ..addAll(compRows.map(TaxCompanyProfile.fromJson));

    final oppRows = await NexusSqlService.instance.listOpportunities();
    _opportunities
      ..clear()
      ..addAll(oppRows.map(TaxOpportunityItem.fromJson));
    notifyListeners();
  }

  Future<Map<String, dynamic>> login({
    required String identifier,
    required String password,
  }) async {
    final res = await NexusBackendsService.instance.executar(
      targetMethod: NexusBackendMethods.authLogin,
      arguments: {'identifier': identifier, 'password': password},
    );

    if (res['sucesso'] == true) {
      _session = NexusUserSession.fromJson(res);
      NexusEntitlementsAndBillingService.instance
          .setWpAdminAuthenticated(_session!.isOwner);
      await NexusFirebaseService.instance.subscribeToRoleTopics(
        _session!.perfil,
        isOwner: _session!.isOwner,
      );
      if (_session!.ownerTestMode) {
        await NexusEntitlementsAndBillingService.instance
            .toggleOwnerTestMode(
          enabled: true,
          sessionToken: _session!.sessionToken,
          usuarioId: _session!.usuarioId,
        );
      }
      notifyListeners();
    }
    return res;
  }

  void setActiveSession(NexusUserSession? session) {
    _session = session;
    NexusEntitlementsAndBillingService.instance
        .setWpAdminAuthenticated(session?.isOwner ?? false);
    notifyListeners();
  }

  Future<void> logout() async {
    setActiveSession(null);
  }

  Future<Map<String, dynamic>> queryCpfOrCnpj(String doc) async {
    final remote = await NexusBackendsService.instance.executar(
      targetMethod: NexusBackendMethods.cnpjCpfConsultar,
      arguments: {
        'documento': doc,
        'usar_bureaus_credito':
            NexusAiTaxService.instance.creditBureausEnabled ? 1 : 0,
      },
    );
    if (remote['sucesso'] == true) {
      final inner = remote['data'] is Map
          ? Map<String, dynamic>.from(remote['data'] as Map)
          : const <String, dynamic>{};
      return {...remote, ...inner};
    }
    final clean = doc.replaceAll(RegExp(r'\D'), '');
    if (clean.length == 14) {
      return NexusBackendsService.instance.lookupCnpjDirectFallback(clean);
    }
    return remote;
  }

  Future<Map<String, dynamic>> signElectronicContract({
    int empresaId = 1,
    required String titulo,
    required String assinanteNome,
    required String assinanteDoc,
    double valorHonorarios = 0.0,
    double percentualExito = 20.0,
    String padraoLegal = 'ICP_BRASIL',
  }) async {
    final res = await NexusBackendsService.instance.executar(
      targetMethod: NexusBackendMethods.contratoAssinar,
      arguments: {
        'empresa_id': empresaId,
        'titulo': titulo,
        'assinante_nome': assinanteNome,
        'assinante_doc': assinanteDoc,
        'valor_honorarios': valorHonorarios,
        'percentual_exito': percentualExito,
        'padrao_legal': padraoLegal,
      },
      queueIfOffline: true,
    );
    await NexusSqlService.instance.saveContract({
      'empresa_id': empresaId,
      'titulo': titulo,
      'assinante_nome': assinanteNome,
      'assinante_doc': assinanteDoc,
      'valor_honorarios': valorHonorarios,
      'percentual_exito': percentualExito,
      'padrao_legal': padraoLegal,
      'assinatura_hash': (res['assinatura_hash'] ?? '').toString(),
      'status_assinatura': res['sucesso'] == true
          ? 'ASSINADO_ELETRONICAMENTE'
          : 'PENDENTE_SINCRONIZACAO',
    });
    return res;
  }

  Future<Map<String, dynamic>> registerCompensationOrGuarantee({
    int empresaId = 1,
    required String tipo,
    required String numeroProcesso,
    required String tributoOrigem,
    required String tributoDestino,
    required double valorCredito,
    double valorUtilizado = 0.0,
  }) async {
    final res = await NexusBackendsService.instance.executar(
      targetMethod: NexusBackendMethods.compensacaoRegistrar,
      arguments: {
        'empresa_id': empresaId,
        'tipo': tipo,
        'numero_processo': numeroProcesso,
        'tributo_origem': tributoOrigem,
        'tributo_destino': tributoDestino,
        'valor_credito': valorCredito,
        'valor_utilizado': valorUtilizado,
      },
      queueIfOffline: true,
    );
    final saldo =
        (valorCredito - valorUtilizado).clamp(0.0, double.infinity);
    await NexusSqlService.instance.saveCompensation({
      'empresa_id': empresaId,
      'tipo': tipo,
      'numero_processo': numeroProcesso,
      'tributo_origem': tributoOrigem,
      'tributo_destino': tributoDestino,
      'valor_credito': valorCredito,
      'valor_utilizado': valorUtilizado,
      'saldo_remanescente': saldo,
      'status': res['sucesso'] == true ? 'PROTOCOLADO' : 'EM_ANALISE',
    });
    return res;
  }

  Future<Map<String, dynamic>> registerReferral({
    required String indicadoNome,
    required String indicadoCnpj,
  }) async {
    final uid = _session?.usuarioId ?? 'usr_demo';
    final res = await NexusBackendsService.instance.executar(
      targetMethod: NexusBackendMethods.indicacaoRegistrar,
      arguments: {
        'indicador_uid': uid,
        'indicado_nome': indicadoNome,
        'indicado_cnpj': indicadoCnpj,
      },
      queueIfOffline: true,
    );
    await NexusSqlService.instance.saveReferral({
      'indicador_uid': uid,
      'indicado_nome': indicadoNome,
      'indicado_cnpj': indicadoCnpj,
      'codigo_convite': (res['codigo_convite'] ?? 'NEX-${DateTime.now().millisecondsSinceEpoch % 10000}').toString(),
      'status': res['sucesso'] == true ? 'QUALIFICADA' : 'PENDENTE',
    });
    return res;
  }

  Future<Map<String, dynamic>> syncBidirectionalWithPhp() async {
    await NexusBackendsService.instance.flushOfflineOutbox();
    final res = await NexusBackendsService.instance.executar(
      targetMethod: NexusBackendMethods.sincronizarHandlerPhp,
      arguments: {'usuario_id': _session?.usuarioId ?? 'usr_demo'},
    );
    if (res['sucesso'] == true) {
      if (res['empresas'] is List) {
        final list = (res['empresas'] as List).whereType<Map>().toList();
        _companies.clear();
        for (final raw in list) {
          final map = Map<String, dynamic>.from(raw);
          await NexusSqlService.instance.upsertCompany(map);
          _companies.add(TaxCompanyProfile.fromJson(map));
        }
      }
      if (res['oportunidades'] is List) {
        final list = (res['oportunidades'] as List).whereType<Map>().toList();
        _opportunities.clear();
        for (final raw in list) {
          final map = Map<String, dynamic>.from(raw);
          await NexusSqlService.instance.saveOpportunity(map);
          _opportunities.add(TaxOpportunityItem.fromJson(map));
        }
      }
      if (res['cenarios'] is List) {
        for (final raw in (res['cenarios'] as List).whereType<Map>()) {
          await NexusSqlService.instance
              .saveScenario(Map<String, dynamic>.from(raw));
        }
      }
      final rawCharges = res['cobrancas_pix'] ?? res['cobrancas'];
      if (rawCharges is List) {
        for (final raw in rawCharges.whereType<Map>()) {
          await NexusSqlService.instance
              .savePixCharge(Map<String, dynamic>.from(raw));
        }
      }
      if (res['tributos'] is List) {
        for (final raw in (res['tributos'] as List).whereType<Map>()) {
          await NexusSqlService.instance
              .saveTaxCalculation(Map<String, dynamic>.from(raw));
        }
      }
      if (res['obrigacoes'] is List) {
        for (final raw in (res['obrigacoes'] as List).whereType<Map>()) {
          await NexusSqlService.instance
              .saveObligation(Map<String, dynamic>.from(raw));
        }
      }
      if (res['riscos'] is List) {
        for (final raw in (res['riscos'] as List).whereType<Map>()) {
          await NexusSqlService.instance
              .savePredictiveRisk(Map<String, dynamic>.from(raw));
        }
      }
      if (res['notificacoes'] is List) {
        for (final raw in (res['notificacoes'] as List).whereType<Map>()) {
          await NexusSqlService.instance
              .saveNotification(Map<String, dynamic>.from(raw));
        }
      }
      notifyListeners();
    }
    return res;
  }

  /// Fila Prioritária Diária unificando os 3 eixos tributários
  List<Map<String, dynamic>> buildDailyPriorityQueue() {
    return [
      {
        'axis': TaxPracticeAxis.recurringObligations.label,
        'title': 'Conferir guias DAS / DARF / SPED próximas do vencimento',
        'urgency': 'CRITICA',
        'action_route': 'tax_obligations',
      },
      {
        'axis': TaxPracticeAxis.planningFraming.label,
        'title': 'Simular enquadramento Simples Nacional vs Presumido vs Real',
        'urgency': 'ALTA',
        'action_route': 'scenario_studio',
      },
      {
        'axis': TaxPracticeAxis.revisionRecovery.label,
        'title': 'Executar varredura de créditos PIS/COFINS e PER/DCOMP',
        'urgency': 'ALTA',
        'action_route': 'recovery_pipeline',
      },
    ];
  }

  /// Helper direto para checkout Pix rápido usando CNPJ da empresa ativa se disponível
  Future<Map<String, dynamic>> quickPixCharge({
    required double amount,
    required String description,
  }) {
    final activeComp = _companies.isNotEmpty ? _companies.first : null;
    final cleanDoc =
        (activeComp?.cnpj ?? '').replaceAll(RegExp(r'\D'), '');
    return NexusMercadoPagoService.instance.generatePixCharge(
      empresaId: activeComp?.id ?? 1,
      valor: amount,
      cpfCnpj: cleanDoc.isNotEmpty ? cleanDoc : '00000000000191',
      email: _session?.email.isNotEmpty == true
          ? _session!.email
          : (activeComp?.email.isNotEmpty == true
              ? activeComp!.email
              : 'financeiro@nexustributario.com.br'),
      descricao: description,
    );
  }
}
