import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'config/nexus_contracts.dart';
import 'config/nexus_theme.dart';
import 'models/nexus_models.dart';
import 'screens/auth_screen.dart';
import 'screens/billing_checkout_screen.dart';
import 'screens/document_ocr_screen.dart';
import 'screens/help_agent_modal.dart';
import 'screens/home_dashboard_screen.dart';
import 'screens/live_operation_screen.dart';
import 'screens/music_accessibility_panels.dart';
import 'screens/opportunities_catalog_screen.dart';
import 'screens/plans_and_owner_screen.dart';
import 'screens/profile_compliance_screen.dart';
import 'screens/splash_onboarding_screen.dart';
import 'screens/studio_and_predictive_screen.dart';
import 'screens/trust_and_referrals_screen.dart';
import 'services/ai_tax_service.dart';
import 'services/auth_service.dart';
import 'services/backends_service.dart';
import 'services/entitlements_and_billing_service.dart';
import 'services/firebase_service.dart';
import 'services/i18n_service.dart';
import 'services/inteligence_hardwares_service.dart';
import 'services/inteligence_marketing_service.dart';
import 'services/music_accessibility_engine.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    if (Firebase.apps.isEmpty) {
      try {
        await Firebase.initializeApp();
      } catch (_) {
        await Firebase.initializeApp(options: NexusRtdbConfig.firebaseOptions);
      }
    }
    FirebaseMessaging.onBackgroundMessage(
      nexusFirebaseMessagingBackgroundHandler,
    );
  } catch (e) {
    debugPrint('[Nexus Main] Firebase fallback init: $e');
  }

  runApp(const NexusGestaoTributariaApp());
}

class NexusGestaoTributariaApp extends StatefulWidget {
  const NexusGestaoTributariaApp({super.key});

  @override
  State<NexusGestaoTributariaApp> createState() =>
      _NexusGestaoTributariaAppState();
}

class _NexusGestaoTributariaAppState extends State<NexusGestaoTributariaApp> {
  bool _bootstrapped = false;
  bool _authenticated = false;

  @override
  void initState() {
    super.initState();
    unawaited(NexusMusicAccessibilityEngine.instance.bootstrap());
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Nexus - Gestão Tributária Automática',
      debugShowCheckedModeBanner: false,
      theme: NexusTheme.darkTheme(),
      home: _buildRootScreen(),
    );
  }

  Widget _buildRootScreen() {
    if (!_bootstrapped) {
      return SplashOnboardingScreen(
        onBootstrapComplete: ({required bool isAuthenticated}) {
          setState(() {
            _bootstrapped = true;
            _authenticated = isAuthenticated;
          });
        },
      );
    }

    if (!_authenticated) {
      return NexusAuthScreen(
        onAuthenticated: () {
          setState(() => _authenticated = true);
        },
      );
    }

    return NexusMainShell(
      onSignedOut: () {
        setState(() => _authenticated = false);
      },
    );
  }
}

class NexusMainShell extends StatefulWidget {
  final VoidCallback onSignedOut;

  const NexusMainShell({
    super.key,
    required this.onSignedOut,
  });

  @override
  State<NexusMainShell> createState() => _NexusMainShellState();
}

class _NexusMainShellState extends State<NexusMainShell> {
  int _currentIndex = 0;
  TaxPracticeAxis? _opportunitiesAxisFilter;
  int _studioInitialMode = 0;

  void _navigateToTab(int tabIndex, {TaxPracticeAxis? axisFilter}) {
    setState(() {
      _currentIndex = tabIndex.clamp(0, 4);
      if (axisFilter != null) {
        _opportunitiesAxisFilter = axisFilter;
      }
    });
  }

  void _handleAutoExecuteRoute(String route) {
    switch (route) {
      case 'scenario_studio':
      case 'OPEN_SCENARIO_STUDIO':
        setState(() {
          _studioInitialMode = 0;
          _currentIndex = 2;
        });
        break;
      case 'predictive_engine':
      case 'OPEN_PREDICTIVE_ENGINE':
        setState(() {
          _studioInitialMode = 1;
          _currentIndex = 2;
        });
        break;
      case 'opportunity_scanner':
      case 'RUN_OPPORTUNITY_SCANNER':
        setState(() => _currentIndex = 3);
        NexusAiTaxService.instance.runOpportunityScanNow(speakImmediately: true);
        break;
      case 'recovery_pipeline':
      case 'OPEN_RECOVERY_PIPELINE':
        setState(() {
          _opportunitiesAxisFilter = TaxPracticeAxis.revisionRecovery;
          _currentIndex = 1;
        });
        break;
      case 'billing_pix':
      case 'OPEN_PIX_BILLING':
      case 'tax_obligations':
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const NexusBillingCheckoutScreen()),
        );
        break;
      case 'backend_domain_dialog':
      case 'backend_domain_config':
      case 'OPEN_BACKEND_DOMAIN_CONFIG':
        showNexusBackendDomainDialog(context);
        break;
      case 'cnpj_lookup':
      case 'OPEN_CNPJ_LOOKUP':
      case 'compliance_profile':
        setState(() => _currentIndex = 4);
        break;
      case 'plans_and_owner':
      case 'OPEN_PLANS_AND_OWNER':
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const NexusPlansAndOwnerScreen()),
        );
        break;
      case 'hardware_manager':
      case 'OPEN_HARDWARE_MANAGER':
        NexusHardwareManagerSheet.show(context);
        break;
      case 'marketing_multicanal':
      case 'OPEN_MARKETING_MULTICANAL':
        NexusMultichannelMarketingSheet.show(context);
        break;
      case 'document_ocr':
      case 'OPEN_DOCUMENT_OCR':
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const NexusDocumentOcrScreen()),
        );
        break;
      case 'trust_referrals':
      case 'OPEN_TRUST_REFERRALS':
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const NexusTrustAndReferralsScreen()),
        );
        break;
      case 'live_operation':
      case 'OPEN_LIVE_OPERATION':
        setState(() => _currentIndex = 3);
        break;
      case 'music_accessibility_user':
      case 'OPEN_MUSIC_ACCESSIBILITY_USER':
        setState(() => _currentIndex = 4);
        break;
      case 'music_accessibility_owner':
      case 'OPEN_MUSIC_ACCESSIBILITY_OWNER':
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const NexusPlansAndOwnerScreen()),
        );
        break;
      default:
        setState(() => _currentIndex = 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        NexusEntitlementsAndBillingService.instance,
        NexusBackendsService.instance,
        NexusI18nService.instance,
        NexusAuthService.instance,
      ]),
      builder: (context, _) {
        final ent = NexusEntitlementsAndBillingService.instance.state;
        final backend = NexusBackendsService.instance;
        final i18n = NexusI18nService.instance;

        final screens = <Widget>[
          NexusHomeDashboardScreen(onNavigateTab: _navigateToTab),
          NexusOpportunitiesCatalogScreen(
            initialAxisFilter: _opportunitiesAxisFilter,
          ),
          NexusStudioAndPredictiveScreen(
            initialMode: _studioInitialMode,
          ),
          NexusLiveOperationScreen(
            onHotspotAction: _handleAutoExecuteRoute,
          ),
          NexusProfileComplianceScreen(onSignedOut: widget.onSignedOut),
        ];

        return Scaffold(
          backgroundColor: NexusTheme.bgDark,
          appBar: AppBar(
            backgroundColor: NexusTheme.slate950,
            titleSpacing: 12,
            title: Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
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
                      fontSize: 16,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'NEXUS TRIBUTÁRIO',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.5,
                        ),
                      ),
                      Text(
                        ent.ownerTestMode
                            ? 'MODO DONO ILIMITADO'
                            : ent.planTier.label,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          color: ent.isUnlimited
                              ? NexusTheme.neonEmerald
                              : NexusTheme.amber400,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: i18n.buildCountryFlagDropdown(),
              ),
              IconButton(
                tooltip: 'Servidor PHP em Cache',
                onPressed: () => showNexusBackendDomainDialog(context),
                icon: Icon(
                  Icons.dns_rounded,
                  size: 20,
                  color: backend.lastConnectedOk
                      ? NexusTheme.neonEmerald
                      : NexusTheme.neonCyan,
                ),
              ),
              IconButton(
                tooltip: 'Planos & Modo Dono',
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const NexusPlansAndOwnerScreen(),
                    ),
                  );
                },
                icon: Icon(
                  Icons.workspace_premium_rounded,
                  size: 21,
                  color: ent.isUnlimited
                      ? NexusTheme.neonEmerald
                      : NexusTheme.amber400,
                ),
              ),
            ],
          ),
          body: Stack(
            children: [
              IndexedStack(
                index: _currentIndex,
                children: screens,
              ),
              const Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: NexusTopMusicBanner(),
              ),
              const Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: NexusLibrasOverlaySlot(),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            backgroundColor: NexusTheme.neonCyan,
            foregroundColor: const Color(0xFF05080F),
            onPressed: () {
              const titles = [
                'Painel Executivo Tributário',
                'Vitrine de Oportunidades & Eixos',
                'Studio de Cenários & Motor Preditivo',
                'Operação Ao Vivo & Scanner IA',
                'Perfil, Documentos & Compliance',
              ];
              showNexusHelpAgentModal(
                context,
                currentScreenTitle: titles[_currentIndex.clamp(0, 4)],
                onAutoExecuteRoute: _handleAutoExecuteRoute,
              );
            },
            icon: const Icon(Icons.support_agent_rounded, size: 20),
            label: const Text(
              'AJUDA IA',
              style: TextStyle(fontWeight: FontWeight.w900, fontSize: 11.5),
            ),
          ),
          bottomNavigationBar: BottomNavigationBar(
            currentIndex: _currentIndex,
            onTap: (idx) => setState(() => _currentIndex = idx),
            type: BottomNavigationBarType.fixed,
            backgroundColor: NexusTheme.slate950,
            selectedItemColor: NexusTheme.neonCyan,
            unselectedItemColor: NexusTheme.slate500,
            selectedFontSize: 10.5,
            unselectedFontSize: 10,
            items: const [
              BottomNavigationBarItem(
                icon: Icon(Icons.dashboard_rounded),
                label: 'Início',
              ),
              BottomNavigationBarItem(
                icon: Icon(Icons.auto_awesome_rounded),
                label: 'Vitrine',
              ),
              BottomNavigationBarItem(
                icon: Icon(Icons.architecture_rounded),
                label: 'Studio & IA',
              ),
              BottomNavigationBarItem(
                icon: Icon(Icons.podcasts_rounded),
                label: 'Ao Vivo',
              ),
              BottomNavigationBarItem(
                icon: Icon(Icons.account_circle_rounded),
                label: 'Perfil',
              ),
            ],
          ),
        );
      },
    );
  }
}
