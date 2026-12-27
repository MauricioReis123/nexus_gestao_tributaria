import 'dart:async';
import 'package:flutter/material.dart';
import '../config/nexus_theme.dart';
import '../services/auth_service.dart';
import '../services/backends_service.dart';
import '../services/compilance_service.dart';
import '../services/help_service.dart';
import '../services/i18n_service.dart';
import '../services/music_accessibility_engine.dart';
import '../services/tax_core_service.dart';
import '../services/updates_service.dart';

/// Tela Splash & Bootstrap do Nexus - Gestão Tributária Automática
/// Inicializa SQLite, Cache HTTP/HTTPS, Firebase RTDB/FCM, i18n, Compliance e restaura sessão segura.
class SplashOnboardingScreen extends StatefulWidget {
  final void Function({required bool isAuthenticated}) onBootstrapComplete;

  const SplashOnboardingScreen({
    super.key,
    required this.onBootstrapComplete,
  });

  @override
  State<SplashOnboardingScreen> createState() => _SplashOnboardingScreenState();
}

class _SplashOnboardingScreenState extends State<SplashOnboardingScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;
  String _statusStep = 'Inicializando motor tributário Nexus...';
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
    _runBootstrap();
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  Future<void> _runBootstrap() async {
    setState(() {
      _failed = false;
      _statusStep = 'Carregando servidor em cache e SQLite local...';
    });

    try {
      await NexusTaxCoreService.instance.bootstrapAll();
      if (!mounted) return;

      setState(() => _statusStep = 'Sincronizando idioma, câmbio e compliance...');
      await NexusI18nService.instance.init();
      await NexusComplianceService.instance.init();
      await NexusHelpService.instance.syncAdminConfiguration();
      unawaited(NexusMusicAccessibilityEngine.instance.bootstrap());

      if (!mounted) return;
      setState(() => _statusStep = 'Verificando sessão criptografada...');
      final savedSession = await NexusAuthService.instance.restoreSavedSession();

      // Verificação silenciosa de atualizações Play Store
      NexusUpdatesService.instance.checkForPlayUpdate(allowImmediate: false);

      await Future.delayed(const Duration(milliseconds: 550));
      if (!mounted) return;
      widget.onBootstrapComplete(isAuthenticated: savedSession != null);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _failed = true;
        _statusStep = 'Falha na inicialização: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final backend = NexusBackendsService.instance;

    return Scaffold(
      backgroundColor: NexusTheme.bgDark,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AnimatedBuilder(
                  animation: _pulseCtrl,
                  builder: (_, __) {
                    final glow = 0.22 + (_pulseCtrl.value * 0.25);
                    return Container(
                      width: 98,
                      height: 98,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: NexusTheme.bgCard,
                        border: Border.all(
                          color: NexusTheme.neonCyan,
                          width: 2.2,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: NexusTheme.alpha(NexusTheme.neonCyan, glow),
                            blurRadius: 34,
                            spreadRadius: 4,
                          ),
                        ],
                      ),
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.auto_graph_rounded,
                        size: 46,
                        color: NexusTheme.neonCyan,
                      ),
                    );
                  },
                ),
                const SizedBox(height: 26),
                const Text(
                  'NEXUS',
                  style: TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 4.5,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'GESTÃO TRIBUTÁRIA AUTOMÁTICA',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.8,
                    color: NexusTheme.neonCyan,
                  ),
                ),
                const SizedBox(height: 28),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: NexusTheme.neonCardDecoration(active: true),
                  child: Column(
                    children: [
                      if (!_failed)
                        const LinearProgressIndicator(
                          color: NexusTheme.neonCyan,
                          backgroundColor: NexusTheme.slate800,
                          minHeight: 3,
                        ),
                      const SizedBox(height: 12),
                      Text(
                        _statusStep,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: NexusTheme.slate300,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Servidor: ${backend.backendDomain}',
                        textAlign: TextAlign.center,
                        style: NexusTheme.monoStyle(
                          fontSize: 10.5,
                          color: NexusTheme.slate400,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Wrap(
                  spacing: 10,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => showNexusBackendDomainDialog(context),
                      icon: const Icon(Icons.dns_rounded,
                          size: 16, color: NexusTheme.neonCyan),
                      label: const Text('Configurar Servidor/IP'),
                    ),
                    if (_failed)
                      ElevatedButton.icon(
                        onPressed: _runBootstrap,
                        icon: const Icon(Icons.refresh_rounded, size: 16),
                        label: const Text('Tentar Novamente'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
