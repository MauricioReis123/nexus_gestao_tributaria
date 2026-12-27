import 'package:flutter/material.dart';
import '../config/nexus_theme.dart';
import '../services/auth_service.dart';
import '../services/backends_service.dart';
import '../services/formularios_service.dart';
import '../services/i18n_service.dart';

/// Tela Profissional de Login e Cadastro Nexus:
/// - Acesso livre superior para testar e salvar IP/Domínio HTTP ou HTTPS em cache
/// - Seletor internacional de País/Moeda com isenção automática para o Brasil
/// - Login via E-mail/Usuário (incluindo WP Admin para Modo Dono), Google Sign-In ou Biometria
/// - Cadastro com escolha de perfil operacional e início de Trial Pro 14 dias
class NexusAuthScreen extends StatefulWidget {
  final VoidCallback onAuthenticated;

  const NexusAuthScreen({
    super.key,
    required this.onAuthenticated,
  });

  @override
  State<NexusAuthScreen> createState() => _NexusAuthScreenState();
}

class _NexusAuthScreenState extends State<NexusAuthScreen> {
  final _loginFormKey = GlobalKey<FormState>();
  final _regFormKey = GlobalKey<FormState>();

  bool _isRegisterMode = false;
  bool _obscurePass = true;
  String _selectedProfile = 'CONTADOR';

  final _loginIdentifierCtrl = TextEditingController();
  final _loginPassCtrl = TextEditingController();

  final _regNameCtrl = TextEditingController();
  final _regEmailCtrl = TextEditingController();
  final _regPhoneCtrl = TextEditingController();
  final _regPassCtrl = TextEditingController();
  final _regConfirmPassCtrl = TextEditingController();

  static const List<({String code, String label, String subtitle})>
      _availableProfiles = [
    (
      code: 'CONTADOR',
      label: 'Contador / Escritório Contábil',
      subtitle: 'Obrigações, DRE, Balancete e Carteira',
    ),
    (
      code: 'TRIBUTARISTA',
      label: 'Consultor / Advogado Tributarista',
      subtitle: 'Revisão, Recuperação PIS/COFINS e PER/DCOMP',
    ),
    (
      code: 'EMPRESARIO',
      label: 'Empresário / Gestor Financeiro',
      subtitle: 'Cenários, Economia Fiscal e Guias Pix',
    ),
    (
      code: 'PARCEIRO',
      label: 'Parceiro Comercial / Indicador',
      subtitle: 'Programa de Indicações e Split de Honorários',
    ),
  ];

  @override
  void dispose() {
    _loginIdentifierCtrl.dispose();
    _loginPassCtrl.dispose();
    _regNameCtrl.dispose();
    _regEmailCtrl.dispose();
    _regPhoneCtrl.dispose();
    _regPassCtrl.dispose();
    _regConfirmPassCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitLogin() async {
    if (!(_loginFormKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    final ok = await NexusAuthService.instance.loginWithCredentials(
      identifier: _loginIdentifierCtrl.text.trim(),
      password: _loginPassCtrl.text,
    );
    if (ok && mounted) {
      widget.onAuthenticated();
    }
  }

  Future<void> _submitRegister() async {
    if (!(_regFormKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    final ok = await NexusAuthService.instance.registerAccount(
      nome: _regNameCtrl.text.trim(),
      email: _regEmailCtrl.text.trim(),
      password: _regPassCtrl.text,
      perfil: _selectedProfile,
      telefone: _regPhoneCtrl.text.trim(),
    );
    if (ok && mounted) {
      widget.onAuthenticated();
    }
  }

  Future<void> _handleGoogleSignIn() async {
    final ok = await NexusAuthService.instance
        .signInWithGoogle(perfil: _selectedProfile);
    if (ok && mounted) {
      widget.onAuthenticated();
    }
  }

  Future<void> _handleBiometricQuickUnlock() async {
    final ok = await NexusAuthService.instance.authenticateWithBiometrics();
    if (!mounted) return;
    if (ok) {
      final restored =
          await NexusAuthService.instance.restoreSavedSession();
      if (restored != null && mounted) {
        widget.onAuthenticated();
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Biometria confirmada. Faça seu primeiro login com usuário e senha para vincular o dispositivo.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        NexusAuthService.instance,
        NexusBackendsService.instance,
        NexusI18nService.instance,
      ]),
      builder: (context, _) {
        final auth = NexusAuthService.instance;
        final backend = NexusBackendsService.instance;
        final i18n = NexusI18nService.instance;

        return Scaffold(
          backgroundColor: NexusTheme.bgDark,
          body: SafeArea(
            child: Column(
              children: [
                // Cabeçalho com acesso livre a Servidor/Cache + País/Moeda
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: const BoxDecoration(
                    color: NexusTheme.slate950,
                    border: Border(
                      bottom: BorderSide(color: NexusTheme.slate800),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          gradient: const LinearGradient(
                            colors: [NexusTheme.neonCyan, NexusTheme.neonEmerald],
                          ),
                        ),
                        alignment: Alignment.center,
                        child: const Text(
                          'N',
                          style: TextStyle(
                            color: Color(0xFF05080F),
                            fontWeight: FontWeight.w900,
                            fontSize: 18,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'NEXUS TRIBUTÁRIO',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.6,
                              ),
                            ),
                            Text(
                              'ACESSO SEGURO & MULTI-PERFIL',
                              style: TextStyle(
                                fontSize: 9,
                                color: NexusTheme.slate400,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      i18n.buildCountryFlagDropdown(),
                      const SizedBox(width: 8),
                      InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => showNexusBackendDomainDialog(context),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 7),
                          decoration: BoxDecoration(
                            color: NexusTheme.slate900,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: backend.lastConnectedOk
                                  ? NexusTheme.neonEmerald
                                  : NexusTheme.neonCyan,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.dns_rounded,
                                size: 14,
                                color: backend.lastConnectedOk
                                    ? NexusTheme.neonEmerald
                                    : NexusTheme.neonCyan,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                backend.backendScheme.toUpperCase(),
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Seletor Login vs Criar Conta
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: NexusTheme.slate950,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: NexusTheme.slate800),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: GestureDetector(
                                  onTap: () {
                                    auth.clearError();
                                    setState(() => _isRegisterMode = false);
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 11),
                                    decoration: BoxDecoration(
                                      color: !_isRegisterMode
                                          ? NexusTheme.neonCyan
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    alignment: Alignment.center,
                                    child: Text(
                                      'ENTRAR',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 12.5,
                                        color: !_isRegisterMode
                                            ? const Color(0xFF05080F)
                                            : NexusTheme.slate400,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              Expanded(
                                child: GestureDetector(
                                  onTap: () {
                                    auth.clearError();
                                    setState(() => _isRegisterMode = true);
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 11),
                                    decoration: BoxDecoration(
                                      color: _isRegisterMode
                                          ? NexusTheme.neonCyan
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    alignment: Alignment.center,
                                    child: Text(
                                      'CRIAR CONTA (TRIAL)',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 12.5,
                                        color: _isRegisterMode
                                            ? const Color(0xFF05080F)
                                            : NexusTheme.slate400,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),

                        if (auth.lastError != null) ...[
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: NexusTheme.alpha(NexusTheme.neonRose, 0.14),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                  color: NexusTheme.alpha(
                                      NexusTheme.neonRose, 0.55)),
                            ),
                            child: Text(
                              auth.lastError!,
                              style: const TextStyle(
                                  color: NexusTheme.neonRose, fontSize: 12),
                            ),
                          ),
                          const SizedBox(height: 14),
                        ],

                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: NexusTheme.neonCardDecoration(active: true),
                          child: _isRegisterMode
                              ? _buildRegisterForm(auth)
                              : _buildLoginForm(auth),
                        ),
                        const SizedBox(height: 16),

                        // Acesso Social & Biometria
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: NexusTheme.neonCardDecoration(),
                          child: Column(
                            children: [
                              SizedBox(
                                width: double.infinity,
                                child: OutlinedButton.icon(
                                  onPressed:
                                      auth.busy ? null : _handleGoogleSignIn,
                                  icon: const Icon(Icons.g_mobiledata_rounded,
                                      size: 24, color: NexusTheme.neonCyan),
                                  label: const Text(
                                    'Continuar com Conta Google',
                                    style: TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w800),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                              SizedBox(
                                width: double.infinity,
                                child: OutlinedButton.icon(
                                  onPressed: auth.busy
                                      ? null
                                      : _handleBiometricQuickUnlock,
                                  icon: const Icon(Icons.fingerprint_rounded,
                                      size: 20, color: NexusTheme.neonEmerald),
                                  label: const Text(
                                    'Desbloqueio Rápido por Biometria',
                                    style: TextStyle(
                                        color: NexusTheme.neonEmerald,
                                        fontWeight: FontWeight.w800),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Center(
                          child: Text(
                            'Dica WP Admin: Use suas credenciais de administrador do WordPress para habilitar o Modo Dono.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                fontSize: 11, color: NexusTheme.slate400),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildLoginForm(NexusAuthService auth) {
    return Form(
      key: _loginFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Acessar Central Nexus',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 4),
          const Text(
            'Entre com e-mail, usuário local ou credencial administrativa WP-Admin.',
            style: TextStyle(fontSize: 11.5, color: NexusTheme.slate400),
          ),
          const SizedBox(height: 16),
          NexusFormulariosService.buildNeonTextField(
            controller: _loginIdentifierCtrl,
            label: 'E-mail ou Usuário (ou WP-Admin)',
            icon: Icons.person_outline_rounded,
            keyboardType: TextInputType.emailAddress,
            validator: (v) =>
                NexusFormulariosService.requiredField(v, label: 'Usuário'),
          ),
          NexusFormulariosService.buildNeonTextField(
            controller: _loginPassCtrl,
            label: 'Senha',
            icon: Icons.lock_outline_rounded,
            obscureText: _obscurePass,
            validator: (v) =>
                NexusFormulariosService.requiredField(v, label: 'Senha'),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => setState(() => _obscurePass = !_obscurePass),
              icon: Icon(
                _obscurePass ? Icons.visibility_rounded : Icons.visibility_off,
                size: 16,
                color: NexusTheme.neonCyan,
              ),
              label: Text(
                _obscurePass ? 'Mostrar senha' : 'Ocultar senha',
                style:
                    const TextStyle(fontSize: 11.5, color: NexusTheme.neonCyan),
              ),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton.icon(
              onPressed: auth.busy ? null : _submitLogin,
              icon: auth.busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Color(0xFF05080F)),
                    )
                  : const Icon(Icons.login_rounded, size: 18),
              label: Text(auth.busy ? 'AUTENTICANDO...' : 'ENTRAR NO NEXUS'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRegisterForm(NexusAuthService auth) {
    return Form(
      key: _regFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Criar Conta + Trial Pro 14 Dias',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 12),
          const Text(
            'Selecione seu Perfil Operacional:',
            style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: NexusTheme.neonCyan),
          ),
          const SizedBox(height: 8),
          ..._availableProfiles.map((prof) {
            final selected = _selectedProfile == prof.code;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => setState(() => _selectedProfile = prof.code),
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: selected
                        ? NexusTheme.alpha(NexusTheme.neonCyan, 0.14)
                        : NexusTheme.slate950,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color:
                          selected ? NexusTheme.neonCyan : NexusTheme.slate800,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        selected
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked_rounded,
                        size: 18,
                        color: selected
                            ? NexusTheme.neonCyan
                            : NexusTheme.slate500,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              prof.label,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w800, fontSize: 12.5),
                            ),
                            Text(
                              prof.subtitle,
                              style: const TextStyle(
                                  fontSize: 10.5, color: NexusTheme.slate400),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
          const SizedBox(height: 8),
          NexusFormulariosService.buildNeonTextField(
            controller: _regNameCtrl,
            label: 'Nome Completo',
            icon: Icons.badge_outlined,
            validator: (v) =>
                NexusFormulariosService.requiredField(v, label: 'Nome'),
          ),
          NexusFormulariosService.buildNeonTextField(
            controller: _regEmailCtrl,
            label: 'E-mail Corporativo ou Pessoal',
            icon: Icons.email_outlined,
            keyboardType: TextInputType.emailAddress,
            validator: (v) {
              if (v == null || !v.contains('@')) return 'E-mail inválido.';
              return null;
            },
          ),
          NexusFormulariosService.buildNeonTextField(
            controller: _regPhoneCtrl,
            label: 'WhatsApp / Telefone (Opcional)',
            icon: Icons.phone_android_rounded,
            keyboardType: TextInputType.phone,
          ),
          NexusFormulariosService.buildNeonTextField(
            controller: _regPassCtrl,
            label: 'Criar Senha (mín. 6 caracteres)',
            icon: Icons.lock_outline_rounded,
            obscureText: true,
            validator: (v) => (v == null || v.length < 6)
                ? 'Mínimo de 6 caracteres.'
                : null,
          ),
          NexusFormulariosService.buildNeonTextField(
            controller: _regConfirmPassCtrl,
            label: 'Confirmar Senha',
            icon: Icons.verified_user_outlined,
            obscureText: true,
            validator: (v) =>
                v != _regPassCtrl.text ? 'As senhas não coincidem.' : null,
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton.icon(
              onPressed: auth.busy ? null : _submitRegister,
              icon: const Icon(Icons.rocket_launch_rounded, size: 18),
              label: Text(auth.busy ? 'CRIANDO CONTA...' : 'INICIAR TRIAL PRO'),
            ),
          ),
        ],
      ),
    );
  }
}
