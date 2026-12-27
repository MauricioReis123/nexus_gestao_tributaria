import 'package:flutter/material.dart';
import '../config/nexus_contracts.dart';
import '../config/nexus_theme.dart';
import '../services/ai_tax_service.dart';
import '../services/auth_service.dart';
import '../services/backends_service.dart';
import '../services/compilance_service.dart';
import '../services/entitlements_and_billing_service.dart';
import '../services/formularios_service.dart';
import '../services/i18n_service.dart';
import '../services/inteligence_hardwares_service.dart';
import '../services/sql_service.dart';
import '../services/tax_core_service.dart';
import 'music_accessibility_panels.dart';
import 'plans_and_owner_screen.dart';

/// Hub Completo de Perfil, Empresas Contribuintes (BrasilAPI), Compliance LGPD/GDPR,
/// Voz TTS em Tempo Real e Conexão Servidor Backend em Cache (fora de painéis admin).
class NexusProfileComplianceScreen extends StatefulWidget {
  final VoidCallback onSignedOut;

  const NexusProfileComplianceScreen({
    super.key,
    required this.onSignedOut,
  });

  @override
  State<NexusProfileComplianceScreen> createState() =>
      _NexusProfileComplianceScreenState();
}

class _NexusProfileComplianceScreenState
    extends State<NexusProfileComplianceScreen> {
  final _cnpjSearchCtrl = TextEditingController();
  final _razaoCtrl = TextEditingController();
  String _selectedRegime = 'SIMPLES_NACIONAL';
  bool _savingCompany = false;
  String? _cnpjFeedback;

  @override
  void dispose() {
    _cnpjSearchCtrl.dispose();
    _razaoCtrl.dispose();
    super.dispose();
  }

  Future<void> _lookupAndFillCnpj() async {
    final doc = _cnpjSearchCtrl.text.trim();
    if (doc.isEmpty) return;
    setState(() => _cnpjFeedback = 'Consultando BrasilAPI / Receita...');
    final res = await NexusTaxCoreService.instance.queryCpfOrCnpj(doc);
    if (!mounted) return;
    if (res['sucesso'] == true && res['dados'] is Map) {
      final d = Map<String, dynamic>.from(res['dados'] as Map);
      _razaoCtrl.text = (d['razao_social'] ?? d['nome_fantasia'] ?? '').toString();
      final sug = (res['enquadramento_sugerido'] ?? '').toString();
      if (sug == 'SIMPLES_NACIONAL' || sug == 'MEI') {
        _selectedRegime = 'SIMPLES_NACIONAL';
      }
      setState(() => _cnpjFeedback =
          'CNPJ validado: ${_razaoCtrl.text} (${d['municipio'] ?? ''}/${d['uf'] ?? ''})');
    } else {
      setState(() => _cnpjFeedback =
          (res['message'] ?? res['erro'] ?? 'Consulta não retornou dados.')
              .toString());
    }
  }

  Future<void> _saveCompany() async {
    if (_razaoCtrl.text.trim().isEmpty) return;
    setState(() => _savingCompany = true);
    try {
      final payload = {
        'razao_social': _razaoCtrl.text.trim(),
        'cnpj': _cnpjSearchCtrl.text.replaceAll(RegExp(r'\D'), ''),
        'regime_tributario': _selectedRegime,
      };
      await NexusSqlService.instance.upsertCompany(payload);
      await NexusBackendsService.instance.executar(
        targetMethod: NexusBackendMethods.empresaUpsert,
        arguments: payload,
        queueIfOffline: true,
      );
      await NexusTaxCoreService.instance.loadLocalState();
      if (!mounted) return;
      _razaoCtrl.clear();
      _cnpjSearchCtrl.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Empresa contribuinte salva em SQLite + PHP!')),
      );
    } finally {
      if (mounted) setState(() => _savingCompany = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        NexusAuthService.instance,
        NexusComplianceService.instance,
        NexusEntitlementsAndBillingService.instance,
        NexusTaxCoreService.instance,
        NexusI18nService.instance,
        NexusAiTaxService.instance,
        NexusInteligenceHardwaresService.instance,
      ]),
      builder: (context, _) {
        final session = NexusAuthService.instance.currentSession;
        final compliance = NexusComplianceService.instance;
        final ent = NexusEntitlementsAndBillingService.instance.state;
        final companies = NexusTaxCoreService.instance.companies;
        final voice = NexusVoiceEngine.instance;

        return ListView(
          padding: const EdgeInsets.all(14),
          children: [
            // Card Perfil Logado + Modo Dono / Planos
            Container(
              padding: const EdgeInsets.all(16),
              decoration: NexusTheme.neonCardDecoration(active: true),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 24,
                        backgroundColor:
                            NexusTheme.alpha(NexusTheme.neonCyan, 0.16),
                        child: Text(
                          (session?.nome.isNotEmpty == true
                                  ? session!.nome[0]
                                  : 'N')
                              .toUpperCase(),
                          style: const TextStyle(
                            color: NexusTheme.neonCyan,
                            fontWeight: FontWeight.w900,
                            fontSize: 18,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              session?.nome ?? 'Sessão Nexus',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w900, fontSize: 15),
                            ),
                            Text(
                              '${session?.perfil ?? 'CONTADOR'} · ${session?.email ?? ''}',
                              style: const TextStyle(
                                  fontSize: 11.5, color: NexusTheme.slate400),
                            ),
                          ],
                        ),
                      ),
                      NexusPillBadge(
                        text: ent.planTier.label,
                        color: ent.isUnlimited
                            ? NexusTheme.neonEmerald
                            : NexusTheme.neonCyan,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const NexusPlansAndOwnerScreen(),
                              ),
                            );
                          },
                          icon: const Icon(Icons.workspace_premium_rounded,
                              size: 16),
                          label: const Text('Planos & Modo Dono'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      OutlinedButton.icon(
                        onPressed: () async {
                          await NexusAuthService.instance.signOut();
                          widget.onSignedOut();
                        },
                        icon: const Icon(Icons.logout_rounded,
                            size: 16, color: NexusTheme.neonRose),
                        label: const Text('Sair',
                            style: TextStyle(color: NexusTheme.neonRose)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Cadastro Rápido de Contribuinte + Consulta CNPJ/CPF
            Container(
              padding: const EdgeInsets.all(16),
              decoration: NexusTheme.neonCardDecoration(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Empresas Contribuintes & Enquadramento',
                    style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: NexusFormulariosService.buildNeonTextField(
                          controller: _cnpjSearchCtrl,
                          label: 'CNPJ ou CPF',
                          icon: Icons.search_rounded,
                          keyboardType: TextInputType.number,
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        onPressed: _lookupAndFillCnpj,
                        child: const Text('Consultar'),
                      ),
                    ],
                  ),
                  if (_cnpjFeedback != null) ...[
                    Text(_cnpjFeedback!,
                        style: const TextStyle(
                            fontSize: 11, color: NexusTheme.neonCyan)),
                    const SizedBox(height: 8),
                  ],
                  NexusFormulariosService.buildNeonTextField(
                    controller: _razaoCtrl,
                    label: 'Razão Social / Nome Empresarial',
                    icon: Icons.business_rounded,
                  ),
                  DropdownButtonFormField<String>(
                    value: _selectedRegime,
                    dropdownColor: NexusTheme.bgCard,
                    decoration: const InputDecoration(
                        labelText: 'Regime Tributário Atual'),
                    items: const [
                      DropdownMenuItem(
                          value: 'SIMPLES_NACIONAL',
                          child: Text('Simples Nacional')),
                      DropdownMenuItem(
                          value: 'LUCRO_PRESUMIDO',
                          child: Text('Lucro Presumido')),
                      DropdownMenuItem(
                          value: 'LUCRO_REAL', child: Text('Lucro Real')),
                      DropdownMenuItem(value: 'MEI', child: Text('MEI')),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _selectedRegime = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _savingCompany ? null : _saveCompany,
                      icon: const Icon(Icons.add_business_rounded, size: 16),
                      label: Text(_savingCompany
                          ? 'SALVANDO...'
                          : 'SALVAR EMPRESA NA CARTEIRA'),
                    ),
                  ),
                  if (companies.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    ...companies.take(5).map(
                          (c) => ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.domain_rounded,
                                color: NexusTheme.neonCyan, size: 18),
                            title: Text(c.razaoSocial,
                                style: const TextStyle(fontSize: 12.5)),
                            subtitle: Text(
                              '${c.cnpj.isEmpty ? 'Sem CNPJ' : c.cnpj} · ${c.regimeTributario}',
                              style: const TextStyle(
                                  fontSize: 10.5, color: NexusTheme.slate400),
                            ),
                          ),
                        ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Preferências de Síntese de Voz (Alertas de Oportunidades em Tempo Real)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: NexusTheme.neonCardDecoration(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Síntese de Voz & Alertas em Tempo Real (TTS)',
                    style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    activeColor: NexusTheme.neonCyan,
                    value: voice.autoSpeakOpportunities,
                    title: const Text(
                      'Falar oportunidades fiscais automaticamente',
                      style: TextStyle(fontSize: 13),
                    ),
                    subtitle: const Text(
                      'Narra oportunidades tributárias assim que chegam via FCM/Scanner.',
                      style: TextStyle(fontSize: 11, color: NexusTheme.slate400),
                    ),
                    onChanged: (v) async {
                      await voice.setConfig(autoSpeak: v);
                      setState(() {});
                    },
                  ),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(
                          value: 'free_device_tts',
                          label: Text('Voz Gratuita pt-BR')),
                      ButtonSegment(
                          value: 'paid_cloud_tts',
                          label: Text('Cloud TTS HD')),
                    ],
                    selected: {voice.engineMode},
                    onSelectionChanged: (s) async {
                      await voice.setConfig(mode: s.first);
                      setState(() {});
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            const NexusMusicAccessibilityUserCard(),
            const SizedBox(height: 14),

            // Preferência de Bureaus de Crédito Externos (Opcional) + Hardware & Impressão
            Container(
              padding: const EdgeInsets.all(16),
              decoration: NexusTheme.neonCardDecoration(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Bureaus de Crédito & Periféricos de Impressão',
                    style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    activeColor: NexusTheme.neonEmerald,
                    value: NexusAiTaxService.instance.creditBureausEnabled,
                    title: const Text(
                      'Usar Bureaus de Crédito Externos (Opcional)',
                      style: TextStyle(fontSize: 13),
                    ),
                    subtitle: const Text(
                      'Integra Serasa, Boa Vista SCPC, SPC Brasil, Quod, TransUnion e Assertiva na análise de risco.',
                      style: TextStyle(fontSize: 11, color: NexusTheme.slate400),
                    ),
                    onChanged: (v) async {
                      await NexusAiTaxService.instance
                          .setCreditBureausEnabled(v);
                    },
                  ),
                  const Divider(color: NexusTheme.slate800),
                  const Text(
                    'Orientação Passo a Passo de Hardware:',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  SegmentedButton<HardwareFeedbackMode>(
                    segments: HardwareFeedbackMode.values
                        .map((m) => ButtonSegment(
                              value: m,
                              label: Text(
                                m == HardwareFeedbackMode.both
                                    ? 'Ambos'
                                    : (m == HardwareFeedbackMode.voice
                                        ? 'Voz'
                                        : 'Texto'),
                              ),
                            ))
                        .toList(),
                    selected: {
                      NexusInteligenceHardwaresService.instance.feedbackMode
                    },
                    onSelectionChanged: (s) {
                      NexusInteligenceHardwaresService.instance
                          .setFeedbackMode(s.first);
                    },
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => NexusHardwareManagerSheet.show(context),
                      icon: const Icon(Icons.print_rounded,
                          size: 16, color: NexusTheme.neonCyan),
                      label: Text(
                        'Hardware & Impressora (${NexusInteligenceHardwaresService.instance.activePrinter.displayName})',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Card Direto de Domínio/IP Backend em Cache (fora de painel admin!)
            const NexusBackendDomainConfigCard(),
            const SizedBox(height: 14),

            // Compliance Jurídico, LGPD/GDPR e Ressalva Legal IA
            Container(
              padding: const EdgeInsets.all(16),
              decoration: NexusTheme.neonCardDecoration(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.gavel_rounded,
                          color: NexusTheme.neonCyan, size: 18),
                      const SizedBox(width: 8),
                      Text(
                        'Compliance (${compliance.activePrivacyRegime} · ${compliance.activeSignatureStandard})',
                        style: const TextStyle(
                            fontWeight: FontWeight.w900, fontSize: 13.5),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    NexusComplianceService.mandatoryFiscalAiDisclaimer,
                    style: TextStyle(
                        fontSize: 11, color: NexusTheme.slate300, height: 1.4),
                  ),
                  const SizedBox(height: 10),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    activeColor: NexusTheme.neonEmerald,
                    value: compliance.acceptedTerms,
                    title: const Text(
                      'Aceito os Termos Fiscais, LGPD e Trilha de Auditoria',
                      style: TextStyle(fontSize: 12.5),
                    ),
                    onChanged: (val) async {
                      await compliance.recordConsent(
                        usuarioId: session?.usuarioId ?? 'usr_demo',
                        acceptTerms: val == true,
                        acceptAiAssistance: compliance.acceptedAiAssistance,
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
