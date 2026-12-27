import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../config/nexus_theme.dart';
import '../models/nexus_models.dart';
import '../services/ai_tax_service.dart';
import '../services/auth_service.dart';
import '../services/compilance_service.dart';
import '../services/entitlements_and_billing_service.dart';
import '../services/help_service.dart';
import '../services/i18n_service.dart';
import '../services/inteligence_marketing_service.dart';
import '../services/mercadopago_service.dart';
import 'music_accessibility_panels.dart';

/// Tela de Planos Freemium / Trial vs. Pagos + Upgrade Mensal/Vitalício Validado no Servidor
/// + Painel Prioritário WP Admin ("Testar como Dono do Aplicativo", Catálogo Completo de APIs, Credenciais, Margens e Contratos)
class NexusPlansAndOwnerScreen extends StatefulWidget {
  const NexusPlansAndOwnerScreen({super.key});

  @override
  State<NexusPlansAndOwnerScreen> createState() =>
      _NexusPlansAndOwnerScreenState();
}

class _NexusPlansAndOwnerScreenState extends State<NexusPlansAndOwnerScreen> {
  bool _processingPayment = false;
  String? _paymentStatusMsg;
  String _selectedHelpAi = 'gemini';
  int _selectedScanInterval = 30;

  // Motor de Upgrade Mensal / Vitalício Validado no Backend
  NexusBillingCycle _upgradeCycle = NexusBillingCycle.mensal;
  final Set<String> _selectedUpgradeFeatures = {'ia_live', 'ia_geral'};
  NexusServerUpgradeQuote? _serverQuote;

  // Painel Completo do Dono WP-Admin (Catálogo APIs, Preços & Contratos)
  bool _loadingCatalog = false;
  bool _savingOwnerConfig = false;
  String? _ownerStatusMsg;
  List<NexusOwnerApiEntry> _apiCatalog = const [];
  List<Map<String, dynamic>> _upgradeContracts = const [];
  bool _ownerCustomizableUpgrade = true;
  final _appVersionCtrl = TextEditingController(text: '2026.1.0');
  final _baseMonthlyCtrl = TextEditingController(text: '97.00');
  final _baseLifetimeCtrl = TextEditingController(text: '997.00');
  final _baseMarginCtrl = TextEditingController(text: '50.00');

  @override
  void initState() {
    super.initState();
    _selectedHelpAi = NexusHelpService.instance.configuredAiProvider;
    _selectedScanInterval = NexusAiTaxService.instance.scannerIntervalMinutes;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshServerQuote();
      _loadOwnerCatalogIfAllowed();
    });
  }

  @override
  void dispose() {
    _appVersionCtrl.dispose();
    _baseMonthlyCtrl.dispose();
    _baseLifetimeCtrl.dispose();
    _baseMarginCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshServerQuote() async {
    final q = await NexusComplianceService.instance.fetchServerUpgradeQuote(
      cycle: _upgradeCycle,
      selectedFeatureKeys: _selectedUpgradeFeatures.toList(),
    );
    if (!mounted) return;
    setState(() => _serverQuote = q);
  }

  Future<void> _loadOwnerCatalogIfAllowed() async {
    final entSvc = NexusEntitlementsAndBillingService.instance;
    final session = NexusAuthService.instance.currentSession;
    if (!entSvc.isWpAdminSession && !(session?.isOwner ?? false)) return;

    setState(() => _loadingCatalog = true);
    try {
      final res = await NexusComplianceService.instance
          .fetchOwnerApiCatalog(session?.sessionToken ?? '');
      if (!mounted) return;
      if (res['sucesso'] == true) {
        _applyOwnerCatalogResponse(res);
      }
    } finally {
      if (mounted) setState(() => _loadingCatalog = false);
    }
  }

  void _applyOwnerCatalogResponse(Map<String, dynamic> res) {
    final rawApis = res['apis'] as List? ?? const [];
    final apis = rawApis
        .whereType<Map>()
        .map((e) => NexusOwnerApiEntry.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final pricing = res['pricing_config'] is Map
        ? Map<String, dynamic>.from(res['pricing_config'] as Map)
        : const <String, dynamic>{};
    final contracts = (res['contratos'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    setState(() {
      _apiCatalog = apis;
      _upgradeContracts = contracts;
      if (pricing.isNotEmpty) {
        _ownerCustomizableUpgrade = pricing['upgrade_personalizavel'] == 1 ||
            pricing['upgrade_personalizavel'] == true;
        _appVersionCtrl.text =
            (pricing['app_versao'] ?? '2026.1.0').toString();
        _baseMonthlyCtrl.text =
            ((pricing['base_app_mensal_brl'] as num?)?.toDouble() ?? 97.0)
                .toStringAsFixed(2);
        _baseLifetimeCtrl.text =
            ((pricing['base_app_vitalicio_brl'] as num?)?.toDouble() ?? 997.0)
                .toStringAsFixed(2);
        _baseMarginCtrl.text =
            ((pricing['margem_base_app_brl'] as num?)?.toDouble() ?? 50.0)
                .toStringAsFixed(2);
      }
    });
  }

  Future<void> _saveOwnerUpgradeSettings() async {
    final session = NexusAuthService.instance.currentSession;
    setState(() {
      _savingOwnerConfig = true;
      _ownerStatusMsg = null;
    });
    try {
      final res = await NexusComplianceService.instance.saveOwnerUpgradeSettings(
        sessionToken: session?.sessionToken ?? '',
        customizableUpgrade: _ownerCustomizableUpgrade,
        baseMonthlyBrl:
            double.tryParse(_baseMonthlyCtrl.text.replaceAll(',', '.')) ?? 97.0,
        baseLifetimeBrl:
            double.tryParse(_baseLifetimeCtrl.text.replaceAll(',', '.')) ??
                997.0,
        baseProfitMarginBrl:
            double.tryParse(_baseMarginCtrl.text.replaceAll(',', '.')) ?? 50.0,
        appVersion: _appVersionCtrl.text.trim().isEmpty
            ? '2026.1.0'
            : _appVersionCtrl.text.trim(),
      );
      if (!mounted) return;
      if (res['sucesso'] == true) {
        _applyOwnerCatalogResponse(res);
        setState(() {
          _ownerStatusMsg =
              'Regras de Upgrade (${_ownerCustomizableUpgrade ? 'Personalizável' : 'Padrão Global Único'}) e margens salvas no servidor!';
        });
        await _refreshServerQuote();
      } else {
        setState(() {
          _ownerStatusMsg =
              (res['message'] ?? 'Falha ao salvar parâmetros no servidor.')
                  .toString();
        });
      }
    } finally {
      if (mounted) setState(() => _savingOwnerConfig = false);
    }
  }

  Future<void> _openEditApiDialog(NexusOwnerApiEntry api) async {
    final costCtrl =
        TextEditingController(text: api.baseCostBrl.toStringAsFixed(2));
    final marginCtrl =
        TextEditingController(text: api.profitMarginBrl.toStringAsFixed(2));
    bool activeInProject = api.activeInProject;
    final credCtrls = <String, TextEditingController>{
      for (final f in api.credFields)
        f: TextEditingController(text: api.credValues[f] ?? ''),
    };

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: NexusTheme.slate950,
          title: Text(
            api.nome,
            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                NexusPillBadge(
                  text:
                      '${api.categoria.toUpperCase()} · ${api.isPaid ? 'API PAGA' : 'OPÇÃO GRATUITA'}',
                  color: api.isPaid ? NexusTheme.amber400 : NexusTheme.neonEmerald,
                ),
                const SizedBox(height: 10),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeColor: NexusTheme.neonEmerald,
                  value: activeInProject,
                  title: const Text(
                    'Ativar como API principal desta categoria',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                  onChanged: (v) => setDialogState(() => activeInProject = v),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: costCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'Custo Base API (R\$)',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: marginCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'Margem Lucro (R\$)',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text(
                  'Credenciais da API (Armazenamento seguro em PHP):',
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: NexusTheme.neonCyan),
                ),
                const SizedBox(height: 6),
                ...credCtrls.entries.map(
                  (e) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: TextField(
                      controller: e.value,
                      obscureText: e.key.contains('secret') ||
                          e.key.contains('key') ||
                          e.key.contains('token') ||
                          e.key.contains('password'),
                      decoration: InputDecoration(
                        labelText: e.key.toUpperCase(),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('SALVAR NO SERVIDOR'),
            ),
          ],
        ),
      ),
    );

    if (saved == true && mounted) {
      final session = NexusAuthService.instance.currentSession;
      final credsMap = {
        for (final entry in credCtrls.entries) entry.key: entry.value.text.trim()
      };
      final res = await NexusComplianceService.instance.saveOwnerApiEntry(
        sessionToken: session?.sessionToken ?? '',
        providerId: api.providerId,
        activeInProject: activeInProject,
        baseCostBrl:
            double.tryParse(costCtrl.text.replaceAll(',', '.')) ??
                api.baseCostBrl,
        profitMarginBrl:
            double.tryParse(marginCtrl.text.replaceAll(',', '.')) ??
                api.profitMarginBrl,
        credValues: credsMap,
      );
      if (mounted) {
        if (res['sucesso'] == true) {
          _applyOwnerCatalogResponse(res);
          setState(() {
            _ownerStatusMsg =
                'API ${api.nome} atualizada com sucesso no backend PHP.';
          });
          await _refreshServerQuote();
        } else {
          setState(() {
            _ownerStatusMsg =
                (res['message'] ?? 'Erro ao salvar API.').toString();
          });
        }
      }
    }

    costCtrl.dispose();
    marginCtrl.dispose();
    for (final c in credCtrls.values) {
      c.dispose();
    }
  }

  Future<void> _checkoutValidatedUpgrade() async {
    setState(() {
      _processingPayment = true;
      _paymentStatusMsg = null;
    });
    try {
      final session = NexusAuthService.instance.currentSession;
      final res = await NexusComplianceService.instance.createUpgradeCheckout(
        usuarioId: session?.usuarioId ?? 'usr_demo',
        email: session?.email.isNotEmpty == true
            ? session!.email
            : 'cliente@nexustributario.com.br',
        cycle: _upgradeCycle,
        selectedFeatureKeys: _selectedUpgradeFeatures.toList(),
      );
      final link = (res['init_point'] ?? '').toString();
      if (link.isNotEmpty) {
        final uri = Uri.tryParse(link);
        if (uri != null) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        }
      }
      if (!mounted) return;
      final valFinal = (res['valor_final_brl'] as num?)?.toDouble() ??
          (_serverQuote?.finalBrl ?? 0.0);
      final ref = (res['referencia'] ?? '').toString();
      final status = (res['status'] ?? 'AGUARDANDO_PAGAMENTO').toString();
      setState(() {
        _paymentStatusMsg = link.isNotEmpty
            ? 'Upgrade ${_upgradeCycle.label} (${NexusI18nService.instance.formatMoneyFromBrl(valFinal)}) gerado ($ref · $status). Conclua no Checkout MercadoPago.'
            : (res['message'] ??
                    'Checkout ${_upgradeCycle.label} ($ref) criado — configure o Access Token MercadoPago para link externo.')
                .toString();
      });
      await _loadOwnerCatalogIfAllowed();
    } finally {
      if (mounted) setState(() => _processingPayment = false);
    }
  }

  Future<void> _subscribePlan(NexusPlanTier tier, double priceBrl) async {
    setState(() {
      _processingPayment = true;
      _paymentStatusMsg = null;
    });
    try {
      final session = NexusAuthService.instance.currentSession;
      final res = await NexusMercadoPagoService.instance.generateCheckoutLink(
        titulo: 'Assinatura ${tier.label} - Nexus Tributário',
        valor: priceBrl,
        emailComprador: session?.email.isNotEmpty == true
            ? session!.email
            : 'cliente@nexustributario.com.br',
        targetPlanUpgrade: tier,
      );
      final link = (res['init_point'] ?? '').toString();
      if (link.isNotEmpty) {
        final uri = Uri.tryParse(link);
        if (uri != null) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        }
      }
      final ref = (res['referencia'] ?? '').toString();
      setState(() {
        _paymentStatusMsg = link.isNotEmpty
            ? 'Checkout ${tier.label} ($ref) aberto no MercadoPago. O plano será liberado após confirmação do pagamento.'
            : (res['message'] ??
                    'Solicitação ${tier.label} registrada ($ref). Configure o Access Token MercadoPago no painel do dono.')
                .toString();
      });
    } finally {
      if (mounted) setState(() => _processingPayment = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        NexusEntitlementsAndBillingService.instance,
        NexusHelpService.instance,
        NexusAiTaxService.instance,
        NexusI18nService.instance,
        NexusComplianceService.instance,
      ]),
      builder: (context, _) {
        final entSvc = NexusEntitlementsAndBillingService.instance;
        final ent = entSvc.state;
        final session = NexusAuthService.instance.currentSession;
        final i18n = NexusI18nService.instance;
        final help = NexusHelpService.instance;
        final quote = _serverQuote ?? NexusComplianceService.instance.lastQuote;
        final isOwnerView =
            entSvc.isWpAdminSession || (session?.isOwner ?? false);

        return Scaffold(
          backgroundColor: NexusTheme.bgDark,
          appBar: AppBar(
            title: const Text(
              'Planos, Upgrades & Modo Dono',
              style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.all(14),
            children: [
              // Card Status Plano Atual + Consumo de Cotas
              Container(
                padding: const EdgeInsets.all(16),
                decoration: NexusTheme.neonCardDecoration(
                  active: ent.isUnlimited,
                  accent: ent.ownerTestMode
                      ? NexusTheme.neonEmerald
                      : NexusTheme.neonCyan,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          ent.ownerTestMode
                              ? Icons.verified_user_rounded
                              : Icons.workspace_premium_rounded,
                          color: ent.ownerTestMode
                              ? NexusTheme.neonEmerald
                              : NexusTheme.neonCyan,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${ent.planTier.label} (${ent.billingCycle.label})',
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        NexusPillBadge(
                          text: ent.status,
                          color: ent.isUnlimited
                              ? NexusTheme.neonEmerald
                              : NexusTheme.amber400,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _quotaRow('Simulações Tributárias', ent.simulationsUsed,
                        ent.simulationsLimit, ent.isUnlimited),
                    _quotaRow('Relatórios / Preditivos IA', ent.aiReportsUsed,
                        ent.aiReportsLimit, ent.isUnlimited),
                    _quotaRow('Leituras OCR Fiscais', ent.ocrDocsUsed,
                        ent.ocrDocsLimit, ent.isUnlimited),
                    _quotaRow('Guias / Cobranças Pix', ent.pixGuidesUsed,
                        ent.pixGuidesLimit, ent.isUnlimited),
                    _quotaRow(
                        'Modo Ao Vivo (IA Tempo Real)',
                        ent.liveAiTurnsUsed,
                        ent.liveAiTurnsLimit,
                        ent.isLiveAiUnlimited),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // MOTOR DE UPGRADE VALIDADO NO BACKEND (MENSAL / VITALÍCIO — PERSONALIZÁVEL VS PADRÃO GLOBAL)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: NexusTheme.neonCardDecoration(
                  active: true,
                  accent: NexusTheme.neonCyan,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.tune_rounded,
                            color: NexusTheme.neonCyan),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            quote?.customizable == false
                                ? 'Upgrade Completo Global (Servidor)'
                                : 'Upgrade Personalizável por Recursos',
                            style: const TextStyle(
                                fontSize: 15, fontWeight: FontWeight.w900),
                          ),
                        ),
                        if (NexusComplianceService.instance.quotingUpgrade)
                          const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      quote?.customizable == false
                          ? 'Pacote único oficial configurado pelo servidor. Escolha apenas entre assinatura Mensal ou Licença Vitalícia.'
                          : 'Marque os recursos avançados desejados e alterne entre Mensal ou Vitalício. Os valores finais são validados em tempo real no backend.',
                      style: const TextStyle(
                          fontSize: 11, color: NexusTheme.slate400),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: ChoiceChip(
                            label: const Center(child: Text('Mensal')),
                            selected:
                                _upgradeCycle == NexusBillingCycle.mensal,
                            selectedColor:
                                NexusTheme.alpha(NexusTheme.neonCyan, 0.25),
                            onSelected: (_) {
                              setState(() =>
                                  _upgradeCycle = NexusBillingCycle.mensal);
                              _refreshServerQuote();
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ChoiceChip(
                            label: const Center(child: Text('Vitalício')),
                            selected:
                                _upgradeCycle == NexusBillingCycle.vitalicio,
                            selectedColor:
                                NexusTheme.alpha(NexusTheme.neonEmerald, 0.25),
                            onSelected: (_) {
                              setState(() =>
                                  _upgradeCycle = NexusBillingCycle.vitalicio);
                              _refreshServerQuote();
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (quote != null) ...[
                      ...quote.features.map((feat) {
                        if (!quote.customizable) {
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 5),
                            child: Row(
                              children: [
                                const Icon(Icons.verified_rounded,
                                    size: 14, color: NexusTheme.neonEmerald),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    feat.label,
                                    style: const TextStyle(
                                        fontSize: 11.5,
                                        color: NexusTheme.slate300),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }
                        final checked =
                            _selectedUpgradeFeatures.contains(feat.featureKey);
                        return CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          activeColor: NexusTheme.neonCyan,
                          value: checked,
                          title: Text(
                            feat.label,
                            style: const TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            '+ ${i18n.formatMoneyFromBrl(feat.deltaBrl)}',
                            style: const TextStyle(
                                fontSize: 10.5, color: NexusTheme.neonEmerald),
                          ),
                          onChanged: (v) {
                            setState(() {
                              if (v == true) {
                                _selectedUpgradeFeatures.add(feat.featureKey);
                              } else {
                                _selectedUpgradeFeatures
                                    .remove(feat.featureKey);
                              }
                            });
                            _refreshServerQuote();
                          },
                        );
                      }),
                      const Divider(color: NexusTheme.slate800),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Total Validado (${_upgradeCycle.label}):',
                            style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: NexusTheme.slate300),
                          ),
                          Text(
                            i18n.formatMoneyFromBrl(quote.finalBrl),
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              color: NexusTheme.neonEmerald,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: _processingPayment
                              ? null
                              : _checkoutValidatedUpgrade,
                          icon: const Icon(Icons.lock_open_rounded, size: 17),
                          label: Text(_processingPayment
                              ? 'VALIDANDO NO SERVIDOR...'
                              : 'CONTRATAR UPGRADE ${_upgradeCycle.label.toUpperCase()}'),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // PAINEL EXCLUSIVO DONO WP-ADMIN ("Testar como Dono do Aplicativo" + APIs + Margens + Contratos)
              if (isOwnerView) ...[
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: NexusTheme.neonCardDecoration(
                    active: ent.ownerTestMode,
                    accent: NexusTheme.neonEmerald,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.admin_panel_settings_rounded,
                              color: NexusTheme.neonEmerald),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'CONTROLE PRIORITÁRIO WP-ADMIN',
                              style: TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 13,
                                color: NexusTheme.neonEmerald,
                              ),
                            ),
                          ),
                          NexusPillBadge(
                            text: ent.ownerTestMode ? 'ILIMITADO' : 'PADRÃO',
                            color: ent.ownerTestMode
                                ? NexusTheme.neonEmerald
                                : NexusTheme.amber400,
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        activeColor: NexusTheme.neonEmerald,
                        value: ent.ownerTestMode,
                        title: const Text(
                          'Testar como Dono do Aplicativo',
                          style: TextStyle(
                              fontWeight: FontWeight.w800, fontSize: 14),
                        ),
                        subtitle: const Text(
                          'Libera instantaneamente todas as funções pagas (inclusive Modo Ao Vivo), remove limites de Trial/cotas e sincroniza prioridade global com PHP e RTDB.',
                          style:
                              TextStyle(fontSize: 11, color: NexusTheme.slate400),
                        ),
                        onChanged: (val) async {
                          await entSvc.toggleOwnerTestMode(
                            enabled: val,
                            sessionToken: session?.sessionToken ?? '',
                            usuarioId: session?.usuarioId ?? 'usr_owner',
                          );
                        },
                      ),
                      const Divider(color: NexusTheme.slate800),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        activeColor: NexusTheme.neonCyan,
                        value: help.enabledByAdmin,
                        title: const Text(
                          'Ativar Agente de Ajuda & Autoexecução',
                          style: TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w700),
                        ),
                        onChanged: (val) {
                          help.updateAdminHelpConfig(
                            enabled: val,
                            aiProvider: _selectedHelpAi,
                            allowPaidAi: help.allowPaidAiByAdmin,
                            sessionToken: session?.sessionToken ?? '',
                          );
                        },
                      ),
                      Row(
                        children: [
                          const Expanded(
                            child: Text('IA da Ajuda & Scanner:',
                                style: TextStyle(fontSize: 12)),
                          ),
                          DropdownButton<String>(
                            value: _selectedHelpAi,
                            dropdownColor: NexusTheme.bgCard,
                            items: const [
                              DropdownMenuItem(
                                  value: 'gemini',
                                  child: Text('Gemini Flash (Gratuito/Padrão)')),
                              DropdownMenuItem(
                                  value: 'openai',
                                  child: Text('OpenAI GPT-4o (Pago)')),
                              DropdownMenuItem(
                                  value: 'deepseek',
                                  child: Text('DeepSeek Reasoner')),
                            ],
                            onChanged: (v) {
                              if (v == null) return;
                              setState(() => _selectedHelpAi = v);
                              help.updateAdminHelpConfig(
                                enabled: help.enabledByAdmin,
                                aiProvider: v,
                                allowPaidAi: v == 'openai',
                                sessionToken: session?.sessionToken ?? '',
                              );
                            },
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          const Expanded(
                            child: Text('Periodicidade do Scanner:',
                                style: TextStyle(fontSize: 12)),
                          ),
                          DropdownButton<int>(
                            value: _selectedScanInterval,
                            dropdownColor: NexusTheme.bgCard,
                            items: const [
                              DropdownMenuItem(
                                  value: 15, child: Text('15 min')),
                              DropdownMenuItem(
                                  value: 30, child: Text('30 min')),
                              DropdownMenuItem(
                                  value: 60, child: Text('1 hora')),
                              DropdownMenuItem(
                                  value: 360, child: Text('6 horas')),
                            ],
                            onChanged: (m) {
                              if (m == null) return;
                              setState(() => _selectedScanInterval = m);
                              NexusAiTaxService.instance
                                  .startPeriodicOpportunityScanner(
                                intervalMinutes: m,
                                aiProvider: _selectedHelpAi,
                              );
                            },
                          ),
                        ],
                      ),
                      const Divider(color: NexusTheme.slate800),
                      const Text(
                        'PRECIFICAÇÃO DO APP, MODELO DE UPGRADE & MARGENS (SERVIDOR)',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 11.5,
                          color: NexusTheme.neonCyan,
                        ),
                      ),
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        activeColor: NexusTheme.neonEmerald,
                        value: _ownerCustomizableUpgrade,
                        title: const Text(
                          'Permitir Upgrade Personalizável',
                          style: TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w800),
                        ),
                        subtitle: const Text(
                          'Desmarcado = Modo Padrão Global Único (usuário não escolhe recursos, paga o pacote fechado do dono).',
                          style: TextStyle(
                              fontSize: 10.5, color: NexusTheme.slate400),
                        ),
                        onChanged: (v) => setState(
                            () => _ownerCustomizableUpgrade = v ?? true),
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _appVersionCtrl,
                              decoration: const InputDecoration(
                                  labelText: 'Versão Atual'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _baseMonthlyCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              decoration: const InputDecoration(
                                  labelText: 'Base Mensal R\$'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _baseLifetimeCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              decoration: const InputDecoration(
                                  labelText: 'Base Vitalício R\$'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _baseMarginCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              decoration: const InputDecoration(
                                  labelText: 'Margem Base R\$'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: _savingOwnerConfig
                              ? null
                              : _saveOwnerUpgradeSettings,
                          icon: const Icon(Icons.save_rounded, size: 16),
                          label: Text(_savingOwnerConfig
                              ? 'SALVANDO NO SERVIDOR...'
                              : 'SALVAR PREÇOS & MODELO DE UPGRADE'),
                        ),
                      ),
                      if (_ownerStatusMsg != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          _ownerStatusMsg!,
                          style: const TextStyle(
                              fontSize: 11, color: NexusTheme.neonEmerald),
                        ),
                      ],
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: () {
                            NexusMultichannelMarketingSheet.show(
                              context,
                              initialTitle:
                                  'Nexus - Gestão Tributária Automática',
                              initialDescription:
                                  'Automação fiscal completa com IA preditiva, Studio de Cenários e cobrança Pix integrada.',
                              initialSegment: MarketingSegment.institutional,
                              sourceOwner: 'app_owner',
                            );
                          },
                          icon: const Icon(Icons.campaign_rounded, size: 16),
                          label: const Text(
                            'DIVULGAÇÃO INSTITUCIONAL & TAXAS DE CANAIS',
                            style: TextStyle(fontSize: 11.5),
                          ),
                        ),
                      ),
                      const Divider(color: NexusTheme.slate800),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'CATÁLOGO DE APIS (PAGAS & GRATUITAS)',
                            style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 11.5,
                              color: NexusTheme.neonCyan,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Recarregar catálogo do servidor PHP',
                            onPressed: _loadOwnerCatalogIfAllowed,
                            icon: const Icon(Icons.refresh_rounded,
                                size: 18, color: NexusTheme.neonCyan),
                          ),
                        ],
                      ),
                      if (_loadingCatalog)
                        const Padding(
                          padding: EdgeInsets.all(12),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else
                        ..._buildGroupedApiCatalogTiles(),
                      if (_upgradeContracts.isNotEmpty) ...[
                        const Divider(color: NexusTheme.slate800),
                        const Text(
                          'AUDITORIA DE UPGRADES CONTRATADOS',
                          style: TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 11.5,
                            color: NexusTheme.amber400,
                          ),
                        ),
                        const SizedBox(height: 6),
                        ..._upgradeContracts.take(10).map((c) {
                          final total =
                              (c['valor_final_brl'] as num?)?.toDouble() ?? 0.0;
                          final lucro =
                              (c['lucro_total'] as num?)?.toDouble() ?? 0.0;
                          final custo =
                              (c['custo_base_total'] as num?)?.toDouble() ??
                                  0.0;
                          List<dynamic> pubRes = const [];
                          try {
                            final raw = (c['recursos_json'] ?? '[]').toString();
                            final dec = jsonDecode(raw);
                            if (dec is List) pubRes = dec;
                          } catch (_) {}
                          return Container(
                            margin: const EdgeInsets.only(bottom: 6),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: NexusTheme.slate950,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: NexusTheme.slate800),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      '${c['usuario_id']} · ${c['modalidade']} (${c['tipo_upgrade']})',
                                      style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800),
                                    ),
                                    Text(
                                      i18n.formatMoneyFromBrl(total),
                                      style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w900,
                                          color: NexusTheme.neonEmerald),
                                    ),
                                  ],
                                ),
                                Text(
                                  'Custo base: R\$ ${custo.toStringAsFixed(2)} · Lucro: R\$ ${lucro.toStringAsFixed(2)} · Recursos: ${pubRes.length} · Status: ${c['status']}',
                                  style: const TextStyle(
                                      fontSize: 10, color: NexusTheme.slate400),
                                ),
                              ],
                            ),
                          );
                        }),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                const NexusMusicAccessibilityOwnerSection(),
                const SizedBox(height: 14),
              ],

              if (_paymentStatusMsg != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: NexusTheme.neonCardDecoration(
                    active: true,
                    accent: NexusTheme.neonEmerald,
                  ),
                  child: Text(
                    _paymentStatusMsg!,
                    style: const TextStyle(color: NexusTheme.neonEmerald),
                  ),
                ),
                const SizedBox(height: 12),
              ],

              _buildPlanCard(
                title: 'Nexus Pro Tributário',
                price: i18n.formatMoneyFromBrl(197.0),
                features: const [
                  'Simulações Ilimitadas no Tax Scenario Studio',
                  'Motor Preditivo + Relatórios IA Executivos',
                  'Scanner Contínuo + Alertas em Tempo Real por Voz',
                  'Cobranças Pix e Boletos com Régua Automática',
                ],
                onTap: _processingPayment
                    ? null
                    : () => _subscribePlan(NexusPlanTier.pro, 197.0),
              ),
              const SizedBox(height: 12),
              _buildPlanCard(
                title: 'Escritório Elite Multi-Empresas',
                price: i18n.formatMoneyFromBrl(497.0),
                highlight: true,
                features: const [
                  'Tudo do Nexus Pro + Split Automático de Parceiros',
                  'Cofre Documental + OCR Avançado Ilimitado',
                  'Assinaturas Eletrônicas ICP-Brasil / eIDAS',
                  'Sincronia Total Laragon / WP-Admin / Firebase RTDB',
                ],
                onTap: _processingPayment
                    ? null
                    : () => _subscribePlan(NexusPlanTier.enterprise, 497.0),
              ),
            ],
          ),
        );
      },
    );
  }

  List<Widget> _buildGroupedApiCatalogTiles() {
    if (_apiCatalog.isEmpty) {
      return [
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Text(
            'Conecte-se como WP-Admin ao servidor PHP para carregar todas as categorias de APIs, credenciais e margens.',
            style: TextStyle(fontSize: 11, color: NexusTheme.slate400),
          ),
        ),
      ];
    }

    final grouped = <String, List<NexusOwnerApiEntry>>{};
    for (final api in _apiCatalog) {
      grouped.putIfAbsent(api.categoria, () => []).add(api);
    }

    return grouped.entries.map((group) {
      final activeApi = group.value
          .where((e) => e.activeInProject)
          .cast<NexusOwnerApiEntry?>()
          .firstWhere((_) => true, orElse: () => null);
      return Card(
        color: NexusTheme.slate950,
        margin: const EdgeInsets.only(bottom: 8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: NexusTheme.slate800),
        ),
        child: ExpansionTile(
          title: Text(
            group.key.toUpperCase().replaceAll('_', ' '),
            style: const TextStyle(
                fontSize: 12, fontWeight: FontWeight.w900, color: Colors.white),
          ),
          subtitle: Text(
            activeApi != null
                ? 'Ativa: ${activeApi.nome}'
                : 'Nenhuma API selecionada',
            style: const TextStyle(fontSize: 10.5, color: NexusTheme.neonEmerald),
          ),
          children: group.value.map((api) {
            return ListTile(
              dense: true,
              leading: Icon(
                api.activeInProject
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 18,
                color: api.activeInProject
                    ? NexusTheme.neonEmerald
                    : NexusTheme.slate500,
              ),
              title: Text(
                api.nome,
                style: const TextStyle(
                    fontSize: 12, fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                '${api.isPaid ? 'Paga' : 'Gratuita'} · Custo: R\$ ${api.baseCostBrl.toStringAsFixed(2)} · Margem: R\$ ${api.profitMarginBrl.toStringAsFixed(2)}',
                style: const TextStyle(fontSize: 10.5, color: NexusTheme.slate400),
              ),
              trailing: const Icon(Icons.edit_rounded,
                  size: 16, color: NexusTheme.neonCyan),
              onTap: () => _openEditApiDialog(api),
            );
          }).toList(),
        ),
      );
    }).toList();
  }

  Widget _quotaRow(String label, int used, int limit, bool unlimited) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: const TextStyle(fontSize: 12, color: NexusTheme.slate300)),
          Text(
            unlimited ? 'Ilimitado ✓' : '$used / $limit este mês',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: unlimited
                  ? NexusTheme.neonEmerald
                  : (used >= limit ? NexusTheme.neonRose : NexusTheme.neonCyan),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPlanCard({
    required String title,
    required String price,
    required List<String> features,
    bool highlight = false,
    VoidCallback? onTap,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: NexusTheme.neonCardDecoration(active: highlight),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(title,
                    style: const TextStyle(
                        fontSize: 15.5, fontWeight: FontWeight.w900)),
              ),
              Text('$price/mês',
                  style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: NexusTheme.neonCyan)),
            ],
          ),
          const SizedBox(height: 10),
          ...features.map(
            (f) => Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Row(
                children: [
                  const Icon(Icons.check_circle_rounded,
                      size: 14, color: NexusTheme.neonEmerald),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(f,
                        style: const TextStyle(
                            fontSize: 11.5, color: NexusTheme.slate300)),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: onTap,
              child: Text(_processingPayment
                  ? 'PREPARANDO CHECKOUT...'
                  : 'ASSINAR AGORA (MERCADOPAGO)'),
            ),
          ),
        ],
      ),
    );
  }
}
