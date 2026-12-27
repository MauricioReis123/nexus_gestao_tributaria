import 'package:firebase_core/firebase_core.dart';

/// Contratos Centrais de Roteamento, SQL e Firebase RTDB do Nexus Gestão Tributária Automática.
/// Paridade 1:1 com `backend-nexusTributario.php` e `nexusTributarioPhp/handler-gestao_tributaria.php`.
class NexusRouterConfig {
  static const String defaultDomain = 'http://192.168.12.9/servshop';
  static const String defaultScheme = 'http';
  static const String ajaxPath = '/wp-admin/admin-ajax.php';
  static const String baseUrl = '$defaultDomain$ajaxPath';

  static const String domainStorageKey = 'nexus_backend_domain_v1';
  static const String schemeStorageKey = 'nexus_backend_scheme_v1';
  static const String cachedWorkingUrlKey = 'nexus_backend_working_url_v2';
  static const String cachedWorkingDomainKey = 'nexus_backend_working_domain_v2';

  static const String nonceAction = 'omni_get_router_nonce';
  static const String routerAction = 'omni_global_router';
  static const String backendFile = 'backend-nexusTributario.php';
  static const String className = 'class_nexus_tributario_backend';

  static const Duration tcpConnectTimeout = Duration(seconds: 30);
  static const Duration probeNonceTimeout = Duration(seconds: 40);
  static const Duration prewarmTimeout = Duration(seconds: 40);
  static const Duration connectionTestTimeout = Duration(seconds: 60);
  static const Duration routerRequestTimeout = Duration(seconds: 45);
  static const Duration rtdbRequestTimeout = Duration(seconds: 18);

  static String normalizeScheme(String? rawScheme) {
    final s = (rawScheme ?? '').trim().toLowerCase();
    return s == 'https' ? 'https' : 'http';
  }

  static bool isRawIpOrLocalHost(String host) {
    final lower = host.trim().toLowerCase();
    if (lower == 'localhost' || lower == '127.0.0.1' || lower == '10.0.2.2') {
      return true;
    }
    return RegExp(r'^(\d{1,3}\.){3}\d{1,3}$').hasMatch(lower);
  }

  static bool isLocalOrPrivateHost(String host) {
    final lower = host.trim().toLowerCase();
    if (isRawIpOrLocalHost(lower)) return true;
    if (lower.startsWith('192.168.') || lower.startsWith('10.')) return true;
    final m172 = RegExp(r'^172\.(\d{1,3})\.').firstMatch(lower);
    if (m172 != null) {
      final second = int.tryParse(m172.group(1) ?? '') ?? 0;
      if (second >= 16 && second <= 31) return true;
    }
    return lower.endsWith('.local') ||
        lower.endsWith('.test') ||
        lower.endsWith('.lan') ||
        lower.endsWith('.home') ||
        lower.endsWith('.internal') ||
        lower.endsWith('.localhost');
  }

  static String normalizeBackendDomain(
    String rawInput, {
    String? preferredScheme,
  }) {
    final forcedScheme =
        preferredScheme != null ? normalizeScheme(preferredScheme) : null;
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) {
      final scheme = forcedScheme ?? defaultScheme;
      return '$scheme://192.168.12.9/servshop';
    }

    var withScheme = trimmed;
    final hasScheme =
        RegExp(r'^https?://', caseSensitive: false).hasMatch(withScheme);
    if (forcedScheme != null) {
      withScheme = withScheme.replaceFirst(
        RegExp(r'^https?://', caseSensitive: false),
        '',
      );
      withScheme = '$forcedScheme://$withScheme';
    } else if (!hasScheme) {
      withScheme = '$defaultScheme://$withScheme';
    }

    withScheme = withScheme
        .replaceFirst(
          RegExp(r'/wp-admin/admin-ajax\.php(\?.*)?$', caseSensitive: false),
          '',
        )
        .replaceFirst(RegExp(r'/wp-admin/?$', caseSensitive: false), '')
        .replaceAll(RegExp(r'/+$'), '');

    final parsed = Uri.tryParse(withScheme);
    if (parsed != null &&
        (parsed.path.isEmpty || parsed.path == '/') &&
        isRawIpOrLocalHost(parsed.host)) {
      return '$withScheme/servshop';
    }
    return withScheme;
  }

  static bool isValidBackendDomainInput(
    String rawInput, {
    String? preferredScheme,
  }) {
    final normalized = normalizeBackendDomain(
      rawInput,
      preferredScheme: preferredScheme,
    );
    final uri = Uri.tryParse(normalized);
    if (uri == null) return false;
    final schemeOk = uri.scheme == 'http' || uri.scheme == 'https';
    return schemeOk && uri.host.isNotEmpty && !uri.host.contains(' ');
  }

  static String resolveAjaxEndpointFromDomain(
    String rawInput, {
    String? preferredScheme,
  }) {
    final forcedScheme =
        preferredScheme != null ? normalizeScheme(preferredScheme) : null;
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) {
      final baseDom = normalizeBackendDomain('', preferredScheme: forcedScheme);
      return '$baseDom$ajaxPath';
    }
    var clean = trimmed.replaceAll(RegExp(r'/+$'), '');
    if (forcedScheme != null &&
        RegExp(r'^https?://', caseSensitive: false).hasMatch(clean)) {
      clean = clean.replaceFirst(
        RegExp(r'^https?://', caseSensitive: false),
        '$forcedScheme://',
      );
    }
    if (RegExp(r'\.php(\?.*)?$', caseSensitive: false).hasMatch(clean)) {
      if (RegExp(r'^https?://', caseSensitive: false).hasMatch(clean)) {
        return clean;
      }
      return '${forcedScheme ?? defaultScheme}://$clean';
    }
    if (RegExp(r'/wp-admin$', caseSensitive: false).hasMatch(clean)) {
      final prefixed = RegExp(r'^https?://', caseSensitive: false).hasMatch(clean)
          ? clean
          : '${forcedScheme ?? defaultScheme}://$clean';
      return '$prefixed/admin-ajax.php';
    }
    return '${normalizeBackendDomain(rawInput, preferredScheme: forcedScheme)}$ajaxPath';
  }

  static List<String> candidateAjaxEndpoints(
    String rawInput, {
    String? preferredScheme,
  }) {
    final primary = resolveAjaxEndpointFromDomain(
      rawInput,
      preferredScheme: preferredScheme,
    );
    final ordered = <String>[primary];
    final parsed = Uri.tryParse(primary);
    if (parsed != null && parsed.host.isNotEmpty) {
      final activeScheme =
          preferredScheme != null ? normalizeScheme(preferredScheme) : parsed.scheme;
      final portPart = parsed.hasPort ? ':${parsed.port}' : '';
      final origin = '$activeScheme://${parsed.host}$portPart';

      if (parsed.path.toLowerCase() == '/servshop$ajaxPath'.toLowerCase()) {
        ordered.add('$origin$ajaxPath');
      } else if (parsed.path.toLowerCase() == ajaxPath.toLowerCase()) {
        ordered.add('$origin/servshop$ajaxPath');
      } else {
        ordered.add('$origin/servshop$ajaxPath');
        ordered.add('$origin$ajaxPath');
      }
    }
    return ordered.where((u) => u.trim().isNotEmpty).toSet().toList();
  }
}

class NexusSqlTables {
  static const String usuarios = 'usuarios';
  static const String empresas = 'empresas';
  static const String pessoas = 'pessoas';
  static const String tributos = 'tributos';
  static const String obrigacoes = 'obrigacoes';
  static const String documentosContabeis = 'documentos_contabeis';
  static const String auditoria = 'auditoria';
  static const String notificacoes = 'notificacoes';
  static const String configuracoes = 'configuracoes';
  static const String oportunidades = 'nexus_oportunidades';
  static const String cenariosTributarios = 'nexus_cenarios_tributarios';
  static const String riscosPreditivos = 'nexus_riscos_preditivos';
  static const String propostasContratos = 'nexus_propostas_contratos';
  static const String cobrancasPix = 'nexus_cobrancas_pix';
  static const String garantiasCompensacoes = 'nexus_garantias_compensacoes';
  static const String indicacoes = 'nexus_indicacoes';
  static const String assinaturasPlanos = 'nexus_assinaturas_planos';
  static const String dispositivosFcm = 'nexus_dispositivos_fcm';
  static const String scannerJobs = 'nexus_scanner_jobs';
  static const String helpConfig = 'nexus_help_config';
  static const String complianceConsentimentos = 'nexus_compliance_consentimentos';
  static const String apiCatalogoAdmin = 'nexus_api_catalogo_admin';
  static const String appPricingConfig = 'nexus_app_pricing_config';
  static const String upgradeContratos = 'nexus_upgrade_contratos';
  static const String filaImpressaoRemota = 'nexus_fila_impressao_remota';
  static const String hardwaresCustomizados = 'nexus_hardwares_customizados';
  static const String marketingCanaisConfig = 'nexus_marketing_canais_config';
  static const String marketingPublicacoes = 'nexus_marketing_publicacoes';
  static const String marketingContasOauth = 'nexus_marketing_contas_oauth';
}

class NexusBackendMethods {
  static const String ping = 'nexus_ping';
  static const String bootstrapTables = 'nexus_bootstrap_tables';
  static const String authLogin = 'nexus_auth_login';
  static const String authRegister = 'nexus_auth_register';
  static const String authGoogle = 'nexus_auth_google';
  static const String verifyAppOwner = 'nexus_verify_app_owner';
  static const String ownerToggleTestMode = 'nexus_owner_toggle_test_mode';
  static const String entitlementStatus = 'nexus_entitlement_status';
  static const String empresaUpsert = 'nexus_empresa_upsert';
  static const String empresaListar = 'nexus_empresa_listar';
  static const String cnpjCpfConsultar = 'nexus_cnpj_cpf_consultar';
  static const String cenarioSimular = 'nexus_cenario_simular';
  static const String motorPreditivo = 'nexus_motor_preditivo_analisar';
  static const String documentoOcrIa = 'nexus_documento_ocr_ia';
  static const String documentoPdfUpload = 'nexus_documento_pdf_upload';
  static const String documentoPdfListar = 'nexus_documento_pdf_listar';
  static const String contratoAssinar = 'nexus_contrato_assinar';
  static const String cobrancaPixGerar = 'nexus_cobranca_pix_gerar';
  static const String cobrancaLinkGerar = 'nexus_cobranca_link_gerar';
  static const String cobrancaStatusVerificar = 'nexus_cobranca_status_verificar';
  static const String selicTaxaObter = 'nexus_selic_taxa_obter';
  static const String tributoRegistrar = 'nexus_tributo_registrar';
  static const String obrigacaoAtualizar = 'nexus_obrigacao_atualizar';
  static const String compensacaoRegistrar = 'nexus_compensacao_registrar';
  static const String indicacaoRegistrar = 'nexus_indicacao_registrar';
  static const String scannerExecutar = 'nexus_oportunidade_scanner_executar';
  static const String oportunidadeListar = 'nexus_oportunidade_listar';
  static const String helpConfigObter = 'nexus_help_config_obter';
  static const String adminSaveConfig = 'nexus_admin_save_config';
  static const String helpResponderIa = 'nexus_help_responder_ia';
  static const String helpLiveResponder = 'nexus_help_live_responder';
  static const String ttsSintetizar = 'nexus_tts_sintetizar';
  static const String traduzirTexto = 'nexus_traduzir_texto';
  static const String fcmRegistrar = 'nexus_fcm_registrar';
  static const String complianceRegistrar = 'nexus_compliance_registrar';
  static const String sincronizarHandlerPhp = 'nexus_sincronizar_handler_php';
  static const String ownerApiCatalogObter = 'nexus_owner_api_catalog_obter';
  static const String ownerApiSalvar = 'nexus_owner_api_salvar';
  static const String ownerUpgradeSettingsSalvar =
      'nexus_owner_upgrade_settings_salvar';
  static const String ownerContratosListar = 'nexus_owner_contratos_listar';
  static const String upgradeCotarBackend = 'nexus_upgrade_cotar_backend';
  static const String upgradeCheckoutCriar = 'nexus_upgrade_checkout_criar';
  static const String hardwareRemotoEnfileirar =
      'nexus_hardware_remoto_enfileirar';
  static const String hardwareRemotoListar = 'nexus_hardware_remoto_listar';
  static const String hardwareRemotoAtualizarStatus =
      'nexus_hardware_remoto_atualizar_status';
  static const String hardwareCustomSalvar = 'nexus_hardware_custom_salvar';
  static const String marketingConfigObter = 'nexus_marketing_config_obter';
  static const String marketingCanalTaxaSalvar =
      'nexus_marketing_canal_taxa_salvar';
  static const String marketingOauthConectar = 'nexus_marketing_oauth_conectar';
  static const String marketingPublicarHibrido =
      'nexus_marketing_publicar_hibrido';
}

class NexusRtdbConfig {
  static const String apiKey = 'AIzaSyDmIkOE4qM-djOhha2_PoIaVGTPo08VYpdae';
  static const String authDomain = 'catalogo-dropshipping-b9546.firebaseapp.com';
  static const String databaseUrl =
      'https://catalogo-dropshipping-b9546-default-rtdb.firebaseio.com';
  static const String baseUrl = databaseUrl;
  static const String projectId = 'catalogo-dropshipping-b9546';
  static const String storageBucket = 'catalogo-dropshipping-b9546.firebasestorage.app';
  static const String messagingSenderId = '687748267454';
  static const String appId = '1:687748267454:web:b0c8c2c85f639926f54def';

  static const FirebaseOptions firebaseOptions = FirebaseOptions(
    apiKey: apiKey,
    appId: appId,
    messagingSenderId: messagingSenderId,
    projectId: projectId,
    authDomain: authDomain,
    databaseURL: databaseUrl,
    storageBucket: storageBucket,
  );
}

class NexusRtdbPaths {
  static const String oportunidades = 'nexus_tributario/oportunidades';
  static const String dispositivos = 'nexus_tributario/dispositivos';
  static const String ownerMode = 'nexus_tributario/owner_mode';
  static const String cenariosLive = 'nexus_tributario/cenarios_live';
  static const String cobrancasLive = 'nexus_tributario/cobrancas_live';
  static const String impressaoRemota = 'nexus_tributario/impressao_remota';
  static const String marketing = 'nexus_tributario/marketing';

  static String empresaNotificacoes(int empresaId) =>
      'contabilidade_enterprise/empresas/$empresaId/notificacoes';

  static String empresaNotificacaoItem(int empresaId, String key) =>
      'contabilidade_enterprise/empresas/$empresaId/notificacoes/$key';

  static String oportunidadeItem(String rtdbKey) =>
      'nexus_tributario/oportunidades/$rtdbKey';

  static String cenarioItem(String key) =>
      'nexus_tributario/cenarios_live/$key';

  static String cobrancaItem(String ref) =>
      'nexus_tributario/cobrancas_live/$ref';

  static String dispositivoUsuario(String usuarioId) =>
      'nexus_tributario/dispositivos/$usuarioId';
}
