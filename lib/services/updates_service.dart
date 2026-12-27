import 'package:flutter/foundation.dart';
import 'package:in_app_update/in_app_update.dart';

/// Serviço de Atualizações Google Play (In-App Updates: Imediata e Flexível)
class NexusUpdatesService extends ChangeNotifier {
  NexusUpdatesService._();
  static final NexusUpdatesService instance = NexusUpdatesService._();

  bool _checking = false;
  bool _updateAvailable = false;
  String _statusMessage = 'Aplicativo atualizado.';

  bool get checking => _checking;
  bool get updateAvailable => _updateAvailable;
  String get statusMessage => _statusMessage;

  Future<bool> checkForPlayUpdate({bool allowImmediate = false}) async {
    if (defaultTargetPlatform != TargetPlatform.android) {
      _statusMessage = 'In-App Update disponível apenas em dispositivos Android.';
      notifyListeners();
      return false;
    }

    _checking = true;
    notifyListeners();
    try {
      final info = await InAppUpdate.checkForUpdate();
      _updateAvailable =
          info.updateAvailability == UpdateAvailability.updateAvailable;

      if (_updateAvailable) {
        _statusMessage = 'Nova versão do Nexus disponível na Play Store.';
        if (allowImmediate && info.immediateUpdateAllowed) {
          await InAppUpdate.performImmediateUpdate();
        } else if (info.flexibleUpdateAllowed) {
          await InAppUpdate.startFlexibleUpdate();
          await InAppUpdate.completeFlexibleUpdate();
        }
      } else {
        _statusMessage = 'Você já está utilizando a versão mais recente.';
      }
      return _updateAvailable;
    } catch (e) {
      _statusMessage = 'Verificação via Play Store indisponível neste ambiente.';
      return false;
    } finally {
      _checking = false;
      notifyListeners();
    }
  }
}
