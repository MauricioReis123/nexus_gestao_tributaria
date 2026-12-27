/// Modelos Canônicos Nexus - Gestão Tributária Automática (1:1 PHP & Flutter)

enum TaxPracticeAxis {
  recurringObligations('OBRIGACOES_TRIBUTOS', 'Obrigações & Tributos'),
  planningFraming('PLANEJAMENTO_ENQUADRAMENTO', 'Planejamento & Enquadramento'),
  revisionRecovery('REVISAO_RECUPERACAO', 'Revisão & Recuperação Fiscal');

  final String code;
  final String label;
  const TaxPracticeAxis(this.code, this.label);
}

enum NexusPlanTier {
  free('FREE', 'Gratuito'),
  trialPro('TRIAL_PRO', 'Trial Pro (14 dias)'),
  pro('PRO', 'Nexus Pro'),
  enterprise('ENTERPRISE', 'Escritório Elite'),
  custom('PERSONALIZADO', 'Plano Personalizado'),
  ownerUnlimited('OWNER_UNLIMITED', 'Modo Dono (Ilimitado)');

  final String code;
  final String label;
  const NexusPlanTier(this.code, this.label);
}

enum NexusBillingCycle {
  mensal('MENSAL', 'Mensal'),
  vitalicio('VITALICIO', 'Vitalício (Pagamento Único)');

  final String code;
  final String label;
  const NexusBillingCycle(this.code, this.label);
}

class NexusUserSession {
  final String usuarioId;
  final String nome;
  final String email;
  final String perfil; // 'DONO_ADMIN' | 'CONTADOR' | 'TRIBUTARISTA' | 'EMPRESARIO' | 'PARCEIRO'
  final String sessionToken;
  final bool isOwner;
  final bool ownerTestMode;
  final String authProvider;

  const NexusUserSession({
    required this.usuarioId,
    required this.nome,
    required this.email,
    required this.perfil,
    required this.sessionToken,
    this.isOwner = false,
    this.ownerTestMode = false,
    this.authProvider = 'credentials',
  });

  NexusUserSession copyWith({
    String? nome,
    String? perfil,
    bool? isOwner,
    bool? ownerTestMode,
    String? sessionToken,
  }) =>
      NexusUserSession(
        usuarioId: usuarioId,
        nome: nome ?? this.nome,
        email: email,
        perfil: perfil ?? this.perfil,
        sessionToken: sessionToken ?? this.sessionToken,
        isOwner: isOwner ?? this.isOwner,
        ownerTestMode: ownerTestMode ?? this.ownerTestMode,
        authProvider: authProvider,
      );

  Map<String, dynamic> toJson() => {
        'usuario_id': usuarioId,
        'nome': nome,
        'email': email,
        'perfil': perfil,
        'session_token': sessionToken,
        'is_owner': isOwner,
        'owner_test_mode': ownerTestMode,
        'auth_provider': authProvider,
      };

  factory NexusUserSession.fromJson(Map<String, dynamic> json) => NexusUserSession(
        usuarioId: (json['usuario_id'] ?? 'usr_demo').toString(),
        nome: (json['nome'] ?? 'Usuário Nexus').toString(),
        email: (json['email'] ?? '').toString(),
        perfil: (json['perfil'] ?? 'CONTADOR').toString(),
        sessionToken: (json['session_token'] ?? '').toString(),
        isOwner: json['is_owner'] == true || json['is_owner'] == 1,
        ownerTestMode: json['owner_test_mode'] == true || json['owner_test_mode'] == 1,
        authProvider: (json['auth_provider'] ?? 'credentials').toString(),
      );
}

class TaxCompanyProfile {
  final int id;
  final String razaoSocial;
  final String nomeFantasia;
  final String cnpj;
  final String regimeTributario;
  final String cnaePrincipal;
  final String cidade;
  final String estado;
  final String email;
  final String telefone;

  const TaxCompanyProfile({
    this.id = 1,
    required this.razaoSocial,
    this.nomeFantasia = '',
    this.cnpj = '',
    this.regimeTributario = 'SIMPLES_NACIONAL',
    this.cnaePrincipal = '',
    this.cidade = '',
    this.estado = 'SP',
    this.email = '',
    this.telefone = '',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'razao_social': razaoSocial,
        'nome_fantasia': nomeFantasia,
        'cnpj': cnpj,
        'regime_tributario': regimeTributario,
        'cnae_principal': cnaePrincipal,
        'cidade': cidade,
        'estado': estado,
        'email': email,
        'telefone': telefone,
      };

  factory TaxCompanyProfile.fromJson(Map<String, dynamic> json) =>
      TaxCompanyProfile(
        id: (json['id'] as num?)?.toInt() ?? 1,
        razaoSocial: (json['razao_social'] ?? 'Empresa Modelo').toString(),
        nomeFantasia: (json['nome_fantasia'] ?? '').toString(),
        cnpj: (json['cnpj'] ?? '').toString(),
        regimeTributario: (json['regime_tributario'] ?? 'SIMPLES_NACIONAL').toString(),
        cnaePrincipal: (json['cnae_principal'] ?? '').toString(),
        cidade: (json['cidade'] ?? '').toString(),
        estado: (json['estado'] ?? 'SP').toString(),
        email: (json['email'] ?? '').toString(),
        telefone: (json['telefone'] ?? '').toString(),
      );
}

class TaxOpportunityItem {
  final String id;
  final String rtdbKey;
  final TaxPracticeAxis axis;
  final String titulo;
  final String resumo;
  final String tributoAlvo;
  final double valorEstimado;
  final int scoreIa;
  final String prioridade;
  final String uf;
  final String status;
  final String voiceScript;
  final String createdAt;

  const TaxOpportunityItem({
    required this.id,
    this.rtdbKey = '',
    required this.axis,
    required this.titulo,
    required this.resumo,
    required this.tributoAlvo,
    required this.valorEstimado,
    this.scoreIa = 85,
    this.prioridade = 'ALTA',
    this.uf = 'SP',
    this.status = 'DETECTADA',
    this.voiceScript = '',
    this.createdAt = '',
  });

  factory TaxOpportunityItem.fromJson(Map<String, dynamic> json) {
    final rawAxis = (json['eixo'] ?? 'REVISAO_RECUPERACAO').toString();
    final axis = TaxPracticeAxis.values.firstWhere(
      (a) => a.code == rawAxis,
      orElse: () => TaxPracticeAxis.revisionRecovery,
    );
    return TaxOpportunityItem(
      id: (json['id'] ?? json['rtdb_key'] ?? '').toString(),
      rtdbKey: (json['rtdb_key'] ?? '').toString(),
      axis: axis,
      titulo: (json['titulo'] ?? 'Oportunidade Tributária').toString(),
      resumo: (json['resumo'] ?? '').toString(),
      tributoAlvo: (json['tributo_alvo'] ?? 'PIS/COFINS').toString(),
      valorEstimado: (json['valor_estimado'] as num?)?.toDouble() ?? 0.0,
      scoreIa: (json['score_ia'] as num?)?.toInt() ?? 85,
      prioridade: (json['prioridade'] ?? 'ALTA').toString(),
      uf: (json['uf'] ?? 'SP').toString(),
      status: (json['status'] ?? 'DETECTADA').toString(),
      voiceScript: (json['voice_script'] ?? '').toString(),
      createdAt: (json['criado_em'] ?? json['created_at'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'rtdb_key': rtdbKey,
        'eixo': axis.code,
        'titulo': titulo,
        'resumo': resumo,
        'tributo_alvo': tributoAlvo,
        'valor_estimado': valorEstimado,
        'score_ia': scoreIa,
        'prioridade': prioridade,
        'uf': uf,
        'status': status,
        'voice_script': voiceScript,
        'criado_em': createdAt,
      };
}

class TaxScenarioSimulation {
  final int cenarioId;
  final String nomeCenario;
  final double faturamentoAnual;
  final double folhaAnual;
  final double comprasInsumos;
  final double fatorRPercentual;
  final String regimeRecomendado;
  final double aliquotaEfetivaPct;
  final double economiaAnualEstimada;
  final Map<String, double> comparativo;
  final String exportJson;

  const TaxScenarioSimulation({
    this.cenarioId = 0,
    required this.nomeCenario,
    required this.faturamentoAnual,
    required this.folhaAnual,
    required this.comprasInsumos,
    required this.fatorRPercentual,
    required this.regimeRecomendado,
    required this.aliquotaEfetivaPct,
    required this.economiaAnualEstimada,
    required this.comparativo,
    this.exportJson = '{}',
  });

  factory TaxScenarioSimulation.fromJson(Map<String, dynamic> json) {
    final rawComp = json['comparativo'];
    final parsedComp = <String, double>{};
    if (rawComp is Map) {
      rawComp.forEach((k, v) {
        parsedComp[k.toString()] = (v as num?)?.toDouble() ?? 0.0;
      });
    }
    return TaxScenarioSimulation(
      cenarioId: (json['cenario_id'] as num?)?.toInt() ?? 0,
      nomeCenario: (json['nome_cenario'] ?? 'Cenário Nexus').toString(),
      faturamentoAnual: (json['faturamento_anual'] as num?)?.toDouble() ?? 0.0,
      folhaAnual: (json['folha_anual'] as num?)?.toDouble() ?? 0.0,
      comprasInsumos: (json['compras_insumos'] as num?)?.toDouble() ?? 0.0,
      fatorRPercentual: (json['fator_r_percentual'] as num?)?.toDouble() ?? 0.0,
      regimeRecomendado: (json['regime_recomendado'] ?? 'LUCRO_PRESUMIDO').toString(),
      aliquotaEfetivaPct: (json['aliquota_efetiva_pct'] as num?)?.toDouble() ?? 0.0,
      economiaAnualEstimada:
          (json['economia_anual_estimada'] as num?)?.toDouble() ?? 0.0,
      comparativo: parsedComp,
      exportJson: (json['export_json'] ?? '{}').toString(),
    );
  }
}

class PredictiveTaxRiskResult {
  final double riscoMalhaScore;
  final double propensaoRegularizacao;
  final double liquidezCreditos;
  final double riscoInadimplencia;
  final double cargaEfetivaPrevistaPct;
  final String diagnostico;
  final List<String> acoesRecomendadas;

  const PredictiveTaxRiskResult({
    required this.riscoMalhaScore,
    required this.propensaoRegularizacao,
    required this.liquidezCreditos,
    required this.riscoInadimplencia,
    required this.cargaEfetivaPrevistaPct,
    required this.diagnostico,
    required this.acoesRecomendadas,
  });

  factory PredictiveTaxRiskResult.fromJson(Map<String, dynamic> json) =>
      PredictiveTaxRiskResult(
        riscoMalhaScore: (json['risco_malha_score'] as num?)?.toDouble() ?? 0.0,
        propensaoRegularizacao:
            (json['propensao_regularizacao'] as num?)?.toDouble() ?? 0.0,
        liquidezCreditos: (json['liquidez_creditos'] as num?)?.toDouble() ?? 0.0,
        riscoInadimplencia:
            (json['risco_inadimplencia'] as num?)?.toDouble() ?? 0.0,
        cargaEfetivaPrevistaPct:
            (json['carga_efetiva_prevista_pct'] as num?)?.toDouble() ?? 0.0,
        diagnostico: (json['diagnostico'] ?? '').toString(),
        acoesRecomendadas: (json['acoes_recomendadas'] as List? ?? const [])
            .map((e) => e.toString())
            .toList(),
      );
}

class NexusEntitlementState {
  final NexusPlanTier planTier;
  final NexusBillingCycle billingCycle;
  final String status;
  final DateTime? trialEndsAt;
  final bool ownerTestMode;
  final bool hasLiveAiUpgrade;
  final int simulationsUsed;
  final int simulationsLimit;
  final int aiReportsUsed;
  final int aiReportsLimit;
  final int ocrDocsUsed;
  final int ocrDocsLimit;
  final int pixGuidesUsed;
  final int pixGuidesLimit;
  final int liveAiTurnsUsed;
  final int liveAiTurnsLimit;

  const NexusEntitlementState({
    this.planTier = NexusPlanTier.trialPro,
    this.billingCycle = NexusBillingCycle.mensal,
    this.status = 'TRIAL',
    this.trialEndsAt,
    this.ownerTestMode = false,
    this.hasLiveAiUpgrade = false,
    this.simulationsUsed = 0,
    this.simulationsLimit = 3,
    this.aiReportsUsed = 0,
    this.aiReportsLimit = 2,
    this.ocrDocsUsed = 0,
    this.ocrDocsLimit = 3,
    this.pixGuidesUsed = 0,
    this.pixGuidesLimit = 5,
    this.liveAiTurnsUsed = 0,
    this.liveAiTurnsLimit = 2,
  });

  bool get isUnlimited =>
      ownerTestMode ||
      planTier == NexusPlanTier.pro ||
      planTier == NexusPlanTier.enterprise ||
      planTier == NexusPlanTier.custom ||
      planTier == NexusPlanTier.ownerUnlimited ||
      (planTier == NexusPlanTier.trialPro &&
          trialEndsAt != null &&
          trialEndsAt!.isAfter(DateTime.now()));

  bool get isLiveAiUnlimited =>
      ownerTestMode ||
      planTier == NexusPlanTier.ownerUnlimited ||
      hasLiveAiUpgrade;
}

class NexusUpgradeFeatureOption {
  final String featureKey;
  final String label;
  final double deltaBrl;
  final bool selected;
  final bool includedInBundle;

  const NexusUpgradeFeatureOption({
    required this.featureKey,
    required this.label,
    this.deltaBrl = 0.0,
    this.selected = false,
    this.includedInBundle = false,
  });

  factory NexusUpgradeFeatureOption.fromJson(Map<String, dynamic> json) =>
      NexusUpgradeFeatureOption(
        featureKey: (json['feature_key'] ?? '').toString(),
        label: (json['label'] ?? '').toString(),
        deltaBrl: (json['delta_brl'] as num?)?.toDouble() ?? 0.0,
        selected: json['selected'] == true,
        includedInBundle: json['included_in_bundle'] == true,
      );
}

class NexusServerUpgradeQuote {
  final String appVersao;
  final String modalidade;
  final bool customizable;
  final double baseAppBrl;
  final double finalBrl;
  final List<NexusUpgradeFeatureOption> features;

  const NexusServerUpgradeQuote({
    required this.appVersao,
    required this.modalidade,
    required this.customizable,
    required this.baseAppBrl,
    required this.finalBrl,
    required this.features,
  });

  factory NexusServerUpgradeQuote.fromJson(Map<String, dynamic> json) =>
      NexusServerUpgradeQuote(
        appVersao: (json['app_versao'] ?? '2026.1.0').toString(),
        modalidade: (json['modalidade'] ?? 'MENSAL').toString(),
        customizable: json['upgrade_personalizavel'] == true ||
            json['upgrade_personalizavel'] == 1,
        baseAppBrl: (json['valor_base_app_brl'] as num?)?.toDouble() ?? 97.0,
        finalBrl: (json['valor_final_brl'] as num?)?.toDouble() ?? 97.0,
        features: (json['recursos_publicos'] as List? ?? const [])
            .whereType<Map>()
            .map((e) =>
                NexusUpgradeFeatureOption.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

class NexusOwnerApiEntry {
  final String providerId;
  final String categoria;
  final String nome;
  final bool isPaid;
  final bool activeInProject;
  final double baseCostBrl;
  final double profitMarginBrl;
  final String capabilityLabel;
  final List<String> credFields;
  final Map<String, String> credValues;

  const NexusOwnerApiEntry({
    required this.providerId,
    required this.categoria,
    required this.nome,
    required this.isPaid,
    required this.activeInProject,
    required this.baseCostBrl,
    required this.profitMarginBrl,
    required this.capabilityLabel,
    required this.credFields,
    required this.credValues,
  });

  factory NexusOwnerApiEntry.fromJson(Map<String, dynamic> json) {
    final rawCreds = json['cred_values'];
    final parsedCreds = <String, String>{};
    if (rawCreds is Map) {
      rawCreds.forEach((k, v) {
        parsedCreds[k.toString()] = (v ?? '').toString();
      });
    }
    return NexusOwnerApiEntry(
      providerId: (json['provider_id'] ?? '').toString(),
      categoria: (json['categoria'] ?? '').toString(),
      nome: (json['nome'] ?? '').toString(),
      isPaid: json['is_paid'] == 1 || json['is_paid'] == true,
      activeInProject:
          json['ativo_no_projeto'] == 1 || json['ativo_no_projeto'] == true,
      baseCostBrl: (json['base_cost_brl'] as num?)?.toDouble() ?? 0.0,
      profitMarginBrl: (json['profit_margin_brl'] as num?)?.toDouble() ?? 0.0,
      capabilityLabel: (json['capability_label'] ?? '').toString(),
      credFields: (json['cred_fields'] as List? ?? const [])
          .map((e) => e.toString())
          .toList(),
      credValues: parsedCreds,
    );
  }
}
