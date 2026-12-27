import 'dart:convert';
import 'dart:math';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:local_auth/local_auth.dart';
import '../config/nexus_contracts.dart';
import '../models/nexus_models.dart';
import 'backends_service.dart';
import 'entitlements_and_billing_service.dart';
import 'tax_core_service.dart';

class NexusGoogleAuthResult {
  final bool success;
  final String email;
  final String name;
  final String googleSub;
  final String idToken;
  final String firebaseUid;
  final String? error;

  const NexusGoogleAuthResult({
    required this.success,
    this.email = '',
    this.name = '',
    this.googleSub = '',
    this.idToken = '',
    this.firebaseUid = '',
    this.error,
  });
}

/// Serviço Seguro de Autenticação Nexus:
/// - Sessão criptografada via FlutterSecureStorage
/// - Login/Cadastro SQL + WP Admin (com elevação automática ao Modo Dono)
/// - Google Sign-In nativo sincronizado com PHP & Firebase Auth
/// - Desbloqueio biométrico local (digital/FaceID) via local_auth
class NexusAuthService extends ChangeNotifier {
  NexusAuthService._();
  static final NexusAuthService instance = NexusAuthService._();

  static const String _sessionKey = 'nexus_auth_session_v1';
  static const String _deviceIdKey = 'nexus_device_id_v1';

  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );
  final GoogleSignIn _googleSignIn = GoogleSignIn(
    scopes: const <String>['email', 'profile'],
  );
  final LocalAuthentication _localAuth = LocalAuthentication();

  NexusUserSession? _currentSession;
  String? _deviceId;
  bool _busy = false;
  String? _lastError;

  NexusUserSession? get currentSession => _currentSession;
  bool get isAuthenticated =>
      _currentSession != null && _currentSession!.sessionToken.isNotEmpty;
  bool get busy => _busy;
  String? get lastError => _lastError;

  void clearError() {
    _lastError = null;
    notifyListeners();
  }

  Future<String> getOrCreateDeviceId() async {
    if (_deviceId != null && _deviceId!.isNotEmpty) return _deviceId!;
    try {
      final stored = await _secureStorage.read(key: _deviceIdKey);
      if (stored != null && stored.isNotEmpty) {
        _deviceId = stored;
        return stored;
      }
    } catch (_) {}

    final rng = Random.secure();
    final hex = List.generate(12, (_) => rng.nextInt(256))
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    final gen = 'nexus_dev_$hex';
    _deviceId = gen;
    try {
      await _secureStorage.write(key: _deviceIdKey, value: gen);
    } catch (_) {}
    return gen;
  }

  Future<NexusUserSession?> restoreSavedSession() async {
    try {
      final raw = await _secureStorage.read(key: _sessionKey);
      if (raw == null || raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final sess =
          NexusUserSession.fromJson(Map<String, dynamic>.from(decoded));
      if (sess.sessionToken.isEmpty) return null;
      _currentSession = sess;
      NexusTaxCoreService.instance.setActiveSession(sess);
      if (sess.ownerTestMode) {
        await NexusEntitlementsAndBillingService.instance.toggleOwnerTestMode(
          enabled: true,
          sessionToken: sess.sessionToken,
          usuarioId: sess.usuarioId,
        );
      }
      notifyListeners();
      return sess;
    } catch (_) {
      return null;
    }
  }

  Future<void> _persistSession(NexusUserSession session) async {
    _currentSession = session;
    NexusTaxCoreService.instance.setActiveSession(session);
    try {
      await _secureStorage.write(
        key: _sessionKey,
        value: jsonEncode(session.toJson()),
      );
    } catch (_) {}
    notifyListeners();
  }

  Future<bool> authenticateWithBiometrics() async {
    try {
      final supported = await _localAuth.isDeviceSupported();
      final canCheck = await _localAuth.canCheckBiometrics;
      if (!supported && !canCheck) return false;
      return await _localAuth.authenticate(
        localizedReason:
            'Confirme sua biometria para acessar o cofre tributário Nexus.',
        options: const AuthenticationOptions(
          stickyAuth: true,
          biometricOnly: false,
        ),
      );
    } catch (_) {
      return false;
    }
  }

  Future<bool> loginWithCredentials({
    required String identifier,
    required String password,
  }) async {
    _busy = true;
    _lastError = null;
    notifyListeners();
    try {
      final res = await NexusTaxCoreService.instance.login(
        identifier: identifier,
        password: password,
      );
      if (res['sucesso'] == true) {
        final sess = NexusUserSession.fromJson(res);
        await _persistSession(sess);
        return true;
      }
      _lastError =
          (res['message'] ?? res['erro'] ?? 'Falha ao autenticar.').toString();
      return false;
    } catch (e) {
      _lastError = 'Erro de conexão ao autenticar: $e';
      return false;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<bool> registerAccount({
    required String nome,
    required String email,
    required String password,
    required String perfil,
    String telefone = '',
  }) async {
    _busy = true;
    _lastError = null;
    notifyListeners();
    try {
      final res = await NexusBackendsService.instance.executar(
        targetMethod: NexusBackendMethods.authRegister,
        arguments: {
          'nome': nome,
          'email': email,
          'login': email,
          'password': password,
          'perfil': perfil,
          'telefone': telefone,
        },
      );
      if (res['sucesso'] == true) {
        final sess = NexusUserSession.fromJson(res);
        await _persistSession(sess);
        // Registro não bloqueante no Firebase Auth para verificação gratuita de e-mail
        if (Firebase.apps.isNotEmpty) {
          try {
            final cred =
                await FirebaseAuth.instance.createUserWithEmailAndPassword(
              email: email.trim(),
              password: password,
            );
            await cred.user?.sendEmailVerification();
          } catch (_) {}
        }
        return true;
      }
      _lastError =
          (res['message'] ?? res['erro'] ?? 'Erro no cadastro.').toString();
      return false;
    } catch (e) {
      _lastError = 'Erro ao criar conta: $e';
      return false;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<bool> signInWithGoogle({String perfil = 'CONTADOR'}) async {
    _busy = true;
    _lastError = null;
    notifyListeners();
    try {
      try {
        await _googleSignIn.signOut();
      } catch (_) {}

      final account = await _googleSignIn.signIn();
      if (account == null) {
        _lastError = 'Seleção de conta Google cancelada.';
        return false;
      }
      final auth = await account.authentication;
      if (Firebase.apps.isNotEmpty) {
        try {
          final cred = GoogleAuthProvider.credential(
            accessToken: auth.accessToken,
            idToken: auth.idToken,
          );
          await FirebaseAuth.instance.signInWithCredential(cred);
        } catch (_) {}
      }

      final res = await NexusBackendsService.instance.executar(
        targetMethod: NexusBackendMethods.authGoogle,
        arguments: {
          'email': account.email.trim().toLowerCase(),
          'nome': (account.displayName ?? account.email).trim(),
          'google_sub': account.id,
          'perfil': perfil,
        },
      );

      if (res['sucesso'] == true) {
        final sess = NexusUserSession.fromJson(res);
        await _persistSession(sess);
        return true;
      }

      _lastError =
          (res['message'] ?? 'Não foi possível validar conta Google no servidor.')
              .toString();
      return false;
    } catch (e) {
      _lastError =
          'Autenticação Google indisponível neste dispositivo sem Play Services/SHA-1 configurado. Use E-mail e Senha.';
      return false;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<void> signOut() async {
    _currentSession = null;
    _lastError = null;
    try {
      await _secureStorage.delete(key: _sessionKey);
      await _googleSignIn.signOut();
      if (Firebase.apps.isNotEmpty) {
        await FirebaseAuth.instance.signOut();
      }
    } catch (_) {}
    await NexusTaxCoreService.instance.logout();
    notifyListeners();
  }
}
