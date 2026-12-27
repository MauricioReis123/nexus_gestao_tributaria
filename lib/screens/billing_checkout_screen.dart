import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../config/nexus_theme.dart';
import '../services/auth_service.dart';
import '../services/formularios_service.dart';
import '../services/i18n_service.dart';
import '../services/inteligence_hardwares_service.dart';
import '../services/mercadopago_service.dart';
import '../services/pdf_service.dart';

/// Tela Integrada de Cobrança Tributária, Pix QR/Copia-e-Cola MercadoPago,
/// Atualização Legal (SELIC + Multa), Split de Parceiros e Simulador de Parcelamentos PGFN.
class NexusBillingCheckoutScreen extends StatefulWidget {
  final String? initialDescription;
  final double? initialAmount;

  const NexusBillingCheckoutScreen({
    super.key,
    this.initialDescription,
    this.initialAmount,
  });

  @override
  State<NexusBillingCheckoutScreen> createState() =>
      _NexusBillingCheckoutScreenState();
}

class _NexusBillingCheckoutScreenState
    extends State<NexusBillingCheckoutScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _descCtrl;
  late final TextEditingController _amountCtrl;
  final _cpfCnpjCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _daysOverdueCtrl = TextEditingController(text: '0');
  final _partnerPixCtrl = TextEditingController();

  double _splitEscritorioPct = 85.0;
  int _installmentsCount = 12;
  bool _applyPgfnDiscount = true;
  bool _generating = false;
  Map<String, dynamic>? _lastPixResult;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _descCtrl = TextEditingController(
      text: widget.initialDescription ??
          'Honorários de Recuperação / Guia Tributária',
    );
    _amountCtrl = TextEditingController(
      text: (widget.initialAmount ?? 1500.0).toStringAsFixed(2),
    );
    final email = NexusAuthService.instance.currentSession?.email ?? '';
    _emailCtrl.text =
        email.isNotEmpty ? email : 'financeiro@nexustributario.com.br';
    NexusMercadoPagoService.instance.initCharges();
    NexusMercadoPagoService.instance.syncLiveSelicRate();
  }

  @override
  void dispose() {
    _descCtrl.dispose();
    _amountCtrl.dispose();
    _cpfCnpjCtrl.dispose();
    _emailCtrl.dispose();
    _daysOverdueCtrl.dispose();
    _partnerPixCtrl.dispose();
    super.dispose();
  }

  double get _baseAmount =>
      double.tryParse(_amountCtrl.text.replaceAll(',', '.')) ?? 0.0;
  int get _daysOverdue => int.tryParse(_daysOverdueCtrl.text.trim()) ?? 0;

  Future<void> _generatePix() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _generating = true;
      _statusMessage = null;
    });

    try {
      final mp = NexusMercadoPagoService.instance;
      final legal = mp.calculateLegalUpdate(
        originalAmount: _baseAmount,
        daysOverdue: _daysOverdue,
      );
      final res = await mp.generatePixCharge(
        valor: legal['original'] ?? _baseAmount,
        multa: legal['multa'] ?? 0.0,
        correcaoSelic: legal['juros_selic'] ?? 0.0,
        cpfCnpj: _cpfCnpjCtrl.text.trim(),
        email: _emailCtrl.text.trim(),
        descricao: _descCtrl.text.trim(),
        splitEscritorioPct: _splitEscritorioPct,
        parceiroChavePix: _partnerPixCtrl.text.trim(),
      );

      if (!mounted) return;
      if (res['sucesso'] == true) {
        setState(() {
          _lastPixResult = res;
          _statusMessage =
              'Pix gerado e registrado na régua de cobrança (${res['referencia'] ?? ''}).';
        });
      } else {
        setState(() {
          _statusMessage =
              (res['message'] ?? 'Não foi possível gerar a cobrança.')
                  .toString();
        });
      }
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Future<void> _verifyLastPixStatus() async {
    final ref = (_lastPixResult?['referencia'] ?? '').toString();
    if (ref.isEmpty) return;
    setState(() => _generating = true);
    try {
      final mpId = (_lastPixResult?['mp_payment_id'] ?? '').toString();
      final res = await NexusMercadoPagoService.instance.checkChargeStatus(
        referencia: ref,
        mpPaymentId: mpId,
      );
      if (!mounted) return;
      setState(() {
        if (res['sucesso'] == true) {
          _lastPixResult = {...?_lastPixResult, ...res};
          _statusMessage =
              'Status atualizado MercadoPago: ${res['status'] ?? 'AGUARDANDO_PAGAMENTO'}';
        } else {
          _statusMessage = (res['message'] ?? 'Status pendente de confirmação.').toString();
        }
      });
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Future<void> _openCheckoutLink() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _generating = true);
    try {
      final mp = NexusMercadoPagoService.instance;
      final legal = mp.calculateLegalUpdate(
        originalAmount: _baseAmount,
        daysOverdue: _daysOverdue,
      );
      final res = await mp.generateCheckoutLink(
        titulo: _descCtrl.text.trim(),
        valor: legal['total_atualizado'] ?? _baseAmount,
        emailComprador: _emailCtrl.text.trim(),
      );
      final url = (res['init_point'] ?? '').toString();
      if (url.isNotEmpty) {
        final uri = Uri.tryParse(url);
        if (uri != null) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        }
      } else if (mounted) {
        setState(() {
          _statusMessage = (res['message'] ??
                  'Link de checkout registrado — configure o Access Token MercadoPago no painel para abrir o checkout.')
              .toString();
        });
      }
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        NexusMercadoPagoService.instance,
        NexusI18nService.instance,
      ]),
      builder: (context, _) {
        final mp = NexusMercadoPagoService.instance;
        final i18n = NexusI18nService.instance;
        final legal = mp.calculateLegalUpdate(
          originalAmount: _baseAmount,
          daysOverdue: _daysOverdue,
        );
        final totalUpdated = legal['total_atualizado'] ?? _baseAmount;
        final escritorioShare = totalUpdated * (_splitEscritorioPct / 100.0);
        final parceiroShare = totalUpdated - escritorioShare;
        final installments = mp.simulateTaxInstallments(
          totalDebt: totalUpdated > 0 ? totalUpdated : 1000.0,
          principalDebt: _baseAmount > 0 ? _baseAmount : 650.0,
          installments: _installmentsCount,
          applyTransacaoDiscount: _applyPgfnDiscount,
        );

        return Scaffold(
          backgroundColor: NexusTheme.bgDark,
          appBar: AppBar(
            title: const Text(
              'Pix, Boletos, Régua & Split',
              style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.all(14),
            children: [
              // Formulário de Cobrança + Reajuste Legal + Split
              Container(
                padding: const EdgeInsets.all(16),
                decoration: NexusTheme.neonCardDecoration(active: true),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Emissão Automatizada MercadoPago + Split',
                        style: TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w900),
                      ),
                      const SizedBox(height: 12),
                      NexusFormulariosService.buildNeonTextField(
                        controller: _descCtrl,
                        label: 'Descrição da Guia / Honorário',
                        icon: Icons.receipt_long_rounded,
                        validator: (v) => NexusFormulariosService.requiredField(
                            v,
                            label: 'Descrição'),
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: NexusFormulariosService.buildNeonTextField(
                              controller: _amountCtrl,
                              label: 'Valor Base (R\$)',
                              icon: Icons.attach_money_rounded,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              validator: (v) {
                                final val = double.tryParse(
                                    (v ?? '').replaceAll(',', '.'));
                                if (val == null || val <= 0) {
                                  return 'Valor inválido';
                                }
                                return null;
                              },
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: NexusFormulariosService.buildNeonTextField(
                              controller: _daysOverdueCtrl,
                              label: 'Dias em Atraso',
                              icon: Icons.calendar_today_rounded,
                              keyboardType: TextInputType.number,
                            ),
                          ),
                        ],
                      ),
                      NexusFormulariosService.buildNeonTextField(
                        controller: _cpfCnpjCtrl,
                        label: 'CPF ou CNPJ do Pagador',
                        icon: Icons.badge_outlined,
                        keyboardType: TextInputType.number,
                        validator: NexusFormulariosService.cpfOrCnpjValidator,
                      ),
                      NexusFormulariosService.buildNeonTextField(
                        controller: _emailCtrl,
                        label: 'E-mail do Pagador (Régua Automática)',
                        icon: Icons.email_outlined,
                        keyboardType: TextInputType.emailAddress,
                      ),

                      // Preview Reajuste Legal Automático
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: NexusTheme.slate950,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: NexusTheme.slate800),
                        ),
                        child: Column(
                          children: [
                            _lineRow('Principal',
                                i18n.formatMoneyFromBrl(_baseAmount)),
                            _lineRow(
                                'Multa Legal (0,33%/dia até 20%)',
                                i18n.formatMoneyFromBrl(
                                    legal['multa'] ?? 0.0)),
                            _lineRow(
                                'Juros / Correção SELIC (${mp.liveMonthlySelicPct.toStringAsFixed(2)}%/mês)',
                                i18n.formatMoneyFromBrl(
                                    legal['juros_selic'] ?? 0.0)),
                            const Divider(color: NexusTheme.slate800),
                            _lineRow(
                              'Total Atualizado',
                              i18n.formatMoneyFromBrl(totalUpdated),
                              highlight: true,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Régua de Repasse / Split Automático
                      Text(
                        'Split Automático: Escritório ${_splitEscritorioPct.toStringAsFixed(0)}% (${i18n.formatMoneyFromBrl(escritorioShare)}) · Parceiro ${(100 - _splitEscritorioPct).toStringAsFixed(0)}% (${i18n.formatMoneyFromBrl(parceiroShare)})',
                        style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: NexusTheme.neonCyan),
                      ),
                      Slider(
                        value: _splitEscritorioPct,
                        min: 50,
                        max: 100,
                        divisions: 10,
                        activeColor: NexusTheme.neonCyan,
                        onChanged: (v) {
                          setState(() => _splitEscritorioPct = v);
                        },
                      ),
                      if (_splitEscritorioPct < 100)
                        NexusFormulariosService.buildNeonTextField(
                          controller: _partnerPixCtrl,
                          label: 'Chave Pix do Parceiro (para repasse)',
                          icon: Icons.account_balance_wallet_outlined,
                        ),

                      if (_statusMessage != null) ...[
                        Text(
                          _statusMessage!,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: NexusTheme.neonEmerald,
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                      Row(
                        children: [
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: _generating ? null : _generatePix,
                              icon: const Icon(Icons.qr_code_rounded, size: 17),
                              label: Text(
                                _generating ? 'GERANDO...' : 'GERAR PIX QR',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed:
                                  _generating ? null : _openCheckoutLink,
                              icon: const Icon(Icons.credit_card_rounded,
                                  size: 17, color: NexusTheme.neonCyan),
                              label: const Text(
                                'Cartão / Boleto',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),

              if (_lastPixResult != null) ...[
                const SizedBox(height: 14),
                _buildPixResultCard(_lastPixResult!, i18n),
              ],

              const SizedBox(height: 14),
              // Simulador de Parcelamento Fiscal / Transação PGFN
              Container(
                padding: const EdgeInsets.all(16),
                decoration: NexusTheme.neonCardDecoration(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Simulador de Parcelamento & Transação PGFN',
                      style: TextStyle(
                          fontWeight: FontWeight.w900, fontSize: 14.5),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      activeColor: NexusTheme.neonEmerald,
                      value: _applyPgfnDiscount,
                      title: const Text(
                        'Aplicar redução Transação Tributária PGFN',
                        style: TextStyle(fontSize: 12.5),
                      ),
                      onChanged: (v) => setState(() => _applyPgfnDiscount = v),
                    ),
                    Row(
                      children: [
                        const Expanded(
                          child: Text('Quantidade de Parcelas:',
                              style: TextStyle(fontSize: 12)),
                        ),
                        DropdownButton<int>(
                          value: _installmentsCount,
                          dropdownColor: NexusTheme.bgCard,
                          items: const [6, 12, 24, 36, 60, 120]
                              .map((n) => DropdownMenuItem(
                                    value: n,
                                    child: Text('${n}x mensais'),
                                  ))
                              .toList(),
                          onChanged: (n) {
                            if (n != null) {
                              setState(() => _installmentsCount = n);
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (installments.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text(
                          'Cronograma real: ${installments.length}x (parcela mínima legal R\$ 100,00)',
                          style: const TextStyle(
                              fontSize: 11, color: NexusTheme.neonEmerald),
                        ),
                      ),
                      ...installments.take(6).map(
                            (p) => Padding(
                              padding: const EdgeInsets.only(bottom: 5),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    'Parcela ${p['parcela']}/${p['total_parcelas'] ?? _installmentsCount} · Venc. ${p['vencimento']}',
                                    style: const TextStyle(
                                        fontSize: 11.5,
                                        color: NexusTheme.slate300),
                                  ),
                                  Text(
                                    i18n.formatMoneyFromBrl(
                                        (p['valor'] as num).toDouble()),
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: NexusTheme.neonCyan,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                    ],
                  ],
                ),
              ),

              if (mp.charges.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  'Cobranças Emitidas (${mp.charges.length})',
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 8),
                ...mp.charges.take(6).map(
                      (c) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: NexusTheme.neonCardDecoration(),
                          child: Row(
                            children: [
                              const Icon(Icons.pix_rounded,
                                  color: NexusTheme.neonEmerald, size: 20),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      (c['descricao'] ??
                                              c['referencia'] ??
                                              'Cobrança Pix')
                                          .toString(),
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 12.5),
                                    ),
                                    Text(
                                      'Ref: ${c['referencia'] ?? ''} · ${c['status'] ?? 'AGUARDANDO'}',
                                      style: const TextStyle(
                                          fontSize: 10.5,
                                          color: NexusTheme.slate400),
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                i18n.formatMoneyFromBrl(
                                    ((c['valor_final'] ?? 0) as num)
                                        .toDouble()),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w900,
                                  color: NexusTheme.neonEmerald,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildPixResultCard(
      Map<String, dynamic> pix, NexusI18nService i18n) {
    final code = (pix['pix_copia_cola'] ?? '').toString();
    final qrB64 = (pix['pix_qr_code_base64'] ?? '').toString();
    final finalVal = ((pix['valor_final'] ?? 0) as num).toDouble();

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
              const Icon(Icons.qr_code_2_rounded,
                  color: NexusTheme.neonEmerald),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Pix Pronto · ${i18n.formatMoneyFromBrl(finalVal)} (${pix['status'] ?? 'AGUARDANDO'})',
                  style: const TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 14,
                    color: NexusTheme.neonEmerald,
                  ),
                ),
              ),
            ],
          ),
          if (qrB64.isNotEmpty) ...[
            const SizedBox(height: 12),
            Center(
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Image.memory(
                  base64Decode(qrB64),
                  width: 150,
                  height: 150,
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: NexusTheme.slate950,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: NexusTheme.slate800),
            ),
            child: SelectableText(
              code,
              style: NexusTheme.monoStyle(fontSize: 10.5, color: Colors.white),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: code));
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                      content: Text('Código Pix Copia e Cola copiado!')),
                );
              },
              icon: const Icon(Icons.copy_rounded, size: 16),
              label: const Text('COPIAR PIX COPIA E COLA'),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: _generating ? null : _verifyLastPixStatus,
                icon: const Icon(Icons.verified_rounded,
                    size: 16, color: NexusTheme.neonEmerald),
                label: const Text('Verificar Pagamento'),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  final bytes =
                      await NexusPdfService.instance.generateBillingReceiptPdf(
                    reference: (pix['referencia'] ?? 'PIX_NEXUS').toString(),
                    description: _descCtrl.text.trim(),
                    originalAmount: _baseAmount,
                    finalAmount: finalVal,
                    pixCopiaCola: code,
                    splitOfficePct: _splitEscritorioPct,
                    splitPartnerPct: 100 - _splitEscritorioPct,
                  );
                  if (!mounted) return;
                  await NexusPdfService.instance.openPdfPreviewModal(
                    context,
                    title: 'Recibo Pix ${pix['referencia'] ?? ''}',
                    pdfBytes: bytes,
                    category: 'RECIBO_PIX_GUIA',
                  );
                },
                icon: const Icon(Icons.picture_as_pdf_rounded,
                    size: 16, color: NexusTheme.neonCyan),
                label: const Text('Recibo PDF'),
              ),
              NexusSendToPrintButton(
                documentTitle: 'Recibo Pix ${pix['referencia'] ?? ''}',
                pdfBuilder: () =>
                    NexusPdfService.instance.generateBillingReceiptPdf(
                  reference: (pix['referencia'] ?? 'PIX_NEXUS').toString(),
                  description: _descCtrl.text.trim(),
                  originalAmount: _baseAmount,
                  finalAmount: finalVal,
                  pixCopiaCola: code,
                  splitOfficePct: _splitEscritorioPct,
                  splitPartnerPct: 100 - _splitEscritorioPct,
                ),
                summaryText:
                    '${_descCtrl.text.trim()} | Valor: R\$ ${finalVal.toStringAsFixed(2)} | Pix: $code',
                compact: true,
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  final bytes =
                      await NexusPdfService.instance.generateBillingReceiptPdf(
                    reference: (pix['referencia'] ?? 'PIX_NEXUS').toString(),
                    description: _descCtrl.text.trim(),
                    originalAmount: _baseAmount,
                    finalAmount: finalVal,
                    pixCopiaCola: code,
                    splitOfficePct: _splitEscritorioPct,
                    splitPartnerPct: 100 - _splitEscritorioPct,
                  );
                  await NexusPdfService.instance.sharePdfFileNative(
                    bytes,
                    'Recibo_${pix['referencia'] ?? 'Nexus'}.pdf',
                    text: 'Recibo Pix Copia e Cola: $code',
                  );
                },
                icon: const Icon(Icons.share_rounded,
                    size: 16, color: NexusTheme.neonEmerald),
                label: const Text('Compartilhar com...'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _lineRow(String label, String val, {bool highlight = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: highlight ? 13 : 11.5,
              fontWeight: highlight ? FontWeight.w900 : FontWeight.w500,
              color: highlight ? Colors.white : NexusTheme.slate400,
            ),
          ),
          Text(
            val,
            style: TextStyle(
              fontSize: highlight ? 14 : 12,
              fontWeight: FontWeight.w900,
              color: highlight ? NexusTheme.neonEmerald : Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}
