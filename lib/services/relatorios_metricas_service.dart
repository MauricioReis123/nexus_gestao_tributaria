import 'dart:convert';
import '../models/nexus_models.dart';
import 'i18n_service.dart';
import 'mercadopago_service.dart';
import 'sql_service.dart';
import 'tax_core_service.dart';

/// Consolidador de Relatórios, Indicadores Executivos e Demonstrativos Fiscais
class NexusRelatoriosMetricasService {
  NexusRelatoriosMetricasService._();
  static final NexusRelatoriosMetricasService instance =
      NexusRelatoriosMetricasService._();

  Future<Map<String, dynamic>> buildExecutiveSnapshot() async {
    final core = NexusTaxCoreService.instance;
    final mp = NexusMercadoPagoService.instance;
    final i18n = NexusI18nService.instance;
    final scenarios = await NexusSqlService.instance.listScenarios();

    final totalPotentialBrl = core.opportunities.fold<double>(
      0.0,
      (sum, o) => sum + o.valorEstimado,
    );
    final totalScenarioSavingsBrl = scenarios.fold<double>(
      0.0,
      (sum, row) => sum + (((row['economia_anual'] ?? 0) as num).toDouble()),
    );
    final totalBilledBrl = mp.charges.fold<double>(
      0.0,
      (sum, c) => sum + (((c['valor_final'] ?? 0) as num).toDouble()),
    );

    final byAxis = <String, int>{};
    for (final axis in TaxPracticeAxis.values) {
      byAxis[axis.code] = core.opportunities.where((o) => o.axis == axis).length;
    }

    return {
      'generated_at': DateTime.now().toUtc().toIso8601String(),
      'currency_code': i18n.activeCountry.currencyCode,
      'companies_count': core.companies.length,
      'opportunities_count': core.opportunities.length,
      'potential_recovery_brl': totalPotentialBrl,
      'potential_recovery_formatted':
          i18n.formatMoneyFromBrl(totalPotentialBrl),
      'scenario_savings_brl': totalScenarioSavingsBrl,
      'scenario_savings_formatted':
          i18n.formatMoneyFromBrl(totalScenarioSavingsBrl),
      'billed_charges_count': mp.charges.length,
      'billed_total_brl': totalBilledBrl,
      'billed_total_formatted': i18n.formatMoneyFromBrl(totalBilledBrl),
      'opportunities_by_axis': byAxis,
    };
  }

  Future<String> exportExecutiveReportJson() async {
    final snap = await buildExecutiveSnapshot();
    return const JsonEncoder.withIndent('  ').convert(snap);
  }
}
