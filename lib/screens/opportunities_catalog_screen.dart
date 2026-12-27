import 'package:flutter/material.dart';
import '../config/nexus_theme.dart';
import '../models/nexus_models.dart';
import '../services/ai_tax_service.dart';
import '../services/i18n_service.dart';
import '../services/tax_core_service.dart';
import 'billing_checkout_screen.dart';
import 'trust_and_referrals_screen.dart';

/// Vitrine de Oportunidades Detectadas por IA + Catálogo Comercial de Serviços Tributários
/// com filtragem pelos 3 Eixos, leitura em voz em tempo real e conversão direta para Pix/Contrato.
class NexusOpportunitiesCatalogScreen extends StatefulWidget {
  final TaxPracticeAxis? initialAxisFilter;

  const NexusOpportunitiesCatalogScreen({
    super.key,
    this.initialAxisFilter,
  });

  @override
  State<NexusOpportunitiesCatalogScreen> createState() =>
      _NexusOpportunitiesCatalogScreenState();
}

class _NexusOpportunitiesCatalogScreenState
    extends State<NexusOpportunitiesCatalogScreen> {
  TaxPracticeAxis? _selectedAxis;
  bool _scanning = false;
  String _searchQuery = '';

  static const List<Map<String, dynamic>> _serviceCatalog = [
    {
      'axis': TaxPracticeAxis.revisionRecovery,
      'title': 'Revisão PIS/COFINS Monofásico (Últimos 60 Meses)',
      'desc':
          'Auditoria de NCMs e apuração administrativa de créditos via PER/DCOMP Web.',
      'fee_brl': 2500.0,
      'success_pct': 20.0,
    },
    {
      'axis': TaxPracticeAxis.planningFraming,
      'title': 'Estudo Estratégico de Regime + Reforma IBS/CBS',
      'desc':
          'Modelagem comparativa Simples Nacional, Fator R, Presumido, Real e CBS/IBS.',
      'fee_brl': 1490.0,
      'success_pct': 0.0,
    },
    {
      'axis': TaxPracticeAxis.recurringObligations,
      'title': 'Compliance Mensal Automático (DAS, DARF, SPED & DCTFWeb)',
      'desc':
          'Baixa automática de guias, régua de vencimento e monitoramento preventivo de malha.',
      'fee_brl': 890.0,
      'success_pct': 0.0,
    },
    {
      'axis': TaxPracticeAxis.revisionRecovery,
      'title': 'Transação Tributária PGFN / Parcelamento Excepcional',
      'desc':
          'Negociação de passivos inscritos com redução de juros/multas e bloqueio de execuções.',
      'fee_brl': 1950.0,
      'success_pct': 15.0,
    },
  ];

  @override
  void initState() {
    super.initState();
    _selectedAxis = widget.initialAxisFilter;
  }

  @override
  void didUpdateWidget(covariant NexusOpportunitiesCatalogScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialAxisFilter != oldWidget.initialAxisFilter) {
      _selectedAxis = widget.initialAxisFilter;
    }
  }

  Future<void> _scanNow() async {
    setState(() => _scanning = true);
    try {
      await NexusAiTaxService.instance
          .runOpportunityScanNow(speakImmediately: true);
      await NexusTaxCoreService.instance.loadLocalState();
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        NexusTaxCoreService.instance,
        NexusAiTaxService.instance,
        NexusI18nService.instance,
      ]),
      builder: (context, _) {
        final i18n = NexusI18nService.instance;
        final opportunities = NexusTaxCoreService.instance.opportunities
            .where((o) {
              if (_selectedAxis != null && o.axis != _selectedAxis) return false;
              if (_searchQuery.trim().isEmpty) return true;
              final q = _searchQuery.toLowerCase();
              return o.titulo.toLowerCase().contains(q) ||
                  o.resumo.toLowerCase().contains(q) ||
                  o.tributoAlvo.toLowerCase().contains(q);
            })
            .toList();

        final catalog = _serviceCatalog.where((s) {
          if (_selectedAxis != null && s['axis'] != _selectedAxis) return false;
          if (_searchQuery.trim().isEmpty) return true;
          final q = _searchQuery.toLowerCase();
          return s['title'].toString().toLowerCase().contains(q) ||
              s['desc'].toString().toLowerCase().contains(q);
        }).toList();

        return ListView(
          padding: const EdgeInsets.all(14),
          children: [
            Row(
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Vitrine de Oportunidades & Serviços',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w900),
                      ),
                      Text(
                        'Triagem IA, narração instantânea e conversão em contrato/Pix',
                        style:
                            TextStyle(fontSize: 11, color: NexusTheme.slate400),
                      ),
                    ],
                  ),
                ),
                ElevatedButton.icon(
                  onPressed: _scanning ? null : _scanNow,
                  icon: Icon(
                    _scanning ? Icons.hourglass_top_rounded : Icons.radar_rounded,
                    size: 16,
                  ),
                  label: Text(_scanning ? 'Buscando...' : 'Varrer'),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Busca rápida
            TextField(
              onChanged: (v) => setState(() => _searchQuery = v),
              style: const TextStyle(color: Colors.white, fontSize: 13),
              decoration: const InputDecoration(
                prefixIcon:
                    Icon(Icons.search_rounded, color: NexusTheme.neonCyan),
                hintText: 'Filtrar por PIS/COFINS, Fator R, PGFN, SPED...',
                hintStyle: TextStyle(color: NexusTheme.slate500, fontSize: 12),
              ),
            ),
            const SizedBox(height: 10),

            // Filtro limpo pelos 3 Eixos
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _axisFilterButton('Todos os Eixos', null),
                  const SizedBox(width: 8),
                  ...TaxPracticeAxis.values.map(
                    (axis) => Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: _axisFilterButton(axis.label, axis),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Lista de Oportunidades Detectadas
            Text(
              'Oportunidades Detectadas (${opportunities.length})',
              style:
                  const TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 8),
            if (opportunities.isEmpty)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: NexusTheme.neonCardDecoration(),
                child: const Text(
                  'Nenhuma oportunidade neste filtro ainda. Toque em "Varrer" acima para executar o Scanner IA com alerta em voz.',
                  style: TextStyle(fontSize: 12, color: NexusTheme.slate400),
                ),
              )
            else
              ...opportunities.map((opp) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: NexusTheme.neonCardDecoration(active: true),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                opp.titulo,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 13.5,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Ouvir alerta por voz',
                              onPressed: () {
                                NexusVoiceEngine.instance.speak(
                                  opp.voiceScript.isNotEmpty
                                      ? opp.voiceScript
                                      : '${opp.titulo}. Potencial de ${opp.valorEstimado.toStringAsFixed(0)} reais.',
                                  withChime: true,
                                );
                              },
                              icon: const Icon(Icons.volume_up_rounded,
                                  color: NexusTheme.neonCyan, size: 20),
                            ),
                          ],
                        ),
                        if (opp.resumo.isNotEmpty) ...[
                          Text(
                            opp.resumo,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: NexusTheme.slate300,
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '${opp.tributoAlvo} · UF ${opp.uf} · IA ${opp.scoreIa}%',
                              style: const TextStyle(
                                fontSize: 11,
                                color: NexusTheme.slate400,
                              ),
                            ),
                            Text(
                              i18n.formatMoneyFromBrl(opp.valorEstimado),
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w900,
                                color: NexusTheme.neonEmerald,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          NexusTrustAndReferralsScreen(
                                        initialTitle: opp.titulo,
                                      ),
                                    ),
                                  );
                                },
                                icon: const Icon(Icons.draw_rounded, size: 15),
                                label: const Text('Gerar Contrato',
                                    style: TextStyle(fontSize: 11.5)),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          NexusBillingCheckoutScreen(
                                        initialDescription:
                                            'Honorários · ${opp.titulo}',
                                        initialAmount:
                                            (opp.valorEstimado * 0.20)
                                                .clamp(500.0, 25000.0),
                                      ),
                                    ),
                                  );
                                },
                                icon: const Icon(Icons.pix_rounded, size: 15),
                                label: const Text('Cobrar Pix',
                                    style: TextStyle(fontSize: 11.5)),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              }),

            const SizedBox(height: 14),
            const Text(
              'Catálogo de Serviços Tributários Padronizados',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 8),
            ...catalog.map((svc) {
              final fee = (svc['fee_brl'] as num).toDouble();
              final pct = (svc['success_pct'] as num).toDouble();
              final axis = svc['axis'] as TaxPracticeAxis;
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: NexusTheme.neonCardDecoration(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        axis.label.toUpperCase(),
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: NexusTheme.neonCyan,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        svc['title'].toString(),
                        style: const TextStyle(
                            fontWeight: FontWeight.w900, fontSize: 13.5),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        svc['desc'].toString(),
                        style: const TextStyle(
                            fontSize: 11.5, color: NexusTheme.slate300),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Base: ${i18n.formatMoneyFromBrl(fee)}${pct > 0 ? ' + ${pct.toStringAsFixed(0)}% êxito' : ''}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                color: NexusTheme.neonEmerald,
                                fontSize: 12,
                              ),
                            ),
                          ),
                          ElevatedButton(
                            onPressed: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => NexusBillingCheckoutScreen(
                                    initialDescription: svc['title'].toString(),
                                    initialAmount: fee,
                                  ),
                                ),
                              );
                            },
                            child: const Text('Contratar / Pix',
                                style: TextStyle(fontSize: 11.5)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            }),
          ],
        );
      },
    );
  }

  Widget _axisFilterButton(String label, TaxPracticeAxis? axis) {
    final selected = _selectedAxis == axis;
    return GestureDetector(
      onTap: () => setState(() => _selectedAxis = axis),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? NexusTheme.alpha(NexusTheme.neonCyan, 0.16)
              : NexusTheme.slate950,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? NexusTheme.neonCyan : NexusTheme.slate800,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            color: selected ? NexusTheme.neonCyan : NexusTheme.slate300,
          ),
        ),
      ),
    );
  }
}
