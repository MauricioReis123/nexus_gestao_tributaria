import 'package:flutter/material.dart';
import '../config/nexus_theme.dart';
import '../models/nexus_models.dart';
import '../services/ai_tax_service.dart';
import '../services/auth_service.dart';
import '../services/backends_service.dart';
import '../services/entitlements_and_billing_service.dart';
import '../services/i18n_service.dart';
import '../services/inteligence_hardwares_service.dart';
import '../services/inteligence_marketing_service.dart';
import '../services/mercadopago_service.dart';
import '../services/tax_core_service.dart';
import 'billing_checkout_screen.dart';
import 'document_ocr_screen.dart';
import 'plans_and_owner_screen.dart';
import 'trust_and_referrals_screen.dart';

/// Dashboard Executivo Nexus - Visão Consolidada dos 3 Eixos Tributários,
/// Fila Prioritária Diária, KPIs Financeiros, Atalhos Operacionais e Sincronia PHP/RTDB.
class NexusHomeDashboardScreen extends StatefulWidget {
  final void Function(int tabIndex, {TaxPracticeAxis? axisFilter})?
      onNavigateTab;

  const NexusHomeDashboardScreen({
    super.key,
    this.onNavigateTab,
  });

  @override
  State<NexusHomeDashboardScreen> createState() =>
      _NexusHomeDashboardScreenState();
}

class _NexusHomeDashboardScreenState extends State<NexusHomeDashboardScreen> {
  bool _syncing = false;
  bool _scanning = false;
  String? _syncFeedback;

  Future<void> _syncNow() async {
    setState(() {
      _syncing = true;
      _syncFeedback = null;
    });
    try {
      final res = await NexusTaxCoreService.instance.syncBidirectionalWithPhp();
      if (!mounted) return;
      setState(() {
        _syncFeedback = res['sucesso'] == true
            ? 'Sincronia bidirecional PHP/SQLite concluída!'
            : (res['message'] ?? 'Operando em cache SQLite local offline.')
                .toString();
      });
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _triggerQuickScan() async {
    setState(() => _scanning = true);
    try {
      final opp = await NexusAiTaxService.instance.runOpportunityScanNow(
        speakImmediately: true,
      );
      if (!mounted) return;
      if (opp != null) {
        await NexusTaxCoreService.instance.loadLocalState();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Oportunidade detectada: ${opp.titulo}',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  void _openSubScreen(Widget page) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        NexusTaxCoreService.instance,
        NexusAuthService.instance,
        NexusEntitlementsAndBillingService.instance,
        NexusBackendsService.instance,
        NexusMercadoPagoService.instance,
        NexusI18nService.instance,
      ]),
      builder: (context, _) {
        final core = NexusTaxCoreService.instance;
        final session = NexusAuthService.instance.currentSession;
        final ent = NexusEntitlementsAndBillingService.instance.state;
        final backend = NexusBackendsService.instance;
        final i18n = NexusI18nService.instance;
        final mp = NexusMercadoPagoService.instance;

        final totalPotentialBrl = core.opportunities.fold<double>(
          0.0,
          (sum, item) => sum + item.valorEstimado,
        );
        final queue = core.buildDailyPriorityQueue();

        return RefreshIndicator(
          color: NexusTheme.neonCyan,
          backgroundColor: NexusTheme.bgCard,
          onRefresh: _syncNow,
          child: ListView(
            padding: const EdgeInsets.all(14),
            children: [
              // Banner Executivo + Status Plano / Modo Dono / Sincronia
              Container(
                padding: const EdgeInsets.all(16),
                decoration: NexusTheme.neonCardDecoration(
                  active: true,
                  accent: ent.ownerTestMode
                      ? NexusTheme.neonEmerald
                      : NexusTheme.neonCyan,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Central Tributária · ${session?.nome.split(' ').first ?? 'Nexus'}',
                                style: const TextStyle(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${session?.perfil ?? 'CONTADOR'} · ${i18n.activeCountry.countryName} (${i18n.activeCountry.currencyCode})',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: NexusTheme.slate400,
                                ),
                              ),
                            ],
                          ),
                        ),
                        InkWell(
                          onTap: () =>
                              _openSubScreen(const NexusPlansAndOwnerScreen()),
                          child: NexusPillBadge(
                            text: ent.ownerTestMode
                                ? 'MODO DONO'
                                : ent.planTier.label.toUpperCase(),
                            color: ent.isUnlimited
                                ? NexusTheme.neonEmerald
                                : NexusTheme.amber400,
                            icon: ent.isUnlimited
                                ? Icons.verified_rounded
                                : Icons.workspace_premium_rounded,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: _scanning ? null : _triggerQuickScan,
                            icon: _scanning
                                ? const SizedBox(
                                    width: 15,
                                    height: 15,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Color(0xFF05080F),
                                    ),
                                  )
                                : const Icon(Icons.radar_rounded, size: 17),
                            label: Text(
                              _scanning ? 'VARRENDO...' : 'SCANNER IA + VOZ',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        OutlinedButton.icon(
                          onPressed: _syncing ? null : _syncNow,
                          icon: Icon(
                            Icons.sync_rounded,
                            size: 16,
                            color: backend.pendingOutboxCount > 0
                                ? NexusTheme.amber400
                                : NexusTheme.neonCyan,
                          ),
                          label: Text(
                            backend.pendingOutboxCount > 0
                                ? 'Fila (${backend.pendingOutboxCount})'
                                : (_syncing ? 'Sync...' : 'Sincronizar'),
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                    if (_syncFeedback != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        _syncFeedback!,
                        style: const TextStyle(
                          fontSize: 11,
                          color: NexusTheme.neonCyan,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Grade KPI 2x2 de Alta Legibilidade
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 1.58,
                children: [
                  _kpiCard(
                    label: 'Potencial Mapeado',
                    value: i18n.formatMoneyFromBrl(totalPotentialBrl),
                    accent: NexusTheme.neonEmerald,
                    icon: Icons.savings_rounded,
                  ),
                  _kpiCard(
                    label: 'Oportunidades Ativas',
                    value: '${core.opportunities.length}',
                    accent: NexusTheme.neonCyan,
                    icon: Icons.auto_awesome_rounded,
                  ),
                  _kpiCard(
                    label: 'Empresas na Carteira',
                    value: '${core.companies.length}',
                    accent: NexusTheme.neonViolet,
                    icon: Icons.domain_rounded,
                  ),
                  _kpiCard(
                    label: 'Cobranças / Guias Pix',
                    value: '${mp.charges.length}',
                    accent: NexusTheme.amber400,
                    icon: Icons.qr_code_2_rounded,
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Atalhos de Operação Fiscal Rápida
              const Text(
                'Operação Tributária Rápida',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _quickActionTile(
                    icon: Icons.pix_rounded,
                    label: 'Pix / Split / Parcelas',
                    color: NexusTheme.neonEmerald,
                    onTap: () =>
                        _openSubScreen(const NexusBillingCheckoutScreen()),
                  ),
                  _quickActionTile(
                    icon: Icons.document_scanner_rounded,
                    label: 'OCR Fiscal IA',
                    color: NexusTheme.neonCyan,
                    onTap: () =>
                        _openSubScreen(const NexusDocumentOcrScreen()),
                  ),
                  _quickActionTile(
                    icon: Icons.draw_rounded,
                    label: 'Assinatura & PER/DCOMP',
                    color: NexusTheme.neonViolet,
                    onTap: () =>
                        _openSubScreen(const NexusTrustAndReferralsScreen()),
                  ),
                  _quickActionTile(
                    icon: Icons.dns_rounded,
                    label: 'Servidor PHP',
                    color: NexusTheme.amber400,
                    onTap: () => showNexusBackendDomainDialog(context),
                  ),
                  _quickActionTile(
                    icon: Icons.print_rounded,
                    label: 'Hardwares & Impressão',
                    color: NexusTheme.neonCyan,
                    onTap: () => NexusHardwareManagerSheet.show(context),
                  ),
                  _quickActionTile(
                    icon: Icons.campaign_rounded,
                    label: 'Marketing Multicanal',
                    color: NexusTheme.neonEmerald,
                    onTap: () => NexusMultichannelMarketingSheet.show(context),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // Os 3 Eixos da Prática Tributária Nexus
              const Text(
                'Os 3 Eixos Tributários Integrados',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 8),
              ...TaxPracticeAxis.values.map((axis) {
                final count =
                    core.opportunities.where((o) => o.axis == axis).length;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () =>
                        widget.onNavigateTab?.call(1, axisFilter: axis),
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: NexusTheme.neonCardDecoration(),
                      child: Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color:
                                  NexusTheme.alpha(NexusTheme.neonCyan, 0.12),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color:
                                    NexusTheme.alpha(NexusTheme.neonCyan, 0.4),
                              ),
                            ),
                            child: Icon(
                              axis == TaxPracticeAxis.recurringObligations
                                  ? Icons.event_repeat_rounded
                                  : (axis == TaxPracticeAxis.planningFraming
                                      ? Icons.architecture_rounded
                                      : Icons.currency_exchange_rounded),
                              color: NexusTheme.neonCyan,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  axis.label,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13.5,
                                  ),
                                ),
                                Text(
                                  '$count oportunidade(s) mapeada(s) neste eixo',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: NexusTheme.slate400,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(Icons.chevron_right_rounded,
                              color: NexusTheme.slate400),
                        ],
                      ),
                    ),
                  ),
                );
              }),
              const SizedBox(height: 14),

              // Fila Prioritária Diária
              const Text(
                'Fila Prioritária Diária',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 8),
              ...queue.map((q) {
                final route = (q['action_route'] ?? '').toString();
                final urgency = (q['urgency'] ?? 'ALTA').toString();
                final badgeColor = urgency == 'CRITICA'
                    ? NexusTheme.neonRose
                    : NexusTheme.neonCyan;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () {
                      if (route == 'tax_obligations') {
                        _openSubScreen(const NexusBillingCheckoutScreen());
                      } else if (route == 'scenario_studio') {
                        widget.onNavigateTab?.call(2);
                      } else {
                        widget.onNavigateTab?.call(1);
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.all(13),
                      decoration: NexusTheme.neonCardDecoration(),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  (q['axis'] ?? '').toString(),
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    color: NexusTheme.neonCyan,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  (q['title'] ?? '').toString(),
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          NexusPillBadge(text: urgency, color: badgeColor),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ],
          ),
        );
      },
    );
  }

  Widget _kpiCard({
    required String label,
    required String value,
    required Color accent,
    required IconData icon,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: NexusTheme.neonCardDecoration(active: true, accent: accent),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Icon(icon, color: accent, size: 17),
              const Spacer(),
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
              ),
            ],
          ),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 17.5,
              fontWeight: FontWeight.w900,
              color: accent,
            ),
          ),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 10.5, color: NexusTheme.slate400),
          ),
        ],
      ),
    );
  }

  Widget _quickActionTile({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    final width = (MediaQuery.of(context).size.width - 36) / 2;
    return SizedBox(
      width: width,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
          decoration: NexusTheme.neonCardDecoration(),
          child: Row(
            children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
