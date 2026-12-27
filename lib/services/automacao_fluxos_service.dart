import 'dart:async';
import 'package:flutter/foundation.dart';
import 'ai_tax_service.dart';
import 'backends_service.dart';
import 'firebase_service.dart';
import 'inteligence_hardwares_service.dart';
import 'sql_service.dart';
import 'tax_core_service.dart';

/// Orquestrador de Automações & Fluxos Recorrentes do Nexus:
/// - Flush automático da fila offline (`outbox`) ao recuperar conexão
/// - Monitoramento de vencimentos críticos de guias/obrigações (janela de 5 dias)
/// - Disparo coordenado de varredura periódica, lembretes locais + voz e fila de hardware
class NexusAutomacaoFluxosService extends ChangeNotifier {
  NexusAutomacaoFluxosService._();
  static final NexusAutomacaoFluxosService instance =
      NexusAutomacaoFluxosService._();

  Timer? _autoFlushTimer;
  DateTime? _lastSyncAt;
  int _lastFlushedCount = 0;
  int _urgentDueCount = 0;
  bool _runningRoutine = false;

  DateTime? get lastSyncAt => _lastSyncAt;
  int get lastFlushedCount => _lastFlushedCount;
  int get urgentDueCount => _urgentDueCount;
  bool get runningRoutine => _runningRoutine;

  void startAutoSyncDaemon({Duration interval = const Duration(minutes: 5)}) {
    _autoFlushTimer?.cancel();
    _autoFlushTimer = Timer.periodic(interval, (_) {
      runScheduledMaintenance();
    });
  }

  void stopAutoSyncDaemon() {
    _autoFlushTimer?.cancel();
    _autoFlushTimer = null;
  }

  Future<Map<String, dynamic>> runScheduledMaintenance({
    bool triggerScannerIfDue = false,
  }) async {
    if (_runningRoutine) {
      return {'sucesso': true, 'skipped': true};
    }
    _runningRoutine = true;
    notifyListeners();
    try {
      final flushed = await NexusBackendsService.instance.flushOfflineOutbox();
      _lastFlushedCount = flushed;
      await NexusTaxCoreService.instance.syncBidirectionalWithPhp();
      await NexusInteligenceHardwaresService.instance.refreshRemoteQueue();
      _lastSyncAt = DateTime.now();

      final dueItems =
          await NexusSqlService.instance.listUpcomingObligationsAndCharges(
        withinDays: 5,
      );
      _urgentDueCount = dueItems.length;
      if (dueItems.isNotEmpty) {
        final first = dueItems.first;
        final label = (first['nome'] ?? first['descricao'] ?? 'Guia/Obrigação')
            .toString();
        final venc = (first['vencimento'] ?? '').toString();
        await NexusFirebaseService.instance.showLocalAlert(
          title: 'Prazo Fiscal Crítico (${dueItems.length} pendente(s))',
          body: '$label com vencimento em $venc.',
        );
      }

      if (triggerScannerIfDue) {
        final opp = await NexusAiTaxService.instance.runOpportunityScanNow(
          speakImmediately: true,
        );
        if (opp != null) {
          await NexusFirebaseService.instance.showLocalAlert(
            title: 'Oportunidade Fiscal: ${opp.titulo}',
            body: opp.resumo,
          );
        }
      }

      return {
        'sucesso': true,
        'flushed_outbox': flushed,
        'urgent_due_count': _urgentDueCount,
        'synced_at': _lastSyncAt!.toIso8601String(),
      };
    } finally {
      _runningRoutine = false;
      notifyListeners();
    }
  }
}
