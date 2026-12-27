import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/nexus_contracts.dart';
import '../models/nexus_models.dart';
import 'backends_service.dart';
import 'entitlements_and_billing_service.dart';
import 'i18n_service.dart';

/// Serviço de Compliance Jurídico, LGPD/GDPR/CCPA, Ressalvas Fiscais IA,
/// Padrões de Assinatura Eletrônica e Motor de Upgrade Validado no Backend.
class NexusComplianceService extends ChangeNotifier {
  NexusComplianceService._();
  static final NexusComplianceService instance =
      NexusComplianceService._();

  static const String _prefTermsAccepted = 'nexus_compliance_terms_v2026';
  static const String _prefAiConsent = 'nexus_compliance_ai_consent_v1';

  bool _acceptedTerms = false;
  bool _acceptedAiAssistance = true;
  NexusServerUpgradeQuote? _lastQuote;
  bool _quotingUpgrade = false;

  bool get acceptedTerms => _acceptedTerms;
  bool get acceptedAiAssistance => _acceptedAiAssistance;
  NexusServerUpgradeQuote? get lastQuote => _lastQuote;
  bool get quotingUpgrade => _quotingUpgrade;

  static const String mandatoryFiscalAiDisclaimer =
      'Aviso Legal: Classificações de documentos, simulações tributárias e scores preditivos assistidos por IA '
      'têm caráter de apoio decisório e devem ser conferidos formalmente pelo contador ou tributarista '
      'nos sistemas oficiais (SEFAZ, Receita Federal / e-CAC, PGFN e PGDAS-D).';

  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _acceptedTerms = prefs.getBool(_prefTermsAccepted) ?? false;
      _acceptedAiAssistance = prefs.getBool(_prefAiConsent) ?? true;
    } catch (_) {}
    notifyListeners();
  }

  String get activePrivacyRegime =>
      NexusI18nService.instance.activeCountry.complianceStandard;

  String get activeSignatureStandard =>
      NexusI18nService.instance.activeCountry.eSignatureStandard;

  Future<void> recordConsent({
    required String usuarioId,
    required bool acceptTerms,
    required bool acceptAiAssistance,
  }) async {
    _acceptedTerms = acceptTerms;
    _acceptedAiAssistance = acceptAiAssistance;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefTermsAccepted, acceptTerms);
    await prefs.setBool(_prefAiConsent, acceptAiAssistance);
    notifyListeners();

    await NexusBackendsService.instance.executar(
      targetMethod: NexusBackendMethods.complianceRegistrar,
      arguments: {
        'usuario_id': usuarioId,
        'pais': NexusI18nService.instance.activeCountry.countryCode,
        'regime_privacidade': activePrivacyRegime,
        'aceite_ia_assistida': acceptAiAssistance ? 1 : 0,
      },
      queueIfOffline: true,
    );
  }

  /// Obtém cotação oficial validada no backend (Personalizável vs Padrão Global, Mensal vs Vitalício)
  /// Sem expor nomes internos de APIs, credenciais ou margens ao usuário final.
  Future<NexusServerUpgradeQuote?> fetchServerUpgradeQuote({
    required NexusBillingCycle cycle,
    required List<String> selectedFeatureKeys,
  }) async {
    _quotingUpgrade = true;
    notifyListeners();
    try {
      final res = await NexusBackendsService.instance.executar(
        targetMethod: NexusBackendMethods.upgradeCotarBackend,
        arguments: {
          'modalidade': cycle.code,
          'selected_features': selectedFeatureKeys,
        },
      );
      final payload = res['data'] is Map
          ? Map<String, dynamic>.from(res['data'] as Map)
          : res;
      if (res['sucesso'] == true && payload['valor_final_brl'] != null) {
        _lastQuote = NexusServerUpgradeQuote.fromJson(payload);
        return _lastQuote;
      }
      // Fallback coerente apenas para offline estrito (preço real sempre recalculado no checkout do servidor)
      final base = cycle == NexusBillingCycle.vitalicio ? 1047.0 : 147.0;
      _lastQuote = NexusServerUpgradeQuote(
        appVersao: '2026.1.0',
        modalidade: cycle.code,
        customizable: true,
        baseAppBrl: base,
        finalBrl: base +
            (selectedFeatureKeys.length *
                (cycle == NexusBillingCycle.vitalicio ? 350.0 : 49.0)),
        features: [
          NexusUpgradeFeatureOption(
            featureKey: 'ia_live',
            label: 'Atendimento Interativo por Voz e Contexto em Tempo Real',
            deltaBrl: cycle == NexusBillingCycle.vitalicio ? 1490.0 : 149.0,
            selected: selectedFeatureKeys.contains('ia_live'),
          ),
          NexusUpgradeFeatureOption(
            featureKey: 'voz_tts',
            label: 'Narração Executiva em Voz Alta Definição',
            deltaBrl: cycle == NexusBillingCycle.vitalicio ? 490.0 : 49.0,
            selected: selectedFeatureKeys.contains('voz_tts'),
          ),
          NexusUpgradeFeatureOption(
            featureKey: 'ia_geral',
            label: 'Motor IA Tributário Avançado & Pareceres',
            deltaBrl: cycle == NexusBillingCycle.vitalicio ? 840.0 : 84.0,
            selected: selectedFeatureKeys.contains('ia_geral'),
          ),
          NexusUpgradeFeatureOption(
            featureKey: 'mapas_geo',
            label: 'Geolocalização Fiscal por UF/Município e Rotas',
            deltaBrl: cycle == NexusBillingCycle.vitalicio ? 640.0 : 64.0,
            selected: selectedFeatureKeys.contains('mapas_geo'),
          ),
          NexusUpgradeFeatureOption(
            featureKey: 'mensageria',
            label: 'Régua Automática WhatsApp/SMS de Guias e Cobranças',
            deltaBrl: cycle == NexusBillingCycle.vitalicio ? 750.0 : 75.0,
            selected: selectedFeatureKeys.contains('mensageria'),
          ),
          NexusUpgradeFeatureOption(
            featureKey: 'ocr_visao',
            label: 'Leitura Inteligente OCR de NF-e, DARF, SPED & Certidões',
            deltaBrl: cycle == NexusBillingCycle.vitalicio ? 720.0 : 72.0,
            selected: selectedFeatureKeys.contains('ocr_visao'),
          ),
        ],
      );
      return _lastQuote;
    } finally {
      _quotingUpgrade = false;
      notifyListeners();
    }
  }

  /// Cria checkout MercadoPago validado no servidor para Upgrade Mensal ou Vitalício
  Future<Map<String, dynamic>> createUpgradeCheckout({
    required String usuarioId,
    required String email,
    required NexusBillingCycle cycle,
    required List<String> selectedFeatureKeys,
  }) async {
    final res = await NexusBackendsService.instance.executar(
      targetMethod: NexusBackendMethods.upgradeCheckoutCriar,
      arguments: {
        'usuario_id': usuarioId,
        'email': email,
        'modalidade': cycle.code,
        'selected_features': selectedFeatureKeys,
      },
    );
    final payload = res['data'] is Map
        ? Map<String, dynamic>.from(res['data'] as Map)
        : res;
    final status = (payload['status'] ?? res['status'] ?? 'AGUARDANDO_PAGAMENTO')
        .toString()
        .toUpperCase();
    if (res['sucesso'] == true &&
        (status == 'PAGO' || status == 'APPROVED')) {
      await NexusEntitlementsAndBillingService.instance.activatePaidPlanLocally(
        NexusPlanTier.custom,
        billingCycle: cycle,
        unlockLiveAi: payload['has_live_ai_upgrade'] == true ||
            selectedFeatureKeys.contains('ia_live'),
      );
    }
    return {
      ...res,
      ...payload,
      'status': status,
    };
  }

  // Métodos Administrativos Exclusivos do Dono WP-Admin
  Map<String, dynamic> _flattenPayload(Map<String, dynamic> res) {
    final inner = res['data'] is Map
        ? Map<String, dynamic>.from(res['data'] as Map)
        : const <String, dynamic>{};
    return {...res, ...inner};
  }

  Future<Map<String, dynamic>> fetchOwnerApiCatalog(String sessionToken) async {
    final res = await NexusBackendsService.instance.executar(
      targetMethod: NexusBackendMethods.ownerApiCatalogObter,
      arguments: {'session_token': sessionToken},
    );
    return _flattenPayload(res);
  }

  Future<Map<String, dynamic>> saveOwnerApiEntry({
    required String sessionToken,
    required String providerId,
    required bool activeInProject,
    required double baseCostBrl,
    required double profitMarginBrl,
    required Map<String, String> credValues,
  }) async {
    final res = await NexusBackendsService.instance.executar(
      targetMethod: NexusBackendMethods.ownerApiSalvar,
      arguments: {
        'session_token': sessionToken,
        'provider_id': providerId,
        'ativo_no_projeto': activeInProject ? 1 : 0,
        'base_cost_brl': baseCostBrl,
        'profit_margin_brl': profitMarginBrl,
        'cred_values': credValues,
      },
    );
    return _flattenPayload(res);
  }

  Future<Map<String, dynamic>> saveOwnerUpgradeSettings({
    required String sessionToken,
    required bool customizableUpgrade,
    required double baseMonthlyBrl,
    required double baseLifetimeBrl,
    required double baseProfitMarginBrl,
    String appVersion = '2026.1.0',
  }) async {
    final res = await NexusBackendsService.instance.executar(
      targetMethod: NexusBackendMethods.ownerUpgradeSettingsSalvar,
      arguments: {
        'session_token': sessionToken,
        'upgrade_personalizavel': customizableUpgrade ? 1 : 0,
        'base_app_mensal_brl': baseMonthlyBrl,
        'base_app_vitalicio_brl': baseLifetimeBrl,
        'margem_base_app_brl': baseProfitMarginBrl,
        'app_versao': appVersion,
      },
    );
    return _flattenPayload(res);
  }
}
