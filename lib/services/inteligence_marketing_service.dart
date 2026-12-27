import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../config/nexus_contracts.dart';
import '../config/nexus_theme.dart';
import 'auth_service.dart';
import 'backends_service.dart';
import 'entitlements_and_billing_service.dart';

enum MarketingSegment {
  institutional('institutional', 'Serviços / Consultoria / Próprio App'),
  product('product', 'Produtos / Infoprodutos / Planos'),
  vehicle('vehicle', 'Veículos / Frota'),
  realEstate('real_estate', 'Imóveis / Patrimônio');

  final String code;
  final String label;
  const MarketingSegment(this.code, this.label);

  static MarketingSegment fromCode(String raw) {
    return MarketingSegment.values.firstWhere(
      (s) => s.code == raw,
      orElse: () => MarketingSegment.institutional,
    );
  }
}

enum WhatsAppDispatchMode {
  manual('manual', 'Envio Manual Individual'),
  allContacts('all', 'Transmissão Contatos Permitidos'),
  funnel('funnel', 'Funil Sequencial Automático');

  final String code;
  final String label;
  const WhatsAppDispatchMode(this.code, this.label);
}

class AdListing {
  final String title;
  final String description;
  final double priceBrl;
  final MarketingSegment segment;
  final String sourceOwner; // 'client_user' ou 'app_owner'
  final String whatsappNumber;
  final WhatsAppDispatchMode whatsappMode;
  final String destinationUrl;

  const AdListing({
    required this.title,
    required this.description,
    this.priceBrl = 0.0,
    this.segment = MarketingSegment.institutional,
    this.sourceOwner = 'client_user',
    this.whatsappNumber = '',
    this.whatsappMode = WhatsAppDispatchMode.manual,
    this.destinationUrl = '',
  });

  Map<String, dynamic> toJson() => {
        'title': title,
        'description': description,
        'price_brl': priceBrl,
        'segment': segment.code,
        'source_owner': sourceOwner,
        'whatsapp_number': whatsappNumber,
        'whatsapp_mode': whatsappMode.code,
        'destination_url': destinationUrl,
      };
}

class ChannelRatePolicy {
  final int minIntervalSec;
  final int maxPerHour;
  final int maxPerDay;

  const ChannelRatePolicy({
    this.minIntervalSec = 120,
    this.maxPerHour = 10,
    this.maxPerDay = 40,
  });

  factory ChannelRatePolicy.fromJson(Map<String, dynamic> m) {
    return ChannelRatePolicy(
      minIntervalSec: (m['min_interval_sec'] as num?)?.toInt() ?? 120,
      maxPerHour: (m['max_per_hour'] as num?)?.toInt() ?? 10,
      maxPerDay: (m['max_per_day'] as num?)?.toInt() ?? 40,
    );
  }
}

class PublishChannelConfig {
  final String canalId;
  final String nome;
  final String modoIntegracao;
  final String segmentoCompativel;
  final bool isSponsored;
  final bool enabled;
  final double baseFeeBrl;
  final double profitMarginBrl;
  final double finalFeeBrl;
  final ChannelRatePolicy ratePolicy;

  const PublishChannelConfig({
    required this.canalId,
    required this.nome,
    required this.modoIntegracao,
    required this.segmentoCompativel,
    required this.isSponsored,
    required this.enabled,
    required this.baseFeeBrl,
    required this.profitMarginBrl,
    required this.finalFeeBrl,
    required this.ratePolicy,
  });

  bool isCompatibleWith(MarketingSegment seg) {
    if (segmentoCompativel == 'todos' || segmentoCompativel.isEmpty) return true;
    return segmentoCompativel.split(',').map((e) => e.trim()).contains(seg.code);
  }

  factory PublishChannelConfig.fromJson(Map<String, dynamic> m) {
    final base = (m['base_fee_brl'] as num?)?.toDouble() ?? 0.0;
    final margin = (m['profit_margin_brl'] as num?)?.toDouble() ?? 0.0;
    final fin = (m['final_fee_brl'] as num?)?.toDouble() ?? (base + margin);
    return PublishChannelConfig(
      canalId: (m['canal_id'] ?? '').toString(),
      nome: (m['nome'] ?? '').toString(),
      modoIntegracao: (m['modo_integracao'] ?? 'API_OFICIAL').toString(),
      segmentoCompativel: (m['segmento_compativel'] ?? 'todos').toString(),
      isSponsored: m['is_sponsored'] == 1 || m['is_sponsored'] == true,
      enabled: m['enabled'] == 1 || m['enabled'] == true,
      baseFeeBrl: base,
      profitMarginBrl: margin,
      finalFeeBrl: fin,
      ratePolicy: ChannelRatePolicy.fromJson(m),
    );
  }
}

class UserChannelConnection {
  final String canalId;
  final String accountLabel;
  final String oauthStatus;
  final String connectedAt;

  const UserChannelConnection({
    required this.canalId,
    required this.accountLabel,
    required this.oauthStatus,
    this.connectedAt = '',
  });

  factory UserChannelConnection.fromJson(Map<String, dynamic> m) {
    return UserChannelConnection(
      canalId: (m['canal_id'] ?? '').toString(),
      accountLabel: (m['account_label'] ?? '').toString(),
      oauthStatus: (m['oauth_status'] ?? 'CONECTADO').toString(),
      connectedAt: (m['connected_at'] ?? '').toString(),
    );
  }
}

class SponsoredCampaignConfig {
  final double dailyBudgetBrl;
  final int durationDays;
  final String objective;

  const SponsoredCampaignConfig({
    this.dailyBudgetBrl = 30.0,
    this.durationDays = 7,
    this.objective = 'LEADS_WHATSAPP',
  });

  double get totalBudgetBrl => dailyBudgetBrl * durationDays;

  Map<String, dynamic> toJson() => {
        'daily_budget_brl': dailyBudgetBrl,
        'duration_days': durationDays,
        'total_budget_brl': totalBudgetBrl,
        'objective': objective,
      };
}

class AiProviderOption {
  final String id;
  final String label;
  const AiProviderOption(this.id, this.label);
}

class PublishResult {
  final String channelId;
  final String status; // 'published', 'queued', 'requires_action', 'failed'
  final String detail;
  final String? externalUrl;
  final String? screenshotBase64;

  const PublishResult({
    required this.channelId,
    required this.status,
    required this.detail,
    this.externalUrl,
    this.screenshotBase64,
  });

  factory PublishResult.fromJson(String channelId, Map<String, dynamic> m) {
    return PublishResult(
      channelId: channelId,
      status: (m['status'] ?? 'queued').toString(),
      detail: (m['detail'] ?? m['message'] ?? 'Processado').toString(),
      externalUrl: m['external_url']?.toString(),
      screenshotBase64: m['screenshot_base64']?.toString(),
    );
  }
}

/// Serviço Híbrido de Divulgação & Marketing Multicanal:
/// - Roteamento por segmento e compatibilidade de canais
/// - Cobrança dinâmica por checkbox (soma/subtração instantânea + teto Meta/Google Ads)
/// - Modo Dono Institucional (source_owner = 'app_owner') + Edição WP-Admin de taxas/margens
/// - Integração OAuth por canal, Vitrine Próprio App, WhatsApp (Manual/Todos/Funil)
/// - Orquestração API Oficial + Worker Playwright Anti-Ban com captura requires_action
/// - Compartilhamento nativo "Compartilhar com..." (share_plus para Mobile & Windows)
class NexusInteligenceMarketingService extends ChangeNotifier {
  NexusInteligenceMarketingService._();
  static final NexusInteligenceMarketingService instance =
      NexusInteligenceMarketingService._();

  static const List<AiProviderOption> aiProviders = [
    AiProviderOption('gemini', 'Google Gemini (Padrão Nexus)'),
    AiProviderOption('openai', 'OpenAI GPT-4o'),
    AiProviderOption('claude', 'Anthropic Claude 3.7'),
    AiProviderOption('deepseek', 'DeepSeek R1'),
    AiProviderOption('local_rules', 'Copywriter Determinístico Local (Gratuito)'),
  ];

  final List<PublishChannelConfig> _channels = [];
  final Map<String, UserChannelConnection> _oauthConnections = {};
  final List<Map<String, dynamic>> _publications = [];
  bool _loading = false;

  List<PublishChannelConfig> get channels => List.unmodifiable(_channels);
  Map<String, UserChannelConnection> get oauthConnections =>
      Map.unmodifiable(_oauthConnections);
  List<Map<String, dynamic>> get publications => List.unmodifiable(_publications);
  bool get loading => _loading;

  Future<void> loadConfig({String? usuarioId}) async {
    _loading = true;
    notifyListeners();
    try {
      final uid = usuarioId ??
          NexusAuthService.instance.currentSession?.usuarioId ??
          'usr_demo';
      final res = await NexusBackendsService.instance.executar(
        targetMethod: NexusBackendMethods.marketingConfigObter,
        arguments: {'usuario_id': uid},
      );
      final inner = res['data'] is Map
          ? Map<String, dynamic>.from(res['data'] as Map)
          : res;
      if (inner['canais'] is List && (inner['canais'] as List).isNotEmpty) {
        _channels
          ..clear()
          ..addAll((inner['canais'] as List)
              .whereType<Map>()
              .map((m) => PublishChannelConfig.fromJson(Map<String, dynamic>.from(m))));
      } else if (_channels.isEmpty) {
        _seedOfflineDefaults();
      }
      if (inner['contas_oauth'] is List) {
        _oauthConnections.clear();
        for (final row in (inner['contas_oauth'] as List).whereType<Map>()) {
          final conn = UserChannelConnection.fromJson(Map<String, dynamic>.from(row));
          if (conn.canalId.isNotEmpty) {
            _oauthConnections[conn.canalId] = conn;
          }
        }
      }
      if (inner['publicacoes'] is List) {
        _publications
          ..clear()
          ..addAll((inner['publicacoes'] as List)
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m)));
      }
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  void _seedOfflineDefaults() {
    final defaults = [
      {'canal_id': 'proprio_app', 'nome': 'Vitrine Interna Nexus (Próprio App)', 'modo_integracao': 'INTERNAL_DIRECT', 'segmento_compativel': 'todos', 'is_sponsored': 0, 'enabled': 1, 'base_fee_brl': 0.0, 'profit_margin_brl': 0.0},
      {'canal_id': 'whatsapp', 'nome': 'WhatsApp (Manual / Todos / Funil)', 'modo_integracao': 'API_OU_DIRECT', 'segmento_compativel': 'todos', 'is_sponsored': 0, 'enabled': 1, 'base_fee_brl': 0.0, 'profit_margin_brl': 5.0},
      {'canal_id': 'olx', 'nome': 'OLX Brasil', 'modo_integracao': 'HIBRIDO_API_E_PLAYWRIGHT', 'segmento_compativel': 'todos', 'is_sponsored': 0, 'enabled': 1, 'base_fee_brl': 9.9, 'profit_margin_brl': 10.0},
      {'canal_id': 'facebook_marketplace', 'nome': 'Facebook Marketplace', 'modo_integracao': 'HIBRIDO_PLAYWRIGHT', 'segmento_compativel': 'todos', 'is_sponsored': 0, 'enabled': 1, 'base_fee_brl': 7.9, 'profit_margin_brl': 10.0},
      {'canal_id': 'instagram', 'nome': 'Instagram Profissional (Graph API)', 'modo_integracao': 'API_OFICIAL', 'segmento_compativel': 'todos', 'is_sponsored': 0, 'enabled': 1, 'base_fee_brl': 9.9, 'profit_margin_brl': 10.0},
      {'canal_id': 'meta_ads', 'nome': 'Meta Ads (Tráfego Pago)', 'modo_integracao': 'API_OFICIAL_SPONSORED', 'segmento_compativel': 'todos', 'is_sponsored': 1, 'enabled': 1, 'base_fee_brl': 19.9, 'profit_margin_brl': 20.0},
      {'canal_id': 'google_ads', 'nome': 'Google Ads (Patrocinado)', 'modo_integracao': 'API_OFICIAL_SPONSORED', 'segmento_compativel': 'todos', 'is_sponsored': 1, 'enabled': 1, 'base_fee_brl': 19.9, 'profit_margin_brl': 20.0},
      {'canal_id': 'google_business_profile', 'nome': 'Google Perfil da Empresa', 'modo_integracao': 'API_OFICIAL', 'segmento_compativel': 'todos', 'is_sponsored': 0, 'enabled': 1, 'base_fee_brl': 7.9, 'profit_margin_brl': 8.0},
      {'canal_id': 'mercado_livre', 'nome': 'Mercado Livre', 'modo_integracao': 'API_OFICIAL', 'segmento_compativel': 'product,vehicle,institutional', 'is_sponsored': 0, 'enabled': 1, 'base_fee_brl': 9.9, 'profit_margin_brl': 10.0},
      {'canal_id': 'tiktok', 'nome': 'TikTok Business / Content API', 'modo_integracao': 'API_OFICIAL', 'segmento_compativel': 'todos', 'is_sponsored': 0, 'enabled': 1, 'base_fee_brl': 9.9, 'profit_margin_brl': 10.0},
      {'canal_id': 'webmotors', 'nome': 'Webmotors', 'modo_integracao': 'API_OFICIAL', 'segmento_compativel': 'vehicle', 'is_sponsored': 0, 'enabled': 1, 'base_fee_brl': 14.9, 'profit_margin_brl': 15.0},
      {'canal_id': 'icarros', 'nome': 'iCarros', 'modo_integracao': 'API_OFICIAL', 'segmento_compativel': 'vehicle', 'is_sponsored': 0, 'enabled': 1, 'base_fee_brl': 12.9, 'profit_margin_brl': 12.0},
      {'canal_id': 'mobiauto', 'nome': 'Mobiauto', 'modo_integracao': 'API_OFICIAL', 'segmento_compativel': 'vehicle', 'is_sponsored': 0, 'enabled': 1, 'base_fee_brl': 12.9, 'profit_margin_brl': 12.0},
      {'canal_id': 'zap_imoveis', 'nome': 'ZAP Imóveis', 'modo_integracao': 'API_OFICIAL', 'segmento_compativel': 'real_estate', 'is_sponsored': 0, 'enabled': 1, 'base_fee_brl': 14.9, 'profit_margin_brl': 15.0},
      {'canal_id': 'vivareal', 'nome': 'VivaReal', 'modo_integracao': 'API_OFICIAL', 'segmento_compativel': 'real_estate', 'is_sponsored': 0, 'enabled': 1, 'base_fee_brl': 14.9, 'profit_margin_brl': 15.0},
      {'canal_id': 'quintoandar', 'nome': 'QuintoAndar', 'modo_integracao': 'HIBRIDO_API', 'segmento_compativel': 'real_estate', 'is_sponsored': 0, 'enabled': 1, 'base_fee_brl': 14.9, 'profit_margin_brl': 15.0},
      {'canal_id': 'imovelweb', 'nome': 'Imovelweb', 'modo_integracao': 'API_OFICIAL', 'segmento_compativel': 'real_estate', 'is_sponsored': 0, 'enabled': 1, 'base_fee_brl': 12.9, 'profit_margin_brl': 12.0},
      {'canal_id': 'chaves_na_mao', 'nome': 'Chaves na Mão', 'modo_integracao': 'HIBRIDO_API', 'segmento_compativel': 'vehicle,real_estate', 'is_sponsored': 0, 'enabled': 1, 'base_fee_brl': 9.9, 'profit_margin_brl': 10.0},
    ];
    _channels
      ..clear()
      ..addAll(defaults.map(PublishChannelConfig.fromJson));
  }

  /// Calcula dinamicamente soma de taxas por canal + orçamento patrocinado (zero custo para app_owner institucional)
  double calculateTotalInvestment({
    required Set<String> selectedChannels,
    required String sourceOwner,
    SponsoredCampaignConfig? sponsoredConfig,
  }) {
    if (sourceOwner == 'app_owner') return 0.0;
    double fees = 0.0;
    bool hasSponsored = false;
    for (final c in _channels) {
      if (selectedChannels.contains(c.canalId)) {
        fees += c.finalFeeBrl;
        if (c.isSponsored) hasSponsored = true;
      }
    }
    final adsBudget = (hasSponsored && sponsoredConfig != null)
        ? sponsoredConfig.totalBudgetBrl
        : 0.0;
    return fees + adsBudget;
  }

  Future<Map<String, dynamic>> connectChannelOAuth({
    required String canalId,
    required String accountLabel,
    String accessToken = '',
  }) async {
    final uid = NexusAuthService.instance.currentSession?.usuarioId ?? 'usr_demo';
    final res = await NexusBackendsService.instance.executar(
      targetMethod: NexusBackendMethods.marketingOauthConectar,
      arguments: {
        'usuario_id': uid,
        'canal_id': canalId,
        'account_label': accountLabel,
        'access_token': accessToken,
        'oauth_status': 'CONECTADO',
      },
      queueIfOffline: true,
    );
    _oauthConnections[canalId] = UserChannelConnection(
      canalId: canalId,
      accountLabel: accountLabel,
      oauthStatus: 'CONECTADO',
      connectedAt: DateTime.now().toIso8601String(),
    );
    notifyListeners();
    return res;
  }

  Future<Map<String, dynamic>> disconnectChannelOAuth({
    required String canalId,
  }) async {
    final uid = NexusAuthService.instance.currentSession?.usuarioId ?? 'usr_demo';
    final res = await NexusBackendsService.instance.executar(
      targetMethod: NexusBackendMethods.marketingOauthConectar,
      arguments: {
        'usuario_id': uid,
        'canal_id': canalId,
        'oauth_status': 'DESCONECTADO',
      },
      queueIfOffline: true,
    );
    _oauthConnections.remove(canalId);
    notifyListeners();
    return res;
  }

  Future<Map<String, dynamic>> saveOwnerChannelPricing({
    required String sessionToken,
    required String canalId,
    required double baseFeeBrl,
    required double profitMarginBrl,
    required bool enabled,
    required ChannelRatePolicy ratePolicy,
  }) async {
    final res = await NexusBackendsService.instance.executar(
      targetMethod: NexusBackendMethods.marketingCanalTaxaSalvar,
      arguments: {
        'session_token': sessionToken,
        'canal_id': canalId,
        'base_fee_brl': baseFeeBrl,
        'profit_margin_brl': profitMarginBrl,
        'enabled': enabled ? 1 : 0,
        'min_interval_sec': ratePolicy.minIntervalSec,
        'max_per_hour': ratePolicy.maxPerHour,
        'max_per_day': ratePolicy.maxPerDay,
      },
    );
    await loadConfig();
    return res;
  }

  Future<({bool ok, String message, List<PublishResult> results})>
      publishHybridCampaign({
    required AdListing listing,
    required Set<String> selectedChannels,
    SponsoredCampaignConfig? sponsoredConfig,
    String aiProvider = 'gemini',
  }) async {
    final session = NexusAuthService.instance.currentSession;
    final total = calculateTotalInvestment(
      selectedChannels: selectedChannels,
      sourceOwner: listing.sourceOwner,
      sponsoredConfig: sponsoredConfig,
    );

    final res = await NexusBackendsService.instance.executar(
      targetMethod: NexusBackendMethods.marketingPublicarHibrido,
      arguments: {
        'usuario_id': session?.usuarioId ?? 'usr_demo',
        'session_token': session?.sessionToken ?? '',
        'source_owner': listing.sourceOwner,
        'segment': listing.segment.code,
        'titulo': listing.title,
        'descricao': listing.description,
        'preco': listing.priceBrl,
        'canais': selectedChannels.toList(),
        'ai_provider': aiProvider,
        'whatsapp_mode': listing.whatsappMode.code,
        'whatsapp_number': listing.whatsappNumber,
        'sponsored': sponsoredConfig?.toJson(),
        'orcamento_total_brl': total,
      },
      queueIfOffline: true,
    );

    final inner = res['data'] is Map
        ? Map<String, dynamic>.from(res['data'] as Map)
        : res;
    final rawResults = inner['resultados'] ?? inner['results'];
    final parsed = <PublishResult>[];
    if (rawResults is Map) {
      rawResults.forEach((k, v) {
        if (v is Map) {
          parsed.add(
            PublishResult.fromJson(k.toString(), Map<String, dynamic>.from(v)),
          );
        }
      });
    } else {
      for (final ch in selectedChannels) {
        final isDirectInternal = ch == 'proprio_app';
        parsed.add(
          PublishResult(
            channelId: ch,
            status: isDirectInternal ? 'published' : 'queued',
            detail: isDirectInternal
                ? 'Publicado diretamente na vitrine interna Nexus.'
                : 'Campanha enfileirada em modo offline para sincronização com o orquestrador PHP/Worker.',
          ),
        );
      }
    }

    await loadConfig();
    return (
      ok: res['sucesso'] != false,
      message: (res['message'] ?? 'Publicação multicanal executada!').toString(),
      results: parsed,
    );
  }

  /// Compartilhamento nativo do SO ("Compartilhar com...") em Mobile e Desktop Windows (touch/mouse)
  Future<void> shareListingWithNativeOs(AdListing listing) async {
    final msg = '${listing.title}\n\n${listing.description}'
        '${listing.priceBrl > 0 ? '\nInvestimento: R\$ ${listing.priceBrl.toStringAsFixed(2)}' : ''}'
        '${listing.destinationUrl.isNotEmpty ? '\nSaiba mais: ${listing.destinationUrl}' : ''}';
    await Share.share(msg, subject: listing.title);
  }
}

/// Painel Interativo Completo de Divulgação Multicanal (Modo Usuário/Indicação & Modo Dono Institucional WP-Admin)
class NexusMultichannelMarketingSheet extends StatefulWidget {
  final String initialTitle;
  final String initialDescription;
  final double initialPrice;
  final MarketingSegment initialSegment;
  final String sourceOwner; // 'client_user' | 'app_owner'

  const NexusMultichannelMarketingSheet({
    super.key,
    this.initialTitle = '',
    this.initialDescription = '',
    this.initialPrice = 0.0,
    this.initialSegment = MarketingSegment.institutional,
    this.sourceOwner = 'client_user',
  });

  static Future<void> show(
    BuildContext context, {
    String initialTitle = '',
    String initialDescription = '',
    double initialPrice = 0.0,
    MarketingSegment initialSegment = MarketingSegment.institutional,
    String sourceOwner = 'client_user',
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: NexusTheme.bgDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (_) => SizedBox(
        height: 650,
        child: NexusMultichannelMarketingSheet(
          initialTitle: initialTitle,
          initialDescription: initialDescription,
          initialPrice: initialPrice,
          initialSegment: initialSegment,
          sourceOwner: sourceOwner,
        ),
      ),
    );
  }

  @override
  State<NexusMultichannelMarketingSheet> createState() =>
      _NexusMultichannelMarketingSheetState();
}

class _NexusMultichannelMarketingSheetState
    extends State<NexusMultichannelMarketingSheet> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _priceCtrl;
  final _dailyBudgetCtrl = TextEditingController(text: '35.00');
  final _daysCtrl = TextEditingController(text: '7');
  final _whatsCtrl = TextEditingController();

  late MarketingSegment _segment;
  WhatsAppDispatchMode _whatsMode = WhatsAppDispatchMode.manual;
  String _selectedAi = 'gemini';
  final Set<String> _selectedChannels = {'proprio_app'};
  bool _publishing = false;
  List<PublishResult> _results = const [];

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController(text: widget.initialTitle);
    _descCtrl = TextEditingController(text: widget.initialDescription);
    _priceCtrl = TextEditingController(
      text: widget.initialPrice > 0 ? widget.initialPrice.toStringAsFixed(2) : '0.00',
    );
    _segment = widget.initialSegment;
    NexusInteligenceMarketingService.instance.loadConfig();
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _priceCtrl.dispose();
    _dailyBudgetCtrl.dispose();
    _daysCtrl.dispose();
    _whatsCtrl.dispose();
    super.dispose();
  }

  Future<void> _confirmSponsoredBudgetAndPublish() async {
    final svc = NexusInteligenceMarketingService.instance;
    final hasSponsored = svc.channels.any(
      (c) => _selectedChannels.contains(c.canalId) && c.isSponsored,
    );
    final sponsoredCfg = SponsoredCampaignConfig(
      dailyBudgetBrl:
          double.tryParse(_dailyBudgetCtrl.text.replaceAll(',', '.')) ?? 35.0,
      durationDays: int.tryParse(_daysCtrl.text) ?? 7,
    );

    if (hasSponsored && widget.sourceOwner != 'app_owner') {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: NexusTheme.slate950,
          title: const Text('Confirmar Teto de Anúncio Patrocinado'),
          content: Text(
            'Você selecionou Meta Ads ou Google Ads.\n'
            'Orçamento diário: R\$ ${sponsoredCfg.dailyBudgetBrl.toStringAsFixed(2)} x ${sponsoredCfg.durationDays} dias = '
            'R\$ ${sponsoredCfg.totalBudgetBrl.toStringAsFixed(2)} (limite rígido sem cobrança surpresa). Confirmar disparo?',
            style: const TextStyle(fontSize: 12.5),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Ajustar'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Confirmar Teto e Publicar'),
            ),
          ],
        ),
      );
      if (confirm != true) return;
    }

    setState(() => _publishing = true);
    try {
      final listing = AdListing(
        title: _titleCtrl.text.trim().isEmpty
            ? 'Consultoria & Recuperação Tributária Nexus'
            : _titleCtrl.text.trim(),
        description: _descCtrl.text.trim(),
        priceBrl:
            double.tryParse(_priceCtrl.text.replaceAll(',', '.')) ?? 0.0,
        segment: _segment,
        sourceOwner: widget.sourceOwner,
        whatsappNumber: _whatsCtrl.text.trim(),
        whatsappMode: _whatsMode,
      );
      final out = await svc.publishHybridCampaign(
        listing: listing,
        selectedChannels: _selectedChannels,
        sponsoredConfig: hasSponsored ? sponsoredCfg : null,
        aiProvider: _selectedAi,
      );
      if (!mounted) return;
      setState(() => _results = out.results);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(out.message)),
      );
    } finally {
      if (mounted) setState(() => _publishing = false);
    }
  }

  Future<void> _openOAuthConnectDialog(
    PublishChannelConfig ch,
    UserChannelConnection? current,
  ) async {
    final svc = NexusInteligenceMarketingService.instance;
    final labelCtrl = TextEditingController(
      text: current?.accountLabel.isNotEmpty == true
          ? current!.accountLabel
          : 'Conta ${ch.nome}',
    );
    final tokenCtrl = TextEditingController();
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: NexusTheme.slate950,
        title: Text(
          'Conexão OAuth · ${ch.nome}',
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: labelCtrl,
              decoration: const InputDecoration(
                labelText: 'Identificação / @Handle ou Conta',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: tokenCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Token OAuth / API da Conta (Opcional)',
                helperText: 'Deixe em branco para usar credenciais globais/Playwright do servidor.',
              ),
            ),
          ],
        ),
        actions: [
          if (current != null && current.oauthStatus == 'CONECTADO')
            TextButton(
              onPressed: () => Navigator.of(ctx).pop('disconnect'),
              child: const Text(
                'Desconectar',
                style: TextStyle(color: NexusTheme.neonRose),
              ),
            ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('cancel'),
            child: const Text('Fechar'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop('connect'),
            child: const Text('Salvar Conexão'),
          ),
        ],
      ),
    );
    if (action == 'connect' && labelCtrl.text.trim().isNotEmpty) {
      await svc.connectChannelOAuth(
        canalId: ch.canalId,
        accountLabel: labelCtrl.text.trim(),
        accessToken: tokenCtrl.text.trim(),
      );
    } else if (action == 'disconnect') {
      await svc.disconnectChannelOAuth(canalId: ch.canalId);
    }
    labelCtrl.dispose();
    tokenCtrl.dispose();
  }

  Future<void> _editChannelFeeDialog(PublishChannelConfig ch) async {
    final session = NexusAuthService.instance.currentSession;
    final baseCtrl =
        TextEditingController(text: ch.baseFeeBrl.toStringAsFixed(2));
    final marginCtrl =
        TextEditingController(text: ch.profitMarginBrl.toStringAsFixed(2));
    final intCtrl =
        TextEditingController(text: '${ch.ratePolicy.minIntervalSec}');
    bool enabled = ch.enabled;

    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: NexusTheme.slate950,
          title: Text('Configurar Taxa · ${ch.nome}',
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: enabled,
                title: const Text('Canal habilitado'),
                onChanged: (v) => setDlg(() => enabled = v),
              ),
              TextField(
                controller: baseCtrl,
                decoration: const InputDecoration(labelText: 'Custo Base Canal (R\$)'),
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: 8),
              TextField(
                controller: marginCtrl,
                decoration: const InputDecoration(labelText: 'Margem de Lucro (R\$)'),
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: 8),
              TextField(
                controller: intCtrl,
                decoration: const InputDecoration(labelText: 'Intervalo Mínimo Anti-Ban (seg)'),
                keyboardType: TextInputType.number,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Salvar no Servidor'),
            ),
          ],
        ),
      ),
    );
    if (save == true) {
      await NexusInteligenceMarketingService.instance.saveOwnerChannelPricing(
        sessionToken: session?.sessionToken ?? '',
        canalId: ch.canalId,
        baseFeeBrl: double.tryParse(baseCtrl.text.replaceAll(',', '.')) ?? ch.baseFeeBrl,
        profitMarginBrl:
            double.tryParse(marginCtrl.text.replaceAll(',', '.')) ?? ch.profitMarginBrl,
        enabled: enabled,
        ratePolicy: ChannelRatePolicy(
          minIntervalSec: int.tryParse(intCtrl.text) ?? ch.ratePolicy.minIntervalSec,
          maxPerHour: ch.ratePolicy.maxPerHour,
          maxPerDay: ch.ratePolicy.maxPerDay,
        ),
      );
    }
    baseCtrl.dispose();
    marginCtrl.dispose();
    intCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isOwner = NexusEntitlementsAndBillingService.instance.isWpAdminSession ||
        (NexusAuthService.instance.currentSession?.isOwner ?? false);
    final isAppOwnerMode = widget.sourceOwner == 'app_owner';

    return AnimatedBuilder(
      animation: NexusInteligenceMarketingService.instance,
      builder: (context, _) {
        final svc = NexusInteligenceMarketingService.instance;
        final sponsored = SponsoredCampaignConfig(
          dailyBudgetBrl:
              double.tryParse(_dailyBudgetCtrl.text.replaceAll(',', '.')) ?? 35.0,
          durationDays: int.tryParse(_daysCtrl.text) ?? 7,
        );
        final dynamicTotal = svc.calculateTotalInvestment(
          selectedChannels: _selectedChannels,
          sourceOwner: widget.sourceOwner,
          sponsoredConfig: sponsored,
        );
        final compatChannels = svc.channels
            .where((c) => c.enabled && c.isCompatibleWith(_segment))
            .toList();

        return Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 44,
              height: 4,
              decoration: BoxDecoration(
                color: NexusTheme.slate700,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
              child: Row(
                children: [
                  Icon(
                    isAppOwnerMode ? Icons.campaign_rounded : Icons.share_rounded,
                    color: isAppOwnerMode ? NexusTheme.neonEmerald : NexusTheme.neonCyan,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isAppOwnerMode
                          ? 'Divulgação Institucional do Próprio App (WP-Admin)'
                          : 'Divulgação Multicanal & Compartilhar com...',
                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
                children: [
                  DropdownButtonFormField<MarketingSegment>(
                    value: _segment,
                    dropdownColor: NexusTheme.bgCard,
                    decoration: const InputDecoration(labelText: 'Segmento de Divulgação'),
                    items: MarketingSegment.values
                        .map((s) => DropdownMenuItem(value: s, child: Text(s.label)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _segment = v);
                    },
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _titleCtrl,
                    decoration: const InputDecoration(labelText: 'Título da Campanha / Oportunidade'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _descCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(labelText: 'Copy / Chamada Persuasiva'),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _priceCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Valor / Honorário (R\$)'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: _selectedAi,
                          dropdownColor: NexusTheme.bgCard,
                          decoration: const InputDecoration(labelText: 'Motor IA Copy'),
                          items: NexusInteligenceMarketingService.aiProviders
                              .map((p) => DropdownMenuItem(value: p.id, child: Text(p.label, overflow: TextOverflow.ellipsis)))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => _selectedAi = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Canais Compatíveis & Conexão OAuth / Anti-Ban:',
                    style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
                  ),
                  const SizedBox(height: 6),
                  ...compatChannels.map((ch) {
                    final checked = _selectedChannels.contains(ch.canalId);
                    final connected = svc.oauthConnections[ch.canalId];
                    return Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: NexusTheme.neonCardDecoration(active: checked),
                      child: Row(
                        children: [
                          Checkbox(
                            activeColor: NexusTheme.neonCyan,
                            value: checked,
                            onChanged: (v) {
                              setState(() {
                                if (v == true) {
                                  _selectedChannels.add(ch.canalId);
                                } else {
                                  _selectedChannels.remove(ch.canalId);
                                }
                              });
                            },
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(ch.nome, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
                                Text(
                                  isAppOwnerMode
                                      ? 'Modo Dono (Isento taxa interna) · ${ch.modoIntegracao}'
                                      : '${ch.finalFeeBrl == 0 ? 'Gratuito' : 'Taxa: R\$ ${ch.finalFeeBrl.toStringAsFixed(2)}'} · Limite ${ch.ratePolicy.maxPerHour}/h',
                                  style: const TextStyle(fontSize: 10.5, color: NexusTheme.slate400),
                                ),
                              ],
                            ),
                          ),
                          if (ch.canalId != 'proprio_app')
                            TextButton(
                              onPressed: () => _openOAuthConnectDialog(ch, connected),
                              child: Text(
                                connected != null && connected.oauthStatus == 'CONECTADO'
                                    ? 'Conectado'
                                    : 'Conectar',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: connected != null &&
                                          connected.oauthStatus == 'CONECTADO'
                                      ? NexusTheme.neonEmerald
                                      : NexusTheme.neonCyan,
                                ),
                              ),
                            ),
                          if (isOwner)
                            IconButton(
                              tooltip: 'Editar Taxa / Anti-Ban (WP-Admin)',
                              onPressed: () => _editChannelFeeDialog(ch),
                              icon: const Icon(Icons.tune_rounded, size: 16, color: NexusTheme.amber400),
                            ),
                        ],
                      ),
                    );
                  }),
                  if (_selectedChannels.contains('whatsapp')) ...[
                    const SizedBox(height: 8),
                    DropdownButtonFormField<WhatsAppDispatchMode>(
                      value: _whatsMode,
                      dropdownColor: NexusTheme.bgCard,
                      decoration: const InputDecoration(labelText: 'Fluxo WhatsApp'),
                      items: WhatsAppDispatchMode.values
                          .map((m) => DropdownMenuItem(value: m, child: Text(m.label)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _whatsMode = v);
                      },
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _whatsCtrl,
                      decoration: const InputDecoration(labelText: 'WhatsApp Destino / Lista (opcional)'),
                    ),
                  ],
                  if (_selectedChannels.contains('meta_ads') ||
                      _selectedChannels.contains('google_ads')) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _dailyBudgetCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'Orçamento Diário Ads (R\$)'),
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _daysCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'Dias'),
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: NexusTheme.neonCardDecoration(active: true, accent: NexusTheme.neonEmerald),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Total Dinâmico Selecionado:', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                        Text(
                          isAppOwnerMode
                              ? 'R\$ 0,00 (Institucional)'
                              : 'R\$ ${dynamicTotal.toStringAsFixed(2)}',
                          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: NexusTheme.neonEmerald),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: _publishing ? null : _confirmSponsoredBudgetAndPublish,
                          icon: const Icon(Icons.rocket_launch_rounded, size: 16),
                          label: Text(_publishing ? 'PUBLICANDO...' : 'PUBLICAR NOS CANAIS'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: () {
                          svc.shareListingWithNativeOs(
                            AdListing(
                              title: _titleCtrl.text.trim().isEmpty
                                  ? 'Nexus Gestão Tributária'
                                  : _titleCtrl.text.trim(),
                              description: _descCtrl.text.trim(),
                              priceBrl: double.tryParse(_priceCtrl.text.replaceAll(',', '.')) ?? 0.0,
                              segment: _segment,
                            ),
                          );
                        },
                        icon: const Icon(Icons.share_rounded, size: 16, color: NexusTheme.neonCyan),
                        label: const Text('Compartilhar com...'),
                      ),
                    ],
                  ),
                  if (_results.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    const Text('Status em Tempo Real por Canal:', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5)),
                    ..._results.map((r) {
                      Uint8List? shotBytes;
                      if (r.screenshotBase64 != null &&
                          r.screenshotBase64!.trim().isNotEmpty) {
                        try {
                          shotBytes = base64Decode(r.screenshotBase64!.trim());
                        } catch (_) {}
                      }
                      return Container(
                        margin: const EdgeInsets.only(top: 6),
                        padding: const EdgeInsets.all(10),
                        decoration: NexusTheme.neonCardDecoration(
                          active: r.status == 'published',
                          accent: r.status == 'requires_action'
                              ? NexusTheme.amber400
                              : NexusTheme.neonEmerald,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  r.status == 'requires_action'
                                      ? Icons.qr_code_2_rounded
                                      : (r.status == 'failed'
                                          ? Icons.error_outline_rounded
                                          : Icons.check_circle_rounded),
                                  color: r.status == 'requires_action'
                                      ? NexusTheme.amber400
                                      : (r.status == 'failed'
                                          ? NexusTheme.neonRose
                                          : NexusTheme.neonEmerald),
                                  size: 18,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '${r.channelId} · ${r.status.toUpperCase()}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                if (r.externalUrl != null &&
                                    r.externalUrl!.trim().isNotEmpty)
                                  TextButton.icon(
                                    onPressed: () async {
                                      final uri = Uri.tryParse(r.externalUrl!.trim());
                                      if (uri != null) {
                                        await launchUrl(
                                          uri,
                                          mode: LaunchMode.externalApplication,
                                        );
                                      }
                                    },
                                    icon: const Icon(Icons.open_in_new_rounded, size: 14),
                                    label: const Text('Abrir', style: TextStyle(fontSize: 11)),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              r.detail,
                              style: const TextStyle(
                                fontSize: 11,
                                color: NexusTheme.slate400,
                              ),
                            ),
                            if (shotBytes != null && shotBytes.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: Image.memory(
                                  shotBytes,
                                  height: 170,
                                  width: double.infinity,
                                  fit: BoxFit.contain,
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    }),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
