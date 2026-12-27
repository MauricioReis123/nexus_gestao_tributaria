import 'package:flutter/foundation.dart';
import '../config/nexus_contracts.dart';
import 'auth_service.dart';
import 'backends_service.dart';
import 'entitlements_and_billing_service.dart';

/// Serviço de Segurança, Controle de Acesso (RBAC) e Proteção de Ações Críticas
class NexusSegurancaAcessoService extends ChangeNotifier {
  NexusSegurancaAcessoService._();
  static final NexusSegurancaAcessoService instance =
      NexusSegurancaAcessoService._();

  bool get isWpOwnerAuthenticated {
    final sess = NexusAuthService.instance.currentSession;
    return NexusEntitlementsAndBillingService.instance.isWpAdminSession ||
        (sess?.isOwner ?? false);
  }

  bool canAccessOwnerAdminPanel() => isWpOwnerAuthenticated;

  bool canRunBillingOrContracts() =>
      NexusAuthService.instance.isAuthenticated;

  Future<bool> verifyWpAdminWithServer() async {
    final sess = NexusAuthService.instance.currentSession;
    if (sess == null || sess.sessionToken.isEmpty) return false;
    final res = await NexusBackendsService.instance.executar(
      targetMethod: NexusBackendMethods.verifyAppOwner,
      arguments: {'session_token': sess.sessionToken},
    );
    final ok = res['sucesso'] == true && res['is_owner'] == true;
    NexusEntitlementsAndBillingService.instance.setWpAdminAuthenticated(ok);
    notifyListeners();
    return ok;
  }

  Future<bool> requireBiometricForSensitiveAction() async {
    return NexusAuthService.instance.authenticateWithBiometrics();
  }
}
