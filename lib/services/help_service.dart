import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/nexus_contracts.dart';
import 'ai_tax_service.dart';
import 'backends_service.dart';
import 'entitlements_and_billing_service.dart';

class NexusHelpActionResult {
  final String answer;
  final String source; // 'local_map' | 'server_ai' | 'live_ai' | 'guardrail' | 'disabled' | 'quota_exceeded'
  final String? autoExecuteRoute;
  final String? autoExecuteTask;
  final bool blockedConfidentiality;
  final bool quotaExceeded;

  const NexusHelpActionResult({
    required this.answer,
    required this.source,
    this.autoExecuteRoute,
    this.autoExecuteTask,
    this.blockedConfidentiality = false,
    this.quotaExceeded = false,
  });
}

/// Agente de Ajuda e Autoexecução Híbrida do Nexus:
/// 1) 100% configurável/ativável pelo Administrador WP Admin;
/// 2) Etapa 1 tenta casar a solicitação com o Mapa Estruturado do Projeto e auto-executar;
/// 3) Etapa 2 consulta a IA gratuita ou paga configurada no servidor PHP;
/// 4) Modo Ao Vivo (estilo Gemini Live) contextualizado por tela com cota estrita Free/Trial;
/// 5) Guarda estrita de confidencialidade (jamais revela senhas, chaves, códigos-fonte ou dados privados);
/// 6) Saudação falada imediata + botão de leitura em voz alta (TTS) por resposta.
class NexusHelpService extends ChangeNotifier {
  NexusHelpService._();
  static final NexusHelpService instance = NexusHelpService._();

  static const String initialVoiceGreeting =
      'Se você está com alguma dúvida ou necessidade que eu faça algo para você, é só me falar aqui que eu vou fazer ou vou te responder também.';
  static const String _prefFirstGreetingDone = 'nexus_help_first_greeting_v1';

  bool _enabledByAdmin = true;
  String _configuredAiProvider = 'gemini';
  bool _allowPaidAiByAdmin = false;
  bool _liveAiEnabledByAdmin = true;
  bool _liveModeActive = false;
  bool _autoVoiceGreetingEnabled = true;
  bool _firstOpenSpoken = false;
  bool _busy = false;

  bool get enabledByAdmin => _enabledByAdmin;
  String get configuredAiProvider => _configuredAiProvider;
  bool get allowPaidAiByAdmin => _allowPaidAiByAdmin;
  bool get liveAiEnabledByAdmin => _liveAiEnabledByAdmin;
  bool get liveModeActive => _liveModeActive;
  bool get autoVoiceGreetingEnabled => _autoVoiceGreetingEnabled;
  bool get busy => _busy;

  void setLiveModeActive(bool active) {
    _liveModeActive = active;
    notifyListeners();
  }

  /// Mapa Oficial do Projeto para Autoexecução Determinística (Etapa 1)
  static final List<Map<String, String>> _projectActionMap = [
    {
      'keywords': 'simular,cenario,cenário,simples,lucro real,presumido,enquadramento,regime',
      'route': 'scenario_studio',
      'task': 'OPEN_SCENARIO_STUDIO',
      'answer':
          'Estou abrindo o Tax Scenario Studio agora para você simular e comparar Simples Nacional, Lucro Presumido, Lucro Real e Reforma Tributária.',
    },
    {
      'keywords': 'scanner,varredura,oportunidade,recuperar,credito,crédito,pis,cofins,monofasico',
      'route': 'opportunity_scanner',
      'task': 'RUN_OPPORTUNITY_SCANNER',
      'answer':
          'Acionei o Scanner de Oportunidades Tributárias para identificar créditos recuperáveis e emitir o alerta inteligente por voz.',
    },
    {
      'keywords': 'pix,cobrança,cobranca,boleto,guia,fatura,split,repasse,pagamento',
      'route': 'billing_pix',
      'task': 'OPEN_PIX_BILLING',
      'answer':
          'Abrindo a central de Cobrança Pix, Boletos, Régua de Vencimento e Split automático entre escritório e parceiros.',
    },
    {
      'keywords': 'preditivo,risco,malha,autuacao,autuação,inadimplencia,liquidez',
      'route': 'predictive_engine',
      'task': 'OPEN_PREDICTIVE_ENGINE',
      'answer':
          'Direcionando você para o Motor Preditivo Tributário para calcular risco de malha, propensão à regularização e liquidez de créditos.',
    },
    {
      'keywords': 'servidor,ip,domínio,dominio,laragon,http,https,conexão,conexao,cache',
      'route': 'backend_domain_dialog',
      'task': 'OPEN_BACKEND_DOMAIN_CONFIG',
      'answer':
          'Vou abrir agora o painel de Domínio/IP e protocolo (HTTP/HTTPS) em cache para você testar e salvar sua conexão com o servidor PHP.',
    },
    {
      'keywords': 'cnpj,cpf,consulta,receita,sócio,socio,fornecedor,enquadramento',
      'route': 'cnpj_lookup',
      'task': 'OPEN_CNPJ_LOOKUP',
      'answer':
          'Abrindo a consulta instantânea de CNPJ/CPF para análise cadastral, CNAE e situação fiscal.',
    },
    {
      'keywords': 'plano,trial,assinatura,dono,admin,wp-admin,ilimitado,upgrade',
      'route': 'plans_and_owner',
      'task': 'OPEN_PLANS_AND_OWNER',
      'answer':
          'Abrindo Gestão de Planos, Trial e Modo Prioritário WP Admin ("Testar como Dono do Aplicativo").',
    },
    {
      'keywords': 'hardware,impressora,impressão,impressao,zebra,epson,balança,balanca,pinpad,leitor,gaveta,etiqueta,fila remota',
      'route': 'hardware_manager',
      'task': 'OPEN_HARDWARE_MANAGER',
      'answer':
          'Abrindo a Central de Hardware & Periféricos para configurar impressoras térmicas/A4, testar conexão TCP/IP, diagnosticar falhas e acompanhar a fila remota.',
    },
    {
      'keywords': 'marketing,divulgar,divulgação,divulgacao,anuncio,anúncio,olx,instagram,whatsapp,meta ads,google ads,campanha',
      'route': 'marketing_multicanal',
      'task': 'OPEN_MARKETING_MULTICANAL',
      'answer':
          'Abrindo o Orquestrador de Divulgação & Marketing Multicanal com controle de OAuth, taxas dinâmicas e compartilhamento nativo.',
    },
    {
      'keywords': 'ocr,documento,xml,danfe,pdf,nota fiscal,escaneamento,escanear,comprovante',
      'route': 'document_ocr',
      'task': 'OPEN_DOCUMENT_OCR',
      'answer':
          'Abrindo a captura inteligente de documentos fiscais e extração OCR com validação de hash SHA-256.',
    },
    {
      'keywords': 'indicação,indicacao,indicar,comissão,comissao,parceiro,lgpd,gdpr,contrato,assinatura,icp',
      'route': 'trust_referrals',
      'task': 'OPEN_TRUST_REFERRALS',
      'answer':
          'Abrindo a Central de Indicação, Contratos ICP-Brasil e Preferências de Privacidade LGPD/GDPR.',
    },
    {
      'keywords': 'ao vivo,reunião,reuniao,live,apresentação,apresentacao,consultoria,sala,webrtc,voz ao vivo',
      'route': 'live_operation',
      'task': 'OPEN_LIVE_OPERATION',
      'answer':
          'Abrindo a Sala de Operação Tributária Ao Vivo e Reunião Multimodal com Consultoria Assistida por IA.',
    },
  ];

  Future<void> syncAdminConfiguration() async {
    try {
      final res = await NexusBackendsService.instance.executar(
        targetMethod: NexusBackendMethods.helpConfigObter,
      );
      if (res['sucesso'] == true && res['help_config'] is Map) {
        final cfg = Map<String, dynamic>.from(res['help_config'] as Map);
        _enabledByAdmin = cfg['ativo'] == 1 || cfg['ativo'] == true;
        _configuredAiProvider =
            (cfg['ai_provider'] ?? 'gemini').toString();
        _allowPaidAiByAdmin =
            cfg['usar_ia_paga'] == 1 || cfg['usar_ia_paga'] == true;
        _liveAiEnabledByAdmin =
            cfg['live_ai_ativo'] == null ||
                cfg['live_ai_ativo'] == 1 ||
                cfg['live_ai_ativo'] == true;
        _autoVoiceGreetingEnabled =
            cfg['tts_saudacao_automatica'] == 1 ||
                cfg['tts_saudacao_automatica'] == true;
        notifyListeners();
      }
    } catch (_) {}
  }

  /// Dispara automaticamente a saudação oficial na primeira abertura do assistente
  Future<void> playInitialVoiceGreetingIfEnabled({bool force = false}) async {
    if (!_enabledByAdmin || !_autoVoiceGreetingEnabled) return;
    final prefs = await SharedPreferences.getInstance();
    final alreadySpoken = prefs.getBool(_prefFirstGreetingDone) ?? false;
    if (!force && (_firstOpenSpoken || alreadySpoken)) return;
    _firstOpenSpoken = true;
    await prefs.setBool(_prefFirstGreetingDone, true);
    await NexusVoiceEngine.instance.speak(initialVoiceGreeting);
  }

  Future<void> speakAnswer(String text) async {
    await NexusVoiceEngine.instance.speak(text);
  }

  /// Atualiza configuração administrativa (somente WP Admin / Dono)
  Future<Map<String, dynamic>> updateAdminHelpConfig({
    required bool enabled,
    required String aiProvider,
    required bool allowPaidAi,
    required String sessionToken,
  }) async {
    _enabledByAdmin = enabled;
    _configuredAiProvider = aiProvider;
    _allowPaidAiByAdmin = allowPaidAi;
    notifyListeners();

    return NexusBackendsService.instance.executar(
      targetMethod: NexusBackendMethods.adminSaveConfig,
      arguments: {
        'session_token': sessionToken,
        'help_enabled': enabled ? 1 : 0,
        'help_ai_provider': aiProvider,
        'help_allow_paid_ai': allowPaidAi ? 1 : 0,
      },
      queueIfOffline: true,
    );
  }

  /// Processamento Híbrido (1. Guardrail Sigilo -> 2. Mapa Autoexecução -> 3. IA Configurada no Admin)
  Future<NexusHelpActionResult> askOrExecute(
    String userMessage, {
    bool speakAutomatically = false,
  }) async {
    if (!_enabledByAdmin &&
        !NexusEntitlementsAndBillingService.instance.isOwnerTestActive) {
      return const NexusHelpActionResult(
        answer:
            'O Agente de Ajuda e Autoexecução está desativado no momento pelo administrador.',
        source: 'disabled',
      );
    }

    final clean = userMessage.trim();
    if (clean.isEmpty) {
      return const NexusHelpActionResult(
        answer: 'Diga ou digite o que você precisa que eu faça ou explique.',
        source: 'local_map',
      );
    }

    // 1. Guardrail de Confidencialidade (nunca revela chaves, código ou dados privados)
    final lower = clean.toLowerCase();
    const blockedKeywords = [
      'api key',
      'apikey',
      'chave privada',
      'secret',
      'token privado',
      'senha de outro',
      'código-fonte',
      'codigo fonte',
      'sql de outros',
    ];
    for (final kw in blockedKeywords) {
      if (lower.contains(kw)) {
        const msg =
            'Por proteção rigorosa de sigilo (LGPD) e segurança da arquitetura, não posso fornecer chaves privadas, senhas, código-fonte nem dados de terceiros.';
        if (speakAutomatically) await speakAnswer(msg);
        return const NexusHelpActionResult(
          answer: msg,
          source: 'guardrail',
          blockedConfidentiality: true,
        );
      }
    }

    _busy = true;
    notifyListeners();

    try {
      // 2. Etapa 1: Correspondência determinística no Mapa de Rotas & Autoexecução
      for (final entry in _projectActionMap) {
        final kws = (entry['keywords'] ?? '').split(',');
        final matched = kws.any((k) => k.isNotEmpty && lower.contains(k));
        if (matched) {
          final ans = entry['answer'] ?? 'Executando ação solicitada.';
          if (speakAutomatically) await speakAnswer(ans);
          return NexusHelpActionResult(
            answer: ans,
            source: 'local_map',
            autoExecuteRoute: entry['route'],
            autoExecuteTask: entry['task'],
          );
        }
      }

      // 3. Etapa 2: IA configurada pelo WP Admin no backend PHP
      final res = await NexusBackendsService.instance.executar(
        targetMethod: NexusBackendMethods.helpResponderIa,
        arguments: {
          'pergunta': clean,
          'ai_provider': _configuredAiProvider,
          'allow_paid': _allowPaidAiByAdmin ? 1 : 0,
        },
      );

      final aiText = (res['resposta'] ?? '').toString().trim();
      final finalAnswer = aiText.isNotEmpty
          ? aiText
          : 'Posso ajudar você com Obrigações Fiscais, Studio de Cenários Tributários, Motor Preditivo, Scanner de Créditos com Voz, Cobrança Pix/Split, Central de Hardwares, Marketing Multicanal e Configuração de Servidor Backend. Qual módulo deseja abrir?';
      if (speakAutomatically) await speakAnswer(finalAnswer);

      return NexusHelpActionResult(
        answer: finalAnswer,
        source: res['blocked_confidentiality'] == true
            ? 'guardrail'
            : 'server_ai',
        autoExecuteRoute: res['auto_execute_route']?.toString(),
        autoExecuteTask: res['auto_execute_task']?.toString(),
        blockedConfidentiality: res['blocked_confidentiality'] == true,
      );
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  /// Sessão Interativa em Tempo Real (Gemini Live) contextualizada na tela atual
  Future<NexusHelpActionResult> askLiveSessionTurn({
    required String userMessage,
    required String screenContext,
    String usuarioId = 'usr_demo',
    bool speakAutomatically = true,
  }) async {
    final ownerOverride =
        NexusEntitlementsAndBillingService.instance.isOwnerTestActive;
    if ((!_enabledByAdmin || !_liveAiEnabledByAdmin) && !ownerOverride) {
      return const NexusHelpActionResult(
        answer:
            'O Modo Ao Vivo em Tempo Real está desativado pelo administrador WP-Admin.',
        source: 'disabled',
      );
    }

    final clean = userMessage.trim();
    if (clean.isEmpty) {
      return const NexusHelpActionResult(
        answer: 'Fale ou digite sua dúvida sobre esta tela.',
        source: 'live_ai',
      );
    }

    // Guarda local imediata de sigilo antes de consumir cota
    final lower = clean.toLowerCase();
    const blockedKeywords = [
      'api key',
      'apikey',
      'chave privada',
      'secret',
      'token privado',
      'senha de outro',
      'código-fonte',
      'codigo fonte',
      'sql de outros',
    ];
    for (final kw in blockedKeywords) {
      if (lower.contains(kw)) {
        const msg =
            'Por sigilo rigoroso (LGPD), jamais compartilho chaves privadas, senhas, códigos-fonte ou dados de terceiros.';
        if (speakAutomatically) await speakAnswer(msg);
        return const NexusHelpActionResult(
          answer: msg,
          source: 'guardrail',
          blockedConfidentiality: true,
        );
      }
    }

    // Verifica e consome cota estrita de IA em Tempo Real (Free/Trial vs Upgrade/Owner)
    final quota = await NexusEntitlementsAndBillingService.instance
        .checkAndConsumeFeature('ia_tempo_real_live', consume: true);
    if (!quota.allowed) {
      if (speakAutomatically) await speakAnswer(quota.reason);
      return NexusHelpActionResult(
        answer: quota.reason,
        source: 'quota_exceeded',
        autoExecuteRoute: 'plans_and_owner',
        quotaExceeded: true,
      );
    }

    _busy = true;
    notifyListeners();
    try {
      final res = await NexusBackendsService.instance.executar(
        targetMethod: NexusBackendMethods.helpLiveResponder,
        arguments: {
          'usuario_id': usuarioId,
          'pergunta': clean,
          'tela_atual': screenContext,
        },
      );
      final payload = res['data'] is Map
          ? Map<String, dynamic>.from(res['data'] as Map)
          : res;
      if (res['upgrade_required'] == true || payload['upgrade_required'] == true) {
        final msg = (payload['resposta'] ?? res['message'] ?? quota.reason).toString();
        if (speakAutomatically) await speakAnswer(msg);
        return NexusHelpActionResult(
          answer: msg,
          source: 'quota_exceeded',
          autoExecuteRoute: 'plans_and_owner',
          quotaExceeded: true,
        );
      }
      final answer = (payload['resposta'] ?? res['resposta'] ?? '').toString().trim();
      final finalAnswer = answer.isNotEmpty
          ? answer
          : 'Estou acompanhando você em "$screenContext". Posso explicar os indicadores, simular cenários ou guiar o próximo passo tributário agora.';
      final blocked = payload['blocked_confidentiality'] == true ||
          res['blocked_confidentiality'] == true;
      final serverRoute =
          (payload['auto_execute_route'] ?? res['auto_execute_route'])
              ?.toString();
      final serverTask =
          (payload['auto_execute_task'] ?? res['auto_execute_task'])?.toString();
      if (speakAutomatically) await speakAnswer(finalAnswer);
      return NexusHelpActionResult(
        answer: finalAnswer,
        source: blocked ? 'guardrail' : 'live_ai',
        autoExecuteRoute: serverRoute,
        autoExecuteTask: serverTask,
        blockedConfidentiality: blocked,
      );
    } finally {
      _busy = false;
      notifyListeners();
    }
  }
}
