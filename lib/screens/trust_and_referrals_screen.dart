import 'package:flutter/material.dart';
import '../config/nexus_theme.dart';
import '../services/compilance_service.dart';
import '../services/formularios_service.dart';
import '../services/i18n_service.dart';
import '../services/inteligence_hardwares_service.dart';
import '../services/inteligence_marketing_service.dart';
import '../services/pdf_service.dart';
import '../services/tax_core_service.dart';

/// Central de Assinatura Eletrônica (ICP-Brasil/eIDAS/ESIGN),
/// Registro de Garantias & Compensações Fiscais (PER/DCOMP) e Programa de Indicações.
class NexusTrustAndReferralsScreen extends StatefulWidget {
  final String? initialTitle;

  const NexusTrustAndReferralsScreen({
    super.key,
    this.initialTitle,
  });

  @override
  State<NexusTrustAndReferralsScreen> createState() =>
      _NexusTrustAndReferralsScreenState();
}

class _NexusTrustAndReferralsScreenState
    extends State<NexusTrustAndReferralsScreen> {
  String _section = 'ASSINATURA'; // ASSINATURA | COMPENSACAO | INDICACAO
  bool _submitting = false;
  String? _resultMessage;
  String? _resultDetail;

  // Assinatura Eletrônica
  late final TextEditingController _contractTitleCtrl;
  final _signerNameCtrl = TextEditingController();
  final _signerDocCtrl = TextEditingController();
  final _feeAmountCtrl = TextEditingController(text: '2500');
  final _successPctCtrl = TextEditingController(text: '20');

  // Compensações & Garantias
  final _procNumberCtrl = TextEditingController();
  final _origTaxCtrl = TextEditingController(text: 'PIS/COFINS');
  final _destTaxCtrl = TextEditingController(text: 'IRPJ/CSLL');
  final _creditValCtrl = TextEditingController(text: '45000');
  final _usedValCtrl = TextEditingController(text: '12000');
  String _compType = 'PER_DCOMP';

  // Indicações
  final _refNameCtrl = TextEditingController();
  final _refCnpjCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _contractTitleCtrl = TextEditingController(
      text: widget.initialTitle ??
          'Contrato de Consultoria Tributária & Procuração Eletrônica',
    );
  }

  @override
  void dispose() {
    _contractTitleCtrl.dispose();
    _signerNameCtrl.dispose();
    _signerDocCtrl.dispose();
    _feeAmountCtrl.dispose();
    _successPctCtrl.dispose();
    _procNumberCtrl.dispose();
    _origTaxCtrl.dispose();
    _destTaxCtrl.dispose();
    _creditValCtrl.dispose();
    _usedValCtrl.dispose();
    _refNameCtrl.dispose();
    _refCnpjCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitSignature() async {
    if (_signerNameCtrl.text.trim().isEmpty ||
        _signerDocCtrl.text.trim().length < 6) {
      setState(() => _resultMessage =
          'Informe nome completo e CPF/CNPJ válido do assinante.');
      return;
    }
    setState(() {
      _submitting = true;
      _resultMessage = null;
      _resultDetail = null;
    });
    try {
      final standard = NexusComplianceService.instance.activeSignatureStandard;
      final res = await NexusTaxCoreService.instance.signElectronicContract(
        titulo: _contractTitleCtrl.text.trim(),
        assinanteNome: _signerNameCtrl.text.trim(),
        assinanteDoc: _signerDocCtrl.text.trim(),
        valorHonorarios: double.tryParse(_feeAmountCtrl.text) ?? 0.0,
        percentualExito: double.tryParse(_successPctCtrl.text) ?? 20.0,
        padraoLegal: standard,
      );
      if (!mounted) return;
      setState(() {
        _resultMessage = res['sucesso'] == true
            ? 'Assinatura eletrônica registrada ($standard)!'
            : (res['message'] ?? 'Salvo na fila offline para envio.');
        _resultDetail = res['assinatura_hash'] != null
            ? 'Hash Auditoria: ${res['assinatura_hash']}'
            : null;
      });
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _submitCompensation() async {
    setState(() {
      _submitting = true;
      _resultMessage = null;
      _resultDetail = null;
    });
    try {
      final credit = double.tryParse(_creditValCtrl.text) ?? 0.0;
      final used = double.tryParse(_usedValCtrl.text) ?? 0.0;
      final res =
          await NexusTaxCoreService.instance.registerCompensationOrGuarantee(
        tipo: _compType,
        numeroProcesso: _procNumberCtrl.text.trim(),
        tributoOrigem: _origTaxCtrl.text.trim(),
        tributoDestino: _destTaxCtrl.text.trim(),
        valorCredito: credit,
        valorUtilizado: used,
      );
      if (!mounted) return;
      final saldo = (res['saldo_remanescente'] as num?)?.toDouble() ??
          (credit - used).clamp(0.0, double.infinity);
      setState(() {
        _resultMessage = res['sucesso'] == true
            ? 'Compensação / Garantia protocolada!'
            : 'Registrado em fila offline para sincronia.';
        _resultDetail =
            'Saldo remanescente: ${NexusI18nService.instance.formatMoneyFromBrl(saldo)}';
      });
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _submitReferral() async {
    if (_refNameCtrl.text.trim().isEmpty) {
      setState(() => _resultMessage = 'Informe o nome da empresa indicada.');
      return;
    }
    setState(() {
      _submitting = true;
      _resultMessage = null;
      _resultDetail = null;
    });
    try {
      final res = await NexusTaxCoreService.instance.registerReferral(
        indicadoNome: _refNameCtrl.text.trim(),
        indicadoCnpj: _refCnpjCtrl.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _resultMessage = res['sucesso'] == true
            ? 'Indicação qualificada no programa de parceiros!'
            : 'Indicação salva para sincronização.';
        _resultDetail = res['codigo_convite'] != null
            ? 'Código de Convite: ${res['codigo_convite']}'
            : null;
      });
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final comp = NexusComplianceService.instance;
    return Scaffold(
      backgroundColor: NexusTheme.bgDark,
      appBar: AppBar(
        title: const Text(
          'Assinaturas, Garantias & Indicações',
          style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15.5),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'ASSINATURA', label: Text('Assinar')),
              ButtonSegment(value: 'COMPENSACAO', label: Text('PER/DCOMP')),
              ButtonSegment(value: 'INDICACAO', label: Text('Indicar')),
            ],
            selected: {_section},
            onSelectionChanged: (s) {
              setState(() {
                _section = s.first;
                _resultMessage = null;
                _resultDetail = null;
              });
            },
          ),
          const SizedBox(height: 14),
          if (_section == 'ASSINATURA') _buildSignatureCard(comp),
          if (_section == 'COMPENSACAO') _buildCompensationCard(),
          if (_section == 'INDICACAO') _buildReferralCard(),
          if (_resultMessage != null) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: NexusTheme.neonCardDecoration(
                active: true,
                accent: NexusTheme.neonEmerald,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _resultMessage!,
                    style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      color: NexusTheme.neonEmerald,
                    ),
                  ),
                  if (_resultDetail != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      _resultDetail!,
                      style: NexusTheme.monoStyle(
                        fontSize: 11,
                        color: NexusTheme.neonCyan,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSignatureCard(NexusComplianceService comp) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: NexusTheme.neonCardDecoration(active: true),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Assinatura Eletrônica (${comp.activeSignatureStandard})',
            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5),
          ),
          const SizedBox(height: 12),
          NexusFormulariosService.buildNeonTextField(
            controller: _contractTitleCtrl,
            label: 'Título do Termo / Contrato / Procuração',
            icon: Icons.description_outlined,
          ),
          NexusFormulariosService.buildNeonTextField(
            controller: _signerNameCtrl,
            label: 'Nome Completo do Assinante',
            icon: Icons.person_outline_rounded,
          ),
          NexusFormulariosService.buildNeonTextField(
            controller: _signerDocCtrl,
            label: 'CPF / Documento Legal do Assinante',
            icon: Icons.badge_outlined,
            keyboardType: TextInputType.number,
          ),
          Row(
            children: [
              Expanded(
                child: NexusFormulariosService.buildNeonTextField(
                  controller: _feeAmountCtrl,
                  label: 'Honorário Fixo (R\$)',
                  icon: Icons.payments_outlined,
                  keyboardType: TextInputType.number,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: NexusFormulariosService.buildNeonTextField(
                  controller: _successPctCtrl,
                  label: 'Êxito (%)',
                  icon: Icons.percent_rounded,
                  keyboardType: TextInputType.number,
                ),
              ),
            ],
          ),
          SizedBox(
            width: double.infinity,
            height: 46,
            child: ElevatedButton.icon(
              onPressed: _submitting ? null : _submitSignature,
              icon: const Icon(Icons.draw_rounded, size: 17),
              label: Text(
                _submitting
                    ? 'ASSINANDO...'
                    : 'ASSINAR COM TRILHA DE AUDITORIA',
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () async {
                  final bytes =
                      await NexusPdfService.instance.generateContractPdf(
                    title: _contractTitleCtrl.text.trim(),
                    signerName: _signerNameCtrl.text.trim().isEmpty
                        ? 'Representante Legal'
                        : _signerNameCtrl.text.trim(),
                    signerDoc: _signerDocCtrl.text.trim().isEmpty
                        ? '000.000.000-00'
                        : _signerDocCtrl.text.trim(),
                    legalStandard: comp.activeSignatureStandard,
                    auditHash: _resultDetail ?? 'PENDING_HASH_AUDIT',
                    feeValue: double.tryParse(_feeAmountCtrl.text) ?? 0.0,
                    successPct: double.tryParse(_successPctCtrl.text) ?? 20.0,
                  );
                  if (!mounted) return;
                  await NexusPdfService.instance.openPdfPreviewModal(
                    context,
                    title: _contractTitleCtrl.text.trim(),
                    pdfBytes: bytes,
                    category: 'CONTRATO_PROCURACAO',
                  );
                },
                icon: const Icon(Icons.picture_as_pdf_rounded,
                    size: 16, color: NexusTheme.neonCyan),
                label: const Text('Contrato PDF'),
              ),
              NexusSendToPrintButton(
                documentTitle: _contractTitleCtrl.text.trim(),
                pdfBuilder: () => NexusPdfService.instance.generateContractPdf(
                  title: _contractTitleCtrl.text.trim(),
                  signerName: _signerNameCtrl.text.trim().isEmpty
                      ? 'Representante Legal'
                      : _signerNameCtrl.text.trim(),
                  signerDoc: _signerDocCtrl.text.trim().isEmpty
                      ? '000.000.000-00'
                      : _signerDocCtrl.text.trim(),
                  legalStandard: comp.activeSignatureStandard,
                  auditHash: _resultDetail ?? 'PENDING_HASH_AUDIT',
                  feeValue: double.tryParse(_feeAmountCtrl.text) ?? 0.0,
                  successPct: double.tryParse(_successPctCtrl.text) ?? 20.0,
                ),
                compact: true,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCompensationCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: NexusTheme.neonCardDecoration(active: true),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Garantias, Depósitos & Compensações PER/DCOMP',
            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: _compType,
            dropdownColor: NexusTheme.bgCard,
            decoration: const InputDecoration(labelText: 'Tipo de Registro'),
            items: const [
              DropdownMenuItem(
                  value: 'PER_DCOMP', child: Text('PER/DCOMP Web')),
              DropdownMenuItem(
                  value: 'GARANTIA_SEGURO',
                  child: Text('Seguro Garantia Judicial')),
              DropdownMenuItem(
                  value: 'DEPOSITO_JUDICIAL',
                  child: Text('Depósito Judicial / Extrajudicial')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _compType = v);
            },
          ),
          const SizedBox(height: 12),
          NexusFormulariosService.buildNeonTextField(
            controller: _procNumberCtrl,
            label: 'Número PER/DCOMP ou Processo',
            icon: Icons.folder_open_rounded,
          ),
          Row(
            children: [
              Expanded(
                child: NexusFormulariosService.buildNeonTextField(
                  controller: _origTaxCtrl,
                  label: 'Tributo Origem',
                  icon: Icons.arrow_upward_rounded,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: NexusFormulariosService.buildNeonTextField(
                  controller: _destTaxCtrl,
                  label: 'Tributo Destino',
                  icon: Icons.arrow_downward_rounded,
                ),
              ),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: NexusFormulariosService.buildNeonTextField(
                  controller: _creditValCtrl,
                  label: 'Crédito Apurado (R\$)',
                  icon: Icons.account_balance_rounded,
                  keyboardType: TextInputType.number,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: NexusFormulariosService.buildNeonTextField(
                  controller: _usedValCtrl,
                  label: 'Utilizado (R\$)',
                  icon: Icons.check_circle_outline_rounded,
                  keyboardType: TextInputType.number,
                ),
              ),
            ],
          ),
          SizedBox(
            width: double.infinity,
            height: 46,
            child: ElevatedButton.icon(
              onPressed: _submitting ? null : _submitCompensation,
              icon: const Icon(Icons.verified_rounded, size: 17),
              label: Text(
                _submitting
                    ? 'REGISTRANDO...'
                    : 'PROTOCOLAR COMPENSAÇÃO / GARANTIA',
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReferralCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: NexusTheme.neonCardDecoration(active: true),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Programa de Indicações & Bônus de Parceiros',
            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5),
          ),
          const SizedBox(height: 6),
          const Text(
            'Indique empresas ou escritórios e receba comissão automática via Split Nexus.',
            style: TextStyle(fontSize: 11.5, color: NexusTheme.slate400),
          ),
          const SizedBox(height: 12),
          NexusFormulariosService.buildNeonTextField(
            controller: _refNameCtrl,
            label: 'Nome / Razão Social da Empresa Indicada',
            icon: Icons.business_center_rounded,
          ),
          NexusFormulariosService.buildNeonTextField(
            controller: _refCnpjCtrl,
            label: 'CNPJ da Empresa Indicada (Opcional)',
            icon: Icons.numbers_rounded,
            keyboardType: TextInputType.number,
          ),
          SizedBox(
            width: double.infinity,
            height: 46,
            child: ElevatedButton.icon(
              onPressed: _submitting ? null : _submitReferral,
              icon: const Icon(Icons.share_rounded, size: 17),
              label: Text(
                _submitting ? 'ENVIANDO...' : 'GERAR CONVITE E REGISTRAR',
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () {
                NexusMultichannelMarketingSheet.show(
                  context,
                  initialTitle:
                      'Indicação Parceiro Nexus · Gestão Tributária Automática',
                  initialDescription:
                      'Reduza impostos e automatize recuperação de créditos com o Nexus Gestão Tributária.',
                  initialSegment: MarketingSegment.institutional,
                  sourceOwner: 'client_user',
                );
              },
              icon: const Icon(Icons.campaign_rounded,
                  size: 16, color: NexusTheme.neonEmerald),
              label: const Text('Divulgação Multicanal & Compartilhar com...'),
            ),
          ),
        ],
      ),
    );
  }
}
