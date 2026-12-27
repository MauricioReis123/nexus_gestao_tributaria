import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/nexus_contracts.dart';
import '../models/nexus_models.dart';
import 'backends_service.dart';

/// Serviço de Planos Freemium / Trial vs. Pagos + Modo Prioritário WP Admin ("Testar como Dono do Aplicativo")
class NexusEntitlementsAndBillingService extends ChangeNotifier {
  NexusEntitlementsAndBillingService._();
  static final NexusEntitlementsAndBillingService instance =
      NexusEntitlementsAndBillingService._();

  static const String _prefOwnerTestKey = 'nexus_owner_test_mode_v1';
  static const String _prefPlanKey = 'nexus_plan_tier_v1';
  static const String _prefCycleKey = 'nexus_billing_cycle_v1';
  static const String _prefLiveUpgradeKey = 'nexus_live_ai_upgrade_v1';
  static const String _prefTrialStartKey = 'nexus_trial_start_iso_v1';
  static const String _prefSimCountKey = 'nexus_quota_sim_v1';
  static const String _prefAiCountKey = 'nexus_quota_ai_v1';
  static const String _prefOcrCountKey = 'nexus_quota_ocr_v1';
  static const String _prefPixCountKey = 'nexus_quota_pix_v1';
  static const String _prefLiveCountKey = 'nexus_quota_live_ai_v1';

  bool _initialized = false;
  bool _isWpAdminSession = false;
  NexusEntitlementState _state = const NexusEntitlementState();

  NexusEntitlementState get state => _state;
  bool get isWpAdminSession => _isWpAdminSession;
  bool get isOwnerTestActive => _isWpAdminSession && _state.ownerTestMode;

  Future<void> init({bool isWpAdmin = false}) async {
    if (isWpAdmin) _isWpAdminSession = true;
    if (_initialized) return;
    _initialized = true;

    try {
      final prefs = await SharedPreferences.getInstance();
      var trialStartStr = prefs.getString(_prefTrialStartKey);
      if (trialStartStr == null || trialStartStr.isEmpty) {
        trialStartStr = DateTime.now().toIso8601String();
        await prefs.setString(_prefTrialStartKey, trialStartStr);
      }
      final trialStart = DateTime.tryParse(trialStartStr) ?? DateTime.now();
      final trialEnd = trialStart.add(const Duration(days: 14));
      final planCode =
          prefs.getString(_prefPlanKey) ?? NexusPlanTier.trialPro.code;
      final tier = NexusPlanTier.values.firstWhere(
        (t) => t.code == planCode,
        orElse: () => NexusPlanTier.trialPro,
      );
      final cycleCode =
          prefs.getString(_prefCycleKey) ?? NexusBillingCycle.mensal.code;
      final cycle = NexusBillingCycle.values.firstWhere(
        (c) => c.code == cycleCode,
        orElse: () => NexusBillingCycle.mensal,
      );
      final ownerTest = prefs.getBool(_prefOwnerTestKey) ?? false;
      final hasLive = prefs.getBool(_prefLiveUpgradeKey) ?? false;

      _state = NexusEntitlementState(
        planTier: ownerTest ? NexusPlanTier.ownerUnlimited : tier,
        billingCycle: cycle,
        status: ownerTest ? 'OWNER_PRIORITY' : 'TRIAL',
        trialEndsAt: trialEnd,
        ownerTestMode: ownerTest,
        hasLiveAiUpgrade: hasLive,
        simulationsUsed: prefs.getInt(_prefSimCountKey) ?? 0,
        aiReportsUsed: prefs.getInt(_prefAiCountKey) ?? 0,
        ocrDocsUsed: prefs.getInt(_prefOcrCountKey) ?? 0,
        pixGuidesUsed: prefs.getInt(_prefPixCountKey) ?? 0,
        liveAiTurnsUsed: prefs.getInt(_prefLiveCountKey) ?? 0,
      );
    } catch (_) {}
    notifyListeners();
  }

  void setWpAdminAuthenticated(bool authenticated) {
    _isWpAdminSession = authenticated;
    notifyListeners();
  }

  /// Bifurcação explícita Free/Trial vs. Planos Pagos vs. Modo Dono WP Admin
  /// Inclui cota rigorosa para IA em Tempo Real / Modo Ao Vivo (estilo Gemini Live).
  Future<({bool allowed, String reason})> checkAndConsumeFeature(
    String featureKey, {
    bool consume = true,
  }) async {
    await init();

    // 1. PRIORIDADE MÁXIMA: Testar como Dono do Aplicativo (WP Admin)
    if (_isWpAdminSession && _state.ownerTestMode) {
      return (
        allowed: true,
        reason: 'Liberado pelo Modo Dono WP-Admin (acesso prioritário irrestrito).'
      );
    }

    final prefs = await SharedPreferences.getInstance();

    // 2. Cota estrita para API cara de IA em Tempo Real (Gemini Live)
    if (featureKey == 'ia_tempo_real_live') {
      if (_state.hasLiveAiUpgrade && _state.isUnlimited) {
        return (allowed: true, reason: 'Modo Ao Vivo liberado no seu Upgrade.');
      }
      final usedLive = _state.liveAiTurnsUsed;
      final limitLive = _state.liveAiTurnsLimit;
      if (usedLive >= limitLive) {
        return (
          allowed: false,
          reason:
              'Limite padrão do Modo Ao Vivo em Tempo Real atingido ($usedLive/$limitLive interações). Adicione o Modo Ao Vivo no Upgrade Mensal/Vitalício ou ative o Modo Dono.'
        );
      }
      if (consume) {
        await prefs.setInt(_prefLiveCountKey, usedLive + 1);
        _state = NexusEntitlementState(
          planTier: _state.planTier,
          billingCycle: _state.billingCycle,
          status: _state.status,
          trialEndsAt: _state.trialEndsAt,
          ownerTestMode: _state.ownerTestMode,
          hasLiveAiUpgrade: _state.hasLiveAiUpgrade,
          simulationsUsed: _state.simulationsUsed,
          aiReportsUsed: _state.aiReportsUsed,
          ocrDocsUsed: _state.ocrDocsUsed,
          pixGuidesUsed: _state.pixGuidesUsed,
          liveAiTurnsUsed: usedLive + 1,
        );
        notifyListeners();
      }
      return (
        allowed: true,
        reason: 'Modo Ao Vivo (${usedLive + (consume ? 1 : 0)}/$limitLive gratuitas).'
      );
    }

    // 3. Planos pagos ou Trial vigente
    if (_state.isUnlimited) {
      return (allowed: true, reason: 'Liberado (${_state.planTier.label}).');
    }

    // 4. Limites do plano Gratuito (após término do Trial ou downgrade)
    int used = 0;
    int limit = 3;
    String label = featureKey;
    String key = _prefSimCountKey;

    switch (featureKey) {
      case 'cenario_simular':
        used = _state.simulationsUsed;
        limit = _state.simulationsLimit;
        label = 'Simulações Tributárias';
        key = _prefSimCountKey;
        break;
      case 'relatorio_ia':
        used = _state.aiReportsUsed;
        limit = _state.aiReportsLimit;
        label = 'Relatórios / Pareceres IA';
        key = _prefAiCountKey;
        break;
      case 'ocr_documento':
        used = _state.ocrDocsUsed;
        limit = _state.ocrDocsLimit;
        label = 'Leitura OCR de Notas/Guias';
        key = _prefOcrCountKey;
        break;
      case 'cobranca_pix':
        used = _state.pixGuidesUsed;
        limit = _state.pixGuidesLimit;
        label = 'Guias e Cobranças Pix';
        key = _prefPixCountKey;
        break;
    }

    if (used >= limit) {
      return (
        allowed: false,
        reason:
            'Cota gratuita mensal de $label atingida ($used/$limit). Faça Upgrade Mensal/Vitalício ou ative o Modo Dono.'
      );
    }

    if (consume) {
      await prefs.setInt(key, used + 1);
      _state = NexusEntitlementState(
        planTier: _state.planTier,
        billingCycle: _state.billingCycle,
        status: _state.status,
        trialEndsAt: _state.trialEndsAt,
        ownerTestMode: _state.ownerTestMode,
        hasLiveAiUpgrade: _state.hasLiveAiUpgrade,
        simulationsUsed:
            featureKey == 'cenario_simular' ? used + 1 : _state.simulationsUsed,
        aiReportsUsed:
            featureKey == 'relatorio_ia' ? used + 1 : _state.aiReportsUsed,
        ocrDocsUsed:
            featureKey == 'ocr_documento' ? used + 1 : _state.ocrDocsUsed,
        pixGuidesUsed:
            featureKey == 'cobranca_pix' ? used + 1 : _state.pixGuidesUsed,
        liveAiTurnsUsed: _state.liveAiTurnsUsed,
      );
      notifyListeners();
    }
    return (allowed: true, reason: 'Liberado ($used/$limit cota gratuita).');
  }

  /// Alterna "Testar como Dono do Aplicativo" no cliente e sincroniza com PHP/RTDB
  Future<Map<String, dynamic>> toggleOwnerTestMode({
    required bool enabled,
    required String sessionToken,
    String usuarioId = 'usr_owner',
  }) async {
    await init();
    if (!_isWpAdminSession && sessionToken.isEmpty) {
      return {
        'sucesso': false,
        'message':
            'Autentique-se como Administrador WP Admin para ativar este modo.'
      };
    }
    _isWpAdminSession = true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefOwnerTestKey, enabled);

    _state = NexusEntitlementState(
      planTier: enabled ? NexusPlanTier.ownerUnlimited : NexusPlanTier.trialPro,
      billingCycle: _state.billingCycle,
      status: enabled ? 'OWNER_PRIORITY' : 'TRIAL',
      trialEndsAt: _state.trialEndsAt,
      ownerTestMode: enabled,
      hasLiveAiUpgrade: _state.hasLiveAiUpgrade,
      simulationsUsed: _state.simulationsUsed,
      aiReportsUsed: _state.aiReportsUsed,
      ocrDocsUsed: _state.ocrDocsUsed,
      pixGuidesUsed: _state.pixGuidesUsed,
      liveAiTurnsUsed: _state.liveAiTurnsUsed,
    );
    notifyListeners();

    return NexusBackendsService.instance.executar(
      targetMethod: NexusBackendMethods.ownerToggleTestMode,
      arguments: {
        'enabled': enabled ? 1 : 0,
        'session_token': sessionToken,
        'usuario_id': usuarioId,
      },
      queueIfOffline: true,
    );
  }

  Future<void> activatePaidPlanLocally(
    NexusPlanTier tier, {
    NexusBillingCycle billingCycle = NexusBillingCycle.mensal,
    bool unlockLiveAi = false,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefPlanKey, tier.code);
    await prefs.setString(_prefCycleKey, billingCycle.code);
    await prefs.setBool(_prefLiveUpgradeKey, unlockLiveAi);
    _state = NexusEntitlementState(
      planTier: tier,
      billingCycle: billingCycle,
      status: 'ATIVO',
      trialEndsAt: _state.trialEndsAt,
      ownerTestMode: _state.ownerTestMode,
      hasLiveAiUpgrade: unlockLiveAi,
      simulationsUsed: _state.simulationsUsed,
      aiReportsUsed: _state.aiReportsUsed,
      ocrDocsUsed: _state.ocrDocsUsed,
      pixGuidesUsed: _state.pixGuidesUsed,
      liveAiTurnsUsed: _state.liveAiTurnsUsed,
    );
    notifyListeners();
  }
}
