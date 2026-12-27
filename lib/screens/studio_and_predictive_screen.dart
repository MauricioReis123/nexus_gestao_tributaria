import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../config/nexus_theme.dart';
import '../models/nexus_models.dart';
import '../services/ai_tax_service.dart';
import '../services/formularios_service.dart';
import '../services/i18n_service.dart';
import '../services/inteligence_hardwares_service.dart';
import '../services/pdf_service.dart';
import '../services/sql_service.dart';
import 'billing_checkout_screen.dart';

/// Tax Scenario Studio (Simples vs Presumido vs Real vs Reforma IBS/CBS + Import/Export JSON)
/// + Motor Preditivo Tributário (Risco de Malha, Regularização, Liquidez e Inadimplência).
class NexusStudioAndPredictiveScreen extends StatefulWidget {
  final int initialMode; // 0 = Scenario Studio, 1 = Motor Preditivo

  const NexusStudioAndPredictiveScreen({
    super.key,
    this.initialMode = 0,
  });

  @override
  State<NexusStudioAndPredictiveScreen> createState() =>
      _NexusStudioAndPredictiveScreenState();
}

class _NexusStudioAndPredictiveScreenState
    extends State<NexusStudioAndPredictiveScreen> {
  late int _mode;
  bool _runningSim = false;
  bool _runningPred = false;
  String? _feedback;
  List<Map<String, dynamic>> _savedScenarios = [];

  // Scenario Studio controllers
  final _scenNameCtrl =
      TextEditingController(text: 'Planejamento Anual 2026');
  final _fatCtrl = TextEditingController(text: '1800000');
  final _folhaCtrl = TextEditingController(text: '520000');
  final _insumosCtrl = TextEditingController(text: '410000');
  final _margemCtrl = TextEditingController(text: '18');
  String _atividade = 'SERVICOS';
  String _regimeAtual = 'SIMPLES_NACIONAL';

  // Motor Preditivo controllers
  final _predDocCtrl = TextEditingController();
  final _predFatCtrl = TextEditingController(text: '1800000');
  final _predPassivoCtrl = TextEditingController(text: '45000');
  final _predSpedCtrl = TextEditingController(text: '2');
  final _predCreditosCtrl = TextEditingController(text: '38000');
  final _predGuiasAtrasoCtrl = TextEditingController(text: '1');

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    _loadSavedScenarios();
  }

  @override
  void didUpdateWidget(covariant NexusStudioAndPredictiveScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialMode != oldWidget.initialMode) {
      _mode = widget.initialMode;
    }
  }

  @override
  void dispose() {
    _scenNameCtrl.dispose();
    _fatCtrl.dispose();
    _folhaCtrl.dispose();
    _insumosCtrl.dispose();
    _margemCtrl.dispose();
    _predDocCtrl.dispose();
    _predFatCtrl.dispose();
    _predPassivoCtrl.dispose();
    _predSpedCtrl.dispose();
    _predCreditosCtrl.dispose();
    _predGuiasAtrasoCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSavedScenarios() async {
    final rows = await NexusSqlService.instance.listScenarios();
    if (mounted) setState(() => _savedScenarios = rows);
  }

  double _num(TextEditingController c, {double fallback = 0.0}) =>
      double.tryParse(c.text.replaceAll(',', '.')) ?? fallback;

  Future<void> _runSimulation() async {
    setState(() {
      _runningSim = true;
      _feedback = null;
    });
    try {
      final res = await NexusAiTaxService.instance.simulateTaxScenario(
        nomeCenario: _scenNameCtrl.text.trim().isEmpty
            ? 'Estudo Nexus'
            : _scenNameCtrl.text.trim(),
        faturamentoAnual: _num(_fatCtrl, fallback: 1000000),
        folhaAnual: _num(_folhaCtrl, fallback: 280000),
        comprasInsumos: _num(_insumosCtrl, fallback: 200000),
        margemLucroPct: _num(_margemCtrl, fallback: 18),
        atividade: _atividade,
        regimeAtual: _regimeAtual,
      );
      await _loadSavedScenarios();
      if (!mounted) return;
      setState(() => _feedback = res.message);
    } finally {
      if (mounted) setState(() => _runningSim = false);
    }
  }

  Future<void> _runPredictive() async {
    setState(() {
      _runningPred = true;
      _feedback = null;
    });
    try {
      final res = await NexusAiTaxService.instance.analyzePredictiveRisk(
        documento: _predDocCtrl.text.trim(),
        faturamentoAnual: _num(_predFatCtrl, fallback: 1200000),
        passivoAberto: _num(_predPassivoCtrl, fallback: 0),
        divergenciasSped: int.tryParse(_predSpedCtrl.text.trim()) ?? 0,
        creditosAcumulados: _num(_predCreditosCtrl, fallback: 0),
        guiasAtraso: int.tryParse(_predGuiasAtrasoCtrl.text.trim()) ?? 0,
      );
      if (!mounted) return;
      setState(() => _feedback = res.message);
    } finally {
      if (mounted) setState(() => _runningPred = false);
    }
  }

  Future<void> _showImportJsonDialog() async {
    final ctrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: NexusTheme.bgCard,
        title: const Text('Importar Cenário JSON',
            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
        content: TextField(
          controller: ctrl,
          maxLines: 6,
          style: NexusTheme.monoStyle(fontSize: 11, color: Colors.white),
          decoration: const InputDecoration(
            hintText: '{"nome_cenario": "...", "faturamento_anual": 1800000, ...}',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            onPressed: () {
              final imported =
                  NexusAiTaxService.instance.importScenarioJson(ctrl.text);
              Navigator.of(ctx).pop();
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    imported != null
                        ? 'Cenário "${imported.nomeCenario}" importado!'
                        : 'JSON inválido para cenário tributário.',
                  ),
                ),
              );
            },
            child: const Text('Importar'),
          ),
        ],
      ),
    );
    ctrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        NexusAiTaxService.instance,
        NexusI18nService.instance,
      ]),
      builder: (context, _) {
        final ai = NexusAiTaxService.instance;
        final i18n = NexusI18nService.instance;

        return ListView(
          padding: const EdgeInsets.all(14),
          children: [
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(
                  value: 0,
                  icon: Icon(Icons.architecture_rounded, size: 16),
                  label: Text('Scenario Studio'),
                ),
                ButtonSegment(
                  value: 1,
                  icon: Icon(Icons.analytics_rounded, size: 16),
                  label: Text('Motor Preditivo'),
                ),
              ],
              selected: {_mode},
              onSelectionChanged: (s) => setState(() {
                _mode = s.first;
                _feedback = null;
              }),
            ),
            const SizedBox(height: 14),
            if (_feedback != null) ...[
              Container(
                padding: const EdgeInsets.all(11),
                decoration: NexusTheme.neonCardDecoration(
                  active: true,
                  accent: NexusTheme.neonCyan,
                ),
                child: Text(
                  _feedback!,
                  style: const TextStyle(
                      fontSize: 12, color: NexusTheme.neonCyan),
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (_mode == 0)
              _buildScenarioStudio(ai, i18n)
            else
              _buildPredictiveEngine(ai, i18n),
          ],
        );
      },
    );
  }

  Widget _buildScenarioStudio(NexusAiTaxService ai, NexusI18nService i18n) {
    final sim = ai.lastSimulation;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: NexusTheme.neonCardDecoration(active: true),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Tax Scenario Studio',
                      style:
                          TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _showImportJsonDialog,
                    icon: const Icon(Icons.file_upload_outlined,
                        size: 16, color: NexusTheme.neonCyan),
                    label: const Text('Importar JSON',
                        style: TextStyle(fontSize: 11.5)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              NexusFormulariosService.buildNeonTextField(
                controller: _scenNameCtrl,
                label: 'Nome do Cenário Tributário',
                icon: Icons.edit_note_rounded,
              ),
              Row(
                children: [
                  Expanded(
                    child: NexusFormulariosService.buildNeonTextField(
                      controller: _fatCtrl,
                      label: 'Faturamento Anual (R\$)',
                      icon: Icons.trending_up_rounded,
                      keyboardType: TextInputType.number,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: NexusFormulariosService.buildNeonTextField(
                      controller: _folhaCtrl,
                      label: 'Folha Anual (R\$)',
                      icon: Icons.groups_rounded,
                      keyboardType: TextInputType.number,
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: NexusFormulariosService.buildNeonTextField(
                      controller: _insumosCtrl,
                      label: 'Insumos / Compras (R\$)',
                      icon: Icons.inventory_2_outlined,
                      keyboardType: TextInputType.number,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: NexusFormulariosService.buildNeonTextField(
                      controller: _margemCtrl,
                      label: 'Margem Lucro (%)',
                      icon: Icons.percent_rounded,
                      keyboardType: TextInputType.number,
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _atividade,
                      dropdownColor: NexusTheme.bgCard,
                      decoration: const InputDecoration(labelText: 'Atividade'),
                      items: const [
                        DropdownMenuItem(
                            value: 'SERVICOS', child: Text('Serviços')),
                        DropdownMenuItem(
                            value: 'COMERCIO', child: Text('Comércio')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _atividade = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _regimeAtual,
                      dropdownColor: NexusTheme.bgCard,
                      decoration:
                          const InputDecoration(labelText: 'Regime Atual'),
                      items: const [
                        DropdownMenuItem(
                            value: 'SIMPLES_NACIONAL',
                            child: Text('Simples Nac.')),
                        DropdownMenuItem(
                            value: 'LUCRO_PRESUMIDO',
                            child: Text('Presumido')),
                        DropdownMenuItem(
                            value: 'LUCRO_REAL', child: Text('Lucro Real')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _regimeAtual = v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: ElevatedButton.icon(
                  onPressed: _runningSim ? null : _runSimulation,
                  icon: const Icon(Icons.play_arrow_rounded, size: 19),
                  label: Text(
                    _runningSim
                        ? 'SIMULANDO REGIMES...'
                        : 'SIMULAR 4 REGIMES + REFORMA IBS/CBS',
                  ),
                ),
              ),
            ],
          ),
        ),
        if (sim != null) ...[
          const SizedBox(height: 14),
          _buildSimulationResult(sim, ai, i18n),
        ],
        if (_savedScenarios.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            'Histórico de Cenários Salvos (${_savedScenarios.length})',
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 8),
          ..._savedScenarios.take(4).map((row) {
            final eco = ((row['economia_anual'] ?? 0) as num).toDouble();
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: NexusTheme.neonCardDecoration(),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            (row['nome_cenario'] ?? 'Cenário').toString(),
                            style: const TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 12.5),
                          ),
                          Text(
                            'Recomendado: ${row['regime_recomendado'] ?? ''}',
                            style: const TextStyle(
                                fontSize: 11, color: NexusTheme.slate400),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      '+${i18n.formatMoneyFromBrl(eco)}/ano',
                      style: const TextStyle(
                        fontWeight: FontWeight.w900,
                        color: NexusTheme.neonEmerald,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ],
    );
  }

  Widget _buildSimulationResult(
    TaxScenarioSimulation sim,
    NexusAiTaxService ai,
    NexusI18nService i18n,
  ) {
    final maxTax = sim.comparativo.values.fold<double>(
      1.0,
      (prev, v) => v > prev ? v : prev,
    );

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: NexusTheme.neonCardDecoration(
        active: true,
        accent: NexusTheme.neonEmerald,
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
                    const Text(
                      'REGIME RECOMENDADO',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: NexusTheme.neonEmerald,
                      ),
                    ),
                    Text(
                      sim.regimeRecomendado.replaceAll('_', ' '),
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    i18n.formatMoneyFromBrl(sim.economiaAnualEstimada),
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                      color: NexusTheme.neonEmerald,
                    ),
                  ),
                  Text(
                    'Economia/ano · Alíq ${sim.aliquotaEfetivaPct}% · Fator R ${sim.fatorRPercentual}%',
                    style: const TextStyle(
                        fontSize: 10.5, color: NexusTheme.slate400),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          ...sim.comparativo.entries.map((entry) {
            final isBest = entry.key == sim.regimeRecomendado;
            final ratio = (entry.value / maxTax).clamp(0.05, 1.0);
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        entry.key.replaceAll('_', ' '),
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight:
                              isBest ? FontWeight.w900 : FontWeight.w600,
                          color: isBest
                              ? NexusTheme.neonEmerald
                              : NexusTheme.slate300,
                        ),
                      ),
                      Text(
                        i18n.formatMoneyFromBrl(entry.value),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: isBest ? NexusTheme.neonEmerald : Colors.white,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: ratio,
                      minHeight: 8,
                      backgroundColor: NexusTheme.slate950,
                      color: isBest
                          ? NexusTheme.neonEmerald
                          : NexusTheme.neonCyan,
                    ),
                  ),
                ],
              ),
            );
          }),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: sim.exportJson));
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                        content: Text('JSON do cenário copiado!')),
                  );
                },
                icon: const Icon(Icons.code_rounded,
                    size: 16, color: NexusTheme.neonCyan),
                label: const Text('Exportar JSON'),
              ),
              OutlinedButton.icon(
                onPressed: () {
                  final pitch = ai.generateAvatarPresentationPitch(
                    clientName: sim.nomeCenario,
                    estimatedSavings: sim.economiaAnualEstimada,
                    targetRegime: sim.regimeRecomendado.replaceAll('_', ' '),
                  );
                  NexusVoiceEngine.instance.speak(pitch['script'].toString());
                },
                icon: const Icon(Icons.record_voice_over_rounded,
                    size: 16, color: NexusTheme.neonEmerald),
                label: const Text('Narrar Pitch Executivo'),
              ),
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => NexusBillingCheckoutScreen(
                        initialDescription:
                            'Implementação Planejamento · ${sim.nomeCenario}',
                        initialAmount: 1950.0,
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.pix_rounded, size: 16),
                label: const Text('Cobrar Estudo'),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  final bytes =
                      await NexusPdfService.instance.generateTaxScenarioReportPdf(
                    simulation: sim,
                    predictive: ai.lastPredictive,
                  );
                  if (!mounted) return;
                  await NexusPdfService.instance.openPdfPreviewModal(
                    context,
                    title: 'Relatório ${sim.nomeCenario}',
                    pdfBytes: bytes,
                    category: 'RELATORIO_CENARIO_FISCAL',
                  );
                },
                icon: const Icon(Icons.picture_as_pdf_rounded,
                    size: 16, color: NexusTheme.neonCyan),
                label: const Text('Exportar PDF'),
              ),
              NexusSendToPrintButton(
                documentTitle: 'Cenário ${sim.nomeCenario}',
                pdfBuilder: () =>
                    NexusPdfService.instance.generateTaxScenarioReportPdf(
                  simulation: sim,
                  predictive: ai.lastPredictive,
                ),
                summaryText:
                    'Regime: ${sim.regimeRecomendado} | Economia/ano: R\$ ${sim.economiaAnualEstimada.toStringAsFixed(2)}',
                compact: true,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPredictiveEngine(
      NexusAiTaxService ai, NexusI18nService i18n) {
    final pred = ai.lastPredictive;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: NexusTheme.neonCardDecoration(active: true),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Motor Preditivo Tributário (IA)',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
              ),
              const SizedBox(height: 4),
              const Text(
                'Calcula risco de malha/autuação, propensão à regularização, liquidez de créditos e inadimplência.',
                style: TextStyle(fontSize: 11, color: NexusTheme.slate400),
              ),
              const SizedBox(height: 12),
              NexusFormulariosService.buildNeonTextField(
                controller: _predDocCtrl,
                label: 'CNPJ ou Referência do Contribuinte',
                icon: Icons.domain_verification_rounded,
              ),
              Row(
                children: [
                  Expanded(
                    child: NexusFormulariosService.buildNeonTextField(
                      controller: _predFatCtrl,
                      label: 'Faturamento Anual (R\$)',
                      icon: Icons.attach_money_rounded,
                      keyboardType: TextInputType.number,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: NexusFormulariosService.buildNeonTextField(
                      controller: _predPassivoCtrl,
                      label: 'Passivo Aberto (R\$)',
                      icon: Icons.warning_amber_rounded,
                      keyboardType: TextInputType.number,
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: NexusFormulariosService.buildNeonTextField(
                      controller: _predSpedCtrl,
                      label: 'Divergências SPED',
                      icon: Icons.rule_rounded,
                      keyboardType: TextInputType.number,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: NexusFormulariosService.buildNeonTextField(
                      controller: _predGuiasAtrasoCtrl,
                      label: 'Guias em Atraso',
                      icon: Icons.event_busy_rounded,
                      keyboardType: TextInputType.number,
                    ),
                  ),
                ],
              ),
              NexusFormulariosService.buildNeonTextField(
                controller: _predCreditosCtrl,
                label: 'Créditos Tributários Acumulados (R\$)',
                icon: Icons.savings_outlined,
                keyboardType: TextInputType.number,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                activeColor: NexusTheme.neonEmerald,
                value: ai.creditBureausEnabled,
                title: const Text(
                  'Ativar Bureaus de Crédito Externos (Opcional)',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
                subtitle: const Text(
                  'Serasa, Boa Vista SCPC, SPC Brasil, Quod, TransUnion e Assertiva.',
                  style: TextStyle(fontSize: 10.5, color: NexusTheme.slate400),
                ),
                onChanged: (v) => ai.setCreditBureausEnabled(v),
              ),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: ElevatedButton.icon(
                  onPressed: _runningPred ? null : _runPredictive,
                  icon: const Icon(Icons.psychology_rounded, size: 18),
                  label: Text(
                    _runningPred
                        ? 'CALCULANDO SCORES...'
                        : 'ANALISAR RISCO E LIQUIDEZ IA',
                  ),
                ),
              ),
            ],
          ),
        ),
        if (pred != null) ...[
          const SizedBox(height: 14),
          _buildPredictiveResultCard(pred),
        ],
      ],
    );
  }

  Widget _buildPredictiveResultCard(PredictiveTaxRiskResult pred) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: NexusTheme.neonCardDecoration(
        active: true,
        accent: pred.riscoMalhaScore >= 60
            ? NexusTheme.neonRose
            : NexusTheme.neonEmerald,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Diagnóstico Preditivo',
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
                ),
              ),
              NexusPillBadge(
                text: 'Carga Prev. ${pred.cargaEfetivaPrevistaPct}%',
                color: NexusTheme.neonCyan,
              ),
            ],
          ),
          const SizedBox(height: 12),
          _scoreBar('Risco de Malha / Autuação', pred.riscoMalhaScore,
              NexusTheme.neonRose),
          _scoreBar('Propensão à Regularização / Transação',
              pred.propensaoRegularizacao, NexusTheme.neonEmerald),
          _scoreBar('Liquidez de Créditos Tributários',
              pred.liquidezCreditos, NexusTheme.neonCyan),
          _scoreBar('Risco de Inadimplência Fiscal',
              pred.riscoInadimplencia, NexusTheme.amber400),
          const SizedBox(height: 8),
          Text(
            pred.diagnostico,
            style: const TextStyle(
                fontSize: 12, color: Colors.white, height: 1.4),
          ),
          if (pred.acoesRecomendadas.isNotEmpty) ...[
            const SizedBox(height: 10),
            const Text(
              'Ações Recomendadas:',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: NexusTheme.neonCyan,
              ),
            ),
            const SizedBox(height: 4),
            ...pred.acoesRecomendadas.map(
              (a) => Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('• ',
                        style: TextStyle(color: NexusTheme.neonCyan)),
                    Expanded(
                      child: Text(
                        a,
                        style: const TextStyle(
                            fontSize: 11.5, color: NexusTheme.slate300),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _scoreBar(String label, double score, Color color) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label, style: const TextStyle(fontSize: 11.5)),
              Text(
                '${score.toStringAsFixed(1)}%',
                style: TextStyle(
                    fontSize: 12, fontWeight: FontWeight.w900, color: color),
              ),
            ],
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: LinearProgressIndicator(
              value: (score / 100.0).clamp(0.0, 1.0),
              minHeight: 7,
              backgroundColor: NexusTheme.slate950,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
