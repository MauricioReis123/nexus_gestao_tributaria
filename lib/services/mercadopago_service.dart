import 'dart:async';
import 'package:flutter/foundation.dart';
import '../config/nexus_contracts.dart';
import '../models/nexus_models.dart';
import 'backends_service.dart';
import 'entitlements_and_billing_service.dart';
import 'sql_service.dart';

/// Serviço Integrado de Pagamentos MercadoPago, Pix QR/Copia-e-Cola, Boletos,
/// Régua Automática de Cobrança, Atualização Legal (SELIC/Multa/Juros) e Split de Parceiros.
class NexusMercadoPagoService extends ChangeNotifier {
  NexusMercadoPagoService._();
  static final NexusMercadoPagoService instance =
      NexusMercadoPagoService._();

  final List<Map<String, dynamic>> _charges = [];
  bool _chargesLoaded = false;
  double _liveMonthlySelicPct = 0.97;
  String _selicSource = 'BCB_SGS_4390_PADRAO';
  String _selicReferenceDate = '';

  List<Map<String, dynamic>> get charges => List.unmodifiable(_charges);
  double get liveMonthlySelicPct => _liveMonthlySelicPct;
  String get selicSource => _selicSource;
  String get selicReferenceDate => _selicReferenceDate;

  Future<void> initCharges() async {
    if (_chargesLoaded) return;
    _chargesLoaded = true;
    try {
      final rows = await NexusSqlService.instance.listPixCharges(limit: 40);
      _charges
        ..clear()
        ..addAll(rows);
      notifyListeners();
    } catch (_) {}
  }

  Future<double> syncLiveSelicRate({bool forceRefresh = false}) async {
    final res = await NexusBackendsService.instance
        .fetchSelicMonthlyRate(forceRefresh: forceRefresh);
    _liveMonthlySelicPct = res.monthlyPct;
    _selicSource = res.source;
    _selicReferenceDate = res.referenceDate;
    notifyListeners();
    return _liveMonthlySelicPct;
  }

  /// Gera Payload BR Code Pix EMVCo completo com CRC16-CCITT (0x1021, init 0xFFFF)
  static String buildEmvPixPayload({
    required String pixKey,
    required double amount,
    required String txId,
    String merchantName = 'NEXUS TRIBUTARIO',
    String merchantCity = 'SAO PAULO',
  }) {
    String tlv(String id, String value) {
      final len = value.length.toString().padLeft(2, '0');
      return '$id$len$value';
    }

    String cleanAscii(String input, int maxLen) {
      final ascii = input
          .toUpperCase()
          .replaceAll(RegExp(r'[^A-Z0-9\s\-\.]'), '')
          .trim();
      if (ascii.isEmpty) return 'NEXUS';
      return ascii.length > maxLen ? ascii.substring(0, maxLen) : ascii;
    }

    final safeKey = pixKey.trim().isNotEmpty ? pixKey.trim() : '00000000000191';
    final gui = tlv('00', 'br.gov.bcb.pix');
    final keyField = tlv('01', safeKey.length > 77 ? safeKey.substring(0, 77) : safeKey);
    final merchantAccount = tlv('26', '$gui$keyField');

    final safeTx = txId.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');
    final finalTx = (safeTx.isEmpty ? 'NEXUS001' : safeTx);
    final txSub = tlv('05', finalTx.length > 25 ? finalTx.substring(0, 25) : finalTx);

    final amountStr = amount > 0 ? amount.toStringAsFixed(2) : '0.01';
    final basePayload = [
      tlv('00', '01'),
      merchantAccount,
      tlv('52', '0000'),
      tlv('53', '986'),
      tlv('54', amountStr),
      tlv('58', 'BR'),
      tlv('59', cleanAscii(merchantName, 25)),
      tlv('60', cleanAscii(merchantCity, 15)),
      tlv('62', txSub),
      '6304',
    ].join();

    int crc = 0xFFFF;
    for (final codeUnit in basePayload.codeUnits) {
      crc ^= (codeUnit << 8);
      for (int i = 0; i < 8; i++) {
        if ((crc & 0x8000) != 0) {
          crc = ((crc << 1) ^ 0x1021) & 0xFFFF;
        } else {
          crc = (crc << 1) & 0xFFFF;
        }
      }
    }
    final crcHex = crc.toRadixString(16).toUpperCase().padLeft(4, '0');
    return '$basePayload$crcHex';
  }

  /// Recalcula guia/honorário em atraso aplicando multa (máx 20% / 0,33% dia) e SELIC acumulada oficial
  Map<String, double> calculateLegalUpdate({
    required double originalAmount,
    required int daysOverdue,
    double? monthlySelicPct,
  }) {
    final effectiveSelic = monthlySelicPct ?? _liveMonthlySelicPct;
    if (daysOverdue <= 0) {
      return {
        'original': originalAmount,
        'multa': 0.0,
        'juros_selic': 0.0,
        'selic_mensal_pct': effectiveSelic,
        'total_atualizado': originalAmount,
      };
    }
    final multaPct = (daysOverdue * 0.0033).clamp(0.0, 0.20);
    final selicPct = (daysOverdue / 30.0) * (effectiveSelic / 100.0);
    final multa = double.parse((originalAmount * multaPct).toStringAsFixed(2));
    final juros = double.parse((originalAmount * selicPct).toStringAsFixed(2));
    final total =
        double.parse((originalAmount + multa + juros).toStringAsFixed(2));

    return {
      'original': originalAmount,
      'multa': multa,
      'juros_selic': juros,
      'selic_mensal_pct': effectiveSelic,
      'total_atualizado': total,
    };
  }

  /// Gera Pix Copia e Cola / QR via PHP MercadoPago Gateway (ou fallback EMVCo CRC16 offline)
  Future<Map<String, dynamic>> generatePixCharge({
    int empresaId = 1,
    required double valor,
    required String cpfCnpj,
    required String email,
    required String descricao,
    String vencimentoIso = '',
    double juros = 0.0,
    double multa = 0.0,
    double correcaoSelic = 0.0,
    double splitEscritorioPct = 85.0,
    String parceiroChavePix = '',
  }) async {
    await initCharges();
    final gate = await NexusEntitlementsAndBillingService.instance
        .checkAndConsumeFeature('cobranca_pix');
    if (!gate.allowed) {
      return {'sucesso': false, 'message': gate.reason, 'upgrade_required': true};
    }

    final ref = 'NEX_${DateTime.now().millisecondsSinceEpoch}';
    final due = vencimentoIso.isNotEmpty
        ? vencimentoIso
        : DateTime.now()
            .add(const Duration(days: 3))
            .toIso8601String()
            .substring(0, 10);

    final res = await NexusBackendsService.instance.executar(
      targetMethod: NexusBackendMethods.cobrancaPixGerar,
      arguments: {
        'empresa_id': empresaId,
        'valor': valor,
        'juros': juros,
        'multa': multa,
        'correcao_selic': correcaoSelic,
        'cpf': cpfCnpj.replaceAll(RegExp(r'\D'), ''),
        'email': email,
        'descricao': descricao,
        'referencia': ref,
        'vencimento': due,
        'split_escritorio_pct': splitEscritorioPct,
        'split_parceiro_pct': 100.0 - splitEscritorioPct,
        'parceiro_chave_pix': parceiroChavePix,
      },
      queueIfOffline: true,
    );

    if (res['sucesso'] == true) {
      final enriched = <String, dynamic>{
        ...res,
        'empresa_id': empresaId,
        'descricao': res['descricao'] ?? descricao,
        'vencimento': res['vencimento'] ?? due,
        'valor_original': valor,
        'juros': juros,
        'multa': multa,
        'correcao_selic': correcaoSelic,
        'split_escritorio_pct': splitEscritorioPct,
        'split_parceiro_pct': 100.0 - splitEscritorioPct,
        'parceiro_chave_pix': parceiroChavePix,
      };
      await NexusSqlService.instance.savePixCharge(enriched);
      _charges.removeWhere((c) => c['referencia'] == enriched['referencia']);
      _charges.insert(0, enriched);
      notifyListeners();
      return enriched;
    }

    final total = double.parse((valor + juros + multa + correcaoSelic).toStringAsFixed(2));
    final emvPix = buildEmvPixPayload(
      pixKey: parceiroChavePix,
      amount: total,
      txId: ref,
    );
    final localCharge = {
      'sucesso': true,
      'empresa_id': empresaId,
      'referencia': ref,
      'descricao': descricao,
      'metodo': 'PIX',
      'valor_original': valor,
      'juros': juros,
      'multa': multa,
      'correcao_selic': correcaoSelic,
      'valor_final': total,
      'vencimento': due,
      'status': 'AGUARDANDO_PAGAMENTO',
      'pix_copia_cola': emvPix,
      'split_escritorio_pct': splitEscritorioPct,
      'split_parceiro_pct': 100.0 - splitEscritorioPct,
      'parceiro_chave_pix': parceiroChavePix,
      'split': {
        'escritorio_valor':
            double.parse((total * (splitEscritorioPct / 100)).toStringAsFixed(2)),
        'parceiro_valor': double.parse(
            (total * ((100 - splitEscritorioPct) / 100)).toStringAsFixed(2)),
      },
      'offline_fallback': true,
    };
    await NexusSqlService.instance.savePixCharge(localCharge);
    _charges.insert(0, localCharge);
    notifyListeners();
    return localCharge;
  }

  /// Gera Link de Checkout / Cartão / Boleto MercadoPago (aguarda confirmação real de pagamento)
  Future<Map<String, dynamic>> generateCheckoutLink({
    int empresaId = 1,
    required String titulo,
    required double valor,
    required String emailComprador,
    NexusPlanTier? targetPlanUpgrade,
    NexusBillingCycle billingCycle = NexusBillingCycle.mensal,
    bool unlockLiveAi = false,
  }) async {
    await initCharges();
    final ref = 'CHK_${DateTime.now().millisecondsSinceEpoch}';
    final res = await NexusBackendsService.instance.executar(
      targetMethod: NexusBackendMethods.cobrancaLinkGerar,
      arguments: {
        'empresa_id': empresaId,
        'titulo': titulo,
        'valor': valor,
        'email': emailComprador,
        'referencia': ref,
        if (targetPlanUpgrade != null) 'plano_codigo': targetPlanUpgrade.code,
        'ciclo_cobranca': billingCycle.code,
        'unlock_live_ai': unlockLiveAi ? 1 : 0,
      },
    );

    if (res['sucesso'] == true) {
      final chargeRecord = <String, dynamic>{
        'empresa_id': empresaId,
        'referencia': (res['referencia'] ?? ref).toString(),
        'descricao': titulo,
        'metodo': 'CHECKOUT_MP',
        'valor_original': valor,
        'valor_final': valor,
        'vencimento': DateTime.now()
            .add(const Duration(days: 3))
            .toIso8601String()
            .substring(0, 10),
        'status': (res['status'] ?? 'AGUARDANDO_PAGAMENTO').toString(),
        'link_pagamento': (res['init_point'] ?? '').toString(),
      };
      await NexusSqlService.instance.savePixCharge(chargeRecord);
      _charges.insert(0, chargeRecord);
      notifyListeners();
    }
    return res;
  }

  /// Verifica status real da cobrança no backend / MercadoPago e libera plano somente se PAGO/APPROVED
  Future<Map<String, dynamic>> checkChargeStatus({
    required String referencia,
    String mpPaymentId = '',
    NexusPlanTier? targetPlanUpgrade,
    NexusBillingCycle billingCycle = NexusBillingCycle.mensal,
    bool unlockLiveAi = false,
  }) async {
    final res = await NexusBackendsService.instance.executar(
      targetMethod: NexusBackendMethods.cobrancaStatusVerificar,
      arguments: {
        'referencia': referencia,
        if (mpPaymentId.isNotEmpty) 'mp_payment_id': mpPaymentId,
      },
    );
    if (res['sucesso'] == true) {
      final status = (res['status'] ?? 'AGUARDANDO_PAGAMENTO').toString();
      await NexusSqlService.instance.savePixCharge({
        'referencia': referencia,
        'status': status,
        'mp_payment_id': (res['mp_payment_id'] ?? mpPaymentId).toString(),
      });
      final idx = _charges.indexWhere((c) => c['referencia'] == referencia);
      if (idx >= 0) {
        _charges[idx] = {..._charges[idx], ...res, 'status': status};
      }
      if ((status == 'PAGO' || status == 'APPROVED') &&
          targetPlanUpgrade != null) {
        await NexusEntitlementsAndBillingService.instance
            .activatePaidPlanLocally(
          targetPlanUpgrade,
          billingCycle: billingCycle,
          unlockLiveAi: unlockLiveAi,
        );
      }
      notifyListeners();
    }
    return res;
  }

  /// Simulador completo de Parcelamento Fiscal / Transação PGFN (Lei 14.375/2022)
  /// Separa principal e encargos (multa/juros) e respeita parcela mínima legal de R$ 100,00.
  List<Map<String, dynamic>> simulateTaxInstallments({
    required double totalDebt,
    required int installments,
    double principalDebt = 0.0,
    double discountOnInterestPct = 65.0,
    bool applyTransacaoDiscount = true,
  }) {
    if (totalDebt <= 0) return const [];
    final safePrincipal = principalDebt > 0 && principalDebt <= totalDebt
        ? principalDebt
        : totalDebt * 0.65;
    final chargesPart = (totalDebt - safePrincipal).clamp(0.0, totalDebt);
    final effectiveTotal = applyTransacaoDiscount
        ? safePrincipal +
            (chargesPart * (1.0 - (discountOnInterestPct.clamp(0.0, 100.0) / 100.0)))
        : totalDebt;

    const double minParcelaBrl = 100.0;
    final maxAllowedByMin = (effectiveTotal / minParcelaBrl).floor().clamp(1, 120);
    final requestedN = installments.clamp(1, 120);
    final actualN = requestedN > maxAllowedByMin ? maxAllowedByMin : requestedN;
    final perMonth = effectiveTotal / actualN;

    return List.generate(
      actualN,
      (idx) => {
        'parcela': idx + 1,
        'total_parcelas': actualN,
        'valor': double.parse(perMonth.toStringAsFixed(2)),
        'total_negociado': double.parse(effectiveTotal.toStringAsFixed(2)),
        'economia_transacao':
            double.parse((totalDebt - effectiveTotal).toStringAsFixed(2)),
        'vencimento': DateTime.now()
            .add(Duration(days: 30 * (idx + 1)))
            .toIso8601String()
            .substring(0, 10),
      },
    );
  }
}
