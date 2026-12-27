import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../config/nexus_contracts.dart';

/// Camada SQLite local 1:1 com `handler-gestao_tributaria.php` e `backend-nexusTributario.php`
/// para persistência imediata em APK e sincronização bidirecional completa de todas as tabelas fiscais.
class NexusSqlService {
  NexusSqlService._();
  static final NexusSqlService instance = NexusSqlService._();

  static const int _dbVersion = 3;
  Database? _db;

  static double _toDouble(dynamic value, [double fallback = 0.0]) {
    if (value is num) return value.toDouble();
    if (value is String) {
      return double.tryParse(value.trim().replaceAll(',', '.')) ?? fallback;
    }
    return fallback;
  }

  static int _toInt(dynamic value, [int fallback = 0]) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim()) ?? fallback;
    return fallback;
  }

  Future<Database> get database async {
    if (_db != null) return _db!;
    final dbPath = await getDatabasesPath();
    final fullPath = p.join(dbPath, 'nexus_gestao_tributaria.db');
    _db = await openDatabase(
      fullPath,
      version: _dbVersion,
      onCreate: (db, version) async {
        await _createSchema(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        await _createSchema(db);
        await _ensureUpgradeColumns(db);
      },
      onOpen: (db) async {
        await _createSchema(db);
        await _ensureUpgradeColumns(db);
      },
    );
    return _db!;
  }

  Future<void> _createSchema(Database db) async {
    final statements = <String>[
      '''CREATE TABLE IF NOT EXISTS ${NexusSqlTables.empresas} (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        razao_social TEXT NOT NULL,
        nome_fantasia TEXT DEFAULT '',
        cnpj TEXT DEFAULT '',
        inscricao_estadual TEXT DEFAULT '',
        inscricao_municipal TEXT DEFAULT '',
        natureza_juridica TEXT DEFAULT '',
        regime_tributario TEXT DEFAULT 'SIMPLES_NACIONAL',
        porte TEXT DEFAULT '',
        cnae_principal TEXT DEFAULT '',
        atividade_principal TEXT DEFAULT '',
        cidade TEXT DEFAULT '',
        estado TEXT DEFAULT 'SP',
        cep TEXT DEFAULT '',
        endereco TEXT DEFAULT '',
        numero TEXT DEFAULT '',
        bairro TEXT DEFAULT '',
        email TEXT DEFAULT '',
        telefone TEXT DEFAULT '',
        responsavel TEXT DEFAULT '',
        status TEXT DEFAULT 'ATIVA',
        data_cadastro TEXT DEFAULT CURRENT_TIMESTAMP
      )''',
      '''CREATE TABLE IF NOT EXISTS ${NexusSqlTables.tributos} (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        empresa_id INTEGER NOT NULL,
        competencia TEXT NOT NULL,
        tributo TEXT NOT NULL,
        codigo TEXT DEFAULT '',
        base_calculo REAL DEFAULT 0,
        aliquota REAL DEFAULT 0,
        valor_calculado REAL DEFAULT 0,
        vencimento TEXT,
        status TEXT DEFAULT 'CALCULADO',
        observacoes TEXT DEFAULT '',
        criado_em TEXT DEFAULT CURRENT_TIMESTAMP
      )''',
      '''CREATE TABLE IF NOT EXISTS ${NexusSqlTables.obrigacoes} (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        empresa_id INTEGER NOT NULL,
        competencia TEXT NOT NULL,
        nome TEXT NOT NULL,
        codigo TEXT DEFAULT '',
        tipo TEXT DEFAULT 'FISCAL',
        vencimento TEXT NOT NULL,
        status TEXT DEFAULT 'PENDENTE',
        protocolo TEXT DEFAULT '',
        observacoes TEXT DEFAULT ''
      )''',
      '''CREATE TABLE IF NOT EXISTS ${NexusSqlTables.documentosContabeis} (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        empresa_id INTEGER NOT NULL,
        categoria TEXT NOT NULL,
        nome TEXT NOT NULL,
        caminho TEXT DEFAULT '',
        mime TEXT DEFAULT '',
        tamanho INTEGER DEFAULT 0,
        competencia TEXT DEFAULT '',
        status TEXT DEFAULT 'RECEBIDO',
        hash_sha256 TEXT DEFAULT '',
        ocr_json TEXT DEFAULT '',
        criado_em TEXT DEFAULT CURRENT_TIMESTAMP
      )''',
      '''CREATE TABLE IF NOT EXISTS ${NexusSqlTables.notificacoes} (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        empresa_id INTEGER DEFAULT 1,
        usuario_id TEXT DEFAULT '',
        titulo TEXT NOT NULL,
        mensagem TEXT NOT NULL,
        tipo TEXT DEFAULT 'INFO',
        nivel TEXT DEFAULT 'INFO',
        lida INTEGER DEFAULT 0,
        voice_spoken INTEGER DEFAULT 0,
        firebase_key TEXT DEFAULT '',
        rtdb_key TEXT DEFAULT '',
        criado_em TEXT DEFAULT CURRENT_TIMESTAMP
      )''',
      '''CREATE TABLE IF NOT EXISTS ${NexusSqlTables.oportunidades} (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        empresa_id INTEGER DEFAULT 1,
        rtdb_key TEXT DEFAULT '',
        eixo TEXT NOT NULL,
        titulo TEXT NOT NULL,
        resumo TEXT DEFAULT '',
        tributo_alvo TEXT DEFAULT 'PIS/COFINS',
        valor_estimado REAL DEFAULT 0,
        score_ia INTEGER DEFAULT 85,
        prioridade TEXT DEFAULT 'ALTA',
        cnae TEXT DEFAULT '',
        uf TEXT DEFAULT 'SP',
        status TEXT DEFAULT 'DETECTADA',
        origem_scanner TEXT DEFAULT 'AUTO_CRON',
        voice_script TEXT DEFAULT '',
        fcm_enviado INTEGER DEFAULT 0,
        criado_em TEXT DEFAULT CURRENT_TIMESTAMP
      )''',
      '''CREATE TABLE IF NOT EXISTS ${NexusSqlTables.cenariosTributarios} (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        empresa_id INTEGER NOT NULL,
        rtdb_key TEXT DEFAULT '',
        nome_cenario TEXT NOT NULL,
        faturamento_anual REAL DEFAULT 0,
        folha_anual REAL DEFAULT 0,
        compras_insumos REAL DEFAULT 0,
        regime_atual TEXT DEFAULT 'SIMPLES_NACIONAL',
        regime_recomendado TEXT DEFAULT 'LUCRO_PRESUMIDO',
        carga_atual REAL DEFAULT 0,
        carga_otimizada REAL DEFAULT 0,
        economia_anual REAL DEFAULT 0,
        aliquota_efetiva REAL DEFAULT 0,
        cenario_json TEXT DEFAULT '{}',
        criado_em TEXT DEFAULT CURRENT_TIMESTAMP
      )''',
      '''CREATE TABLE IF NOT EXISTS ${NexusSqlTables.riscosPreditivos} (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        empresa_id INTEGER NOT NULL,
        documento_ref TEXT DEFAULT '',
        risco_malha_score REAL DEFAULT 0,
        propensao_regularizacao REAL DEFAULT 0,
        liquidez_creditos REAL DEFAULT 0,
        risco_inadimplencia REAL DEFAULT 0,
        carga_efetiva_prevista REAL DEFAULT 0,
        diagnostico_ia TEXT DEFAULT '',
        acoes_recomendadas TEXT DEFAULT '[]',
        atualizado_em TEXT DEFAULT CURRENT_TIMESTAMP
      )''',
      '''CREATE TABLE IF NOT EXISTS ${NexusSqlTables.propostasContratos} (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        empresa_id INTEGER NOT NULL,
        cliente_id INTEGER,
        titulo TEXT NOT NULL,
        eixo TEXT DEFAULT 'REVISAO_CREDITOS',
        valor_honorarios REAL DEFAULT 0,
        percentual_exito REAL DEFAULT 0,
        termos_texto TEXT DEFAULT '',
        status_assinatura TEXT DEFAULT 'AGUARDANDO',
        assinante_nome TEXT DEFAULT '',
        assinante_doc TEXT DEFAULT '',
        padrao_legal TEXT DEFAULT 'ICP_BRASIL',
        assinatura_hash TEXT DEFAULT '',
        assinado_em TEXT,
        criado_em TEXT DEFAULT CURRENT_TIMESTAMP
      )''',
      '''CREATE TABLE IF NOT EXISTS ${NexusSqlTables.cobrancasPix} (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        empresa_id INTEGER NOT NULL,
        referencia TEXT NOT NULL,
        descricao TEXT NOT NULL,
        metodo TEXT DEFAULT 'PIX',
        valor_original REAL DEFAULT 0,
        juros REAL DEFAULT 0,
        multa REAL DEFAULT 0,
        correcao_selic REAL DEFAULT 0,
        valor_final REAL DEFAULT 0,
        vencimento TEXT NOT NULL,
        status TEXT DEFAULT 'AGUARDANDO_PAGAMENTO',
        mp_payment_id TEXT DEFAULT '',
        pix_copia_cola TEXT DEFAULT '',
        link_pagamento TEXT DEFAULT '',
        split_escritorio_pct REAL DEFAULT 85,
        split_parceiro_pct REAL DEFAULT 15,
        parceiro_chave_pix TEXT DEFAULT '',
        pago_em TEXT,
        criado_em TEXT DEFAULT CURRENT_TIMESTAMP
      )''',
      '''CREATE TABLE IF NOT EXISTS ${NexusSqlTables.garantiasCompensacoes} (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        empresa_id INTEGER NOT NULL,
        tipo TEXT DEFAULT 'PER_DCOMP',
        numero_processo TEXT DEFAULT '',
        tributo_origem TEXT DEFAULT '',
        tributo_destino TEXT DEFAULT '',
        valor_credito REAL DEFAULT 0,
        valor_utilizado REAL DEFAULT 0,
        saldo_remanescente REAL DEFAULT 0,
        garantia_tipo TEXT DEFAULT '',
        status TEXT DEFAULT 'EM_ANALISE',
        criado_em TEXT DEFAULT CURRENT_TIMESTAMP
      )''',
      '''CREATE TABLE IF NOT EXISTS ${NexusSqlTables.indicacoes} (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        indicador_uid TEXT NOT NULL,
        indicado_nome TEXT NOT NULL,
        indicado_cnpj TEXT DEFAULT '',
        codigo_convite TEXT NOT NULL,
        comissao_pct REAL DEFAULT 10,
        valor_bonus REAL DEFAULT 250,
        status TEXT DEFAULT 'PENDENTE',
        criado_em TEXT DEFAULT CURRENT_TIMESTAMP
      )''',
      '''CREATE TABLE IF NOT EXISTS ${NexusSqlTables.assinaturasPlanos} (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        usuario_id TEXT UNIQUE NOT NULL,
        plano_codigo TEXT DEFAULT 'TRIAL_PRO',
        status TEXT DEFAULT 'TRIAL',
        ciclo_cobranca TEXT DEFAULT 'MENSAL',
        has_live_ai_upgrade INTEGER DEFAULT 0,
        trial_inicio TEXT DEFAULT CURRENT_TIMESTAMP,
        trial_fim TEXT,
        simulacoes_mes INTEGER DEFAULT 0,
        relatorios_ia_mes INTEGER DEFAULT 0,
        ocr_docs_mes INTEGER DEFAULT 0,
        guias_pix_mes INTEGER DEFAULT 0,
        live_ai_turnos_mes INTEGER DEFAULT 0,
        owner_test_mode INTEGER DEFAULT 0,
        atualizado_em TEXT DEFAULT CURRENT_TIMESTAMP
      )''',
      '''CREATE TABLE IF NOT EXISTS ${NexusSqlTables.complianceConsentimentos} (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        usuario_id TEXT NOT NULL,
        pais TEXT DEFAULT 'BR',
        regime_privacidade TEXT DEFAULT 'LGPD',
        versao_termos TEXT DEFAULT '2026.1',
        aceite_termos INTEGER DEFAULT 1,
        aceite_ia_assistida INTEGER DEFAULT 1,
        ip TEXT DEFAULT '',
        assinado_em TEXT DEFAULT CURRENT_TIMESTAMP
      )''',
    ];

    for (final sql in statements) {
      await db.execute(sql);
    }
  }

  Future<void> _ensureUpgradeColumns(Database db) async {
    const migrations = <String, Map<String, String>>{
      NexusSqlTables.empresas: {
        'inscricao_estadual': "TEXT DEFAULT ''",
        'inscricao_municipal': "TEXT DEFAULT ''",
        'natureza_juridica': "TEXT DEFAULT ''",
        'porte': "TEXT DEFAULT ''",
        'atividade_principal': "TEXT DEFAULT ''",
        'cep': "TEXT DEFAULT ''",
        'endereco': "TEXT DEFAULT ''",
        'numero': "TEXT DEFAULT ''",
        'bairro': "TEXT DEFAULT ''",
        'responsavel': "TEXT DEFAULT ''",
        'status': "TEXT DEFAULT 'ATIVA'",
      },
      NexusSqlTables.tributos: {
        'codigo': "TEXT DEFAULT ''",
        'observacoes': "TEXT DEFAULT ''",
        'criado_em': 'TEXT DEFAULT CURRENT_TIMESTAMP',
      },
      NexusSqlTables.obrigacoes: {
        'codigo': "TEXT DEFAULT ''",
        'observacoes': "TEXT DEFAULT ''",
      },
      NexusSqlTables.oportunidades: {
        'empresa_id': 'INTEGER DEFAULT 1',
        'cnae': "TEXT DEFAULT ''",
        'origem_scanner': "TEXT DEFAULT 'AUTO_CRON'",
        'fcm_enviado': 'INTEGER DEFAULT 0',
      },
      NexusSqlTables.cenariosTributarios: {
        'rtdb_key': "TEXT DEFAULT ''",
        'regime_atual': "TEXT DEFAULT 'SIMPLES_NACIONAL'",
        'carga_atual': 'REAL DEFAULT 0',
        'carga_otimizada': 'REAL DEFAULT 0',
      },
      NexusSqlTables.cobrancasPix: {
        'metodo': "TEXT DEFAULT 'PIX'",
        'valor_original': 'REAL DEFAULT 0',
        'juros': 'REAL DEFAULT 0',
        'multa': 'REAL DEFAULT 0',
        'correcao_selic': 'REAL DEFAULT 0',
        'mp_payment_id': "TEXT DEFAULT ''",
        'link_pagamento': "TEXT DEFAULT ''",
        'split_parceiro_pct': 'REAL DEFAULT 15',
        'parceiro_chave_pix': "TEXT DEFAULT ''",
        'pago_em': 'TEXT',
        'criado_em': 'TEXT DEFAULT CURRENT_TIMESTAMP',
      },
      NexusSqlTables.assinaturasPlanos: {
        'ciclo_cobranca': "TEXT DEFAULT 'MENSAL'",
        'has_live_ai_upgrade': 'INTEGER DEFAULT 0',
        'trial_inicio': 'TEXT DEFAULT CURRENT_TIMESTAMP',
        'live_ai_turnos_mes': 'INTEGER DEFAULT 0',
        'atualizado_em': 'TEXT DEFAULT CURRENT_TIMESTAMP',
      },
    };

    for (final entry in migrations.entries) {
      try {
        final info = await db.rawQuery('PRAGMA table_info(${entry.key})');
        final existingCols =
            info.map((r) => (r['name'] ?? '').toString()).toSet();
        for (final col in entry.value.entries) {
          if (!existingCols.contains(col.key)) {
            await db.execute(
              'ALTER TABLE ${entry.key} ADD COLUMN ${col.key} ${col.value}',
            );
          }
        }
      } catch (_) {}
    }
  }

  Future<int> upsertCompany(Map<String, dynamic> data) async {
    final db = await database;
    final clean = <String, dynamic>{
      'razao_social': (data['razao_social'] ?? 'Empresa Nexus').toString(),
      'nome_fantasia': (data['nome_fantasia'] ?? '').toString(),
      'cnpj': (data['cnpj'] ?? '').toString(),
      'inscricao_estadual': (data['inscricao_estadual'] ?? '').toString(),
      'inscricao_municipal': (data['inscricao_municipal'] ?? '').toString(),
      'natureza_juridica': (data['natureza_juridica'] ?? '').toString(),
      'regime_tributario':
          (data['regime_tributario'] ?? 'SIMPLES_NACIONAL').toString(),
      'porte': (data['porte'] ?? '').toString(),
      'cnae_principal': (data['cnae_principal'] ?? '').toString(),
      'atividade_principal': (data['atividade_principal'] ?? '').toString(),
      'cidade': (data['cidade'] ?? '').toString(),
      'estado': (data['estado'] ?? 'SP').toString(),
      'cep': (data['cep'] ?? '').toString(),
      'endereco': (data['endereco'] ?? '').toString(),
      'numero': (data['numero'] ?? '').toString(),
      'bairro': (data['bairro'] ?? '').toString(),
      'email': (data['email'] ?? '').toString(),
      'telefone': (data['telefone'] ?? '').toString(),
      'responsavel': (data['responsavel'] ?? '').toString(),
      'status': (data['status'] ?? 'ATIVA').toString(),
    };
    final id = _toInt(data['id'], 0);
    if (id > 0) {
      final updated = await db.update(NexusSqlTables.empresas, clean,
          where: 'id = ?', whereArgs: [id]);
      if (updated > 0) return id;
      return db.insert(NexusSqlTables.empresas, {'id': id, ...clean});
    }
    return db.insert(NexusSqlTables.empresas, clean);
  }

  Future<List<Map<String, dynamic>>> listCompanies() async {
    final db = await database;
    return db.query(NexusSqlTables.empresas, orderBy: 'id DESC', limit: 100);
  }

  Future<void> saveOpportunity(Map<String, dynamic> item) async {
    final db = await database;
    final rtdbKey = (item['rtdb_key'] ?? item['id'] ?? '').toString().trim();
    if (rtdbKey.isNotEmpty) {
      final existing = await db.query(
        NexusSqlTables.oportunidades,
        columns: ['id'],
        where: 'rtdb_key = ?',
        whereArgs: [rtdbKey],
        limit: 1,
      );
      if (existing.isNotEmpty) return;
    }
    await db.insert(NexusSqlTables.oportunidades, {
      'empresa_id': (item['empresa_id'] as num?)?.toInt() ?? 1,
      'rtdb_key': rtdbKey,
      'eixo': (item['eixo'] ?? 'REVISAO_RECUPERACAO').toString(),
      'titulo': (item['titulo'] ?? 'Oportunidade').toString(),
      'resumo': (item['resumo'] ?? '').toString(),
      'tributo_alvo': (item['tributo_alvo'] ?? 'PIS/COFINS').toString(),
      'valor_estimado': (item['valor_estimado'] as num?)?.toDouble() ?? 0.0,
      'score_ia': (item['score_ia'] as num?)?.toInt() ?? 85,
      'prioridade': (item['prioridade'] ?? 'ALTA').toString(),
      'cnae': (item['cnae'] ?? '').toString(),
      'uf': (item['uf'] ?? 'SP').toString(),
      'status': (item['status'] ?? 'DETECTADA').toString(),
      'origem_scanner':
          (item['origem_scanner'] ?? 'AUTO_CRON').toString(),
      'voice_script': (item['voice_script'] ?? '').toString(),
      'fcm_enviado': (item['fcm_enviado'] as num?)?.toInt() ?? 0,
    });
  }

  Future<List<Map<String, dynamic>>> listOpportunities({int limit = 50}) async {
    final db = await database;
    return db.query(NexusSqlTables.oportunidades,
        orderBy: 'id DESC', limit: limit);
  }

  Future<void> saveScenario(Map<String, dynamic> cenario) async {
    final db = await database;
    final rtdbKey = (cenario['rtdb_key'] ?? '').toString().trim();
    if (rtdbKey.isNotEmpty) {
      final existing = await db.query(
        NexusSqlTables.cenariosTributarios,
        columns: ['id'],
        where: 'rtdb_key = ?',
        whereArgs: [rtdbKey],
        limit: 1,
      );
      if (existing.isNotEmpty) return;
    }
    await db.insert(NexusSqlTables.cenariosTributarios, {
      'empresa_id': _toInt(cenario['empresa_id'], 1),
      'rtdb_key': rtdbKey,
      'nome_cenario': (cenario['nome_cenario'] ?? 'Estudo Nexus').toString(),
      'faturamento_anual': _toDouble(cenario['faturamento_anual']),
      'folha_anual': _toDouble(cenario['folha_anual']),
      'compras_insumos': _toDouble(cenario['compras_insumos']),
      'regime_atual':
          (cenario['regime_atual'] ?? 'SIMPLES_NACIONAL').toString(),
      'regime_recomendado':
          (cenario['regime_recomendado'] ?? 'LUCRO_PRESUMIDO').toString(),
      'carga_atual': _toDouble(cenario['carga_atual']),
      'carga_otimizada': _toDouble(cenario['carga_otimizada']),
      'economia_anual': _toDouble(
        cenario['economia_anual_estimada'] ?? cenario['economia_anual'],
      ),
      'aliquota_efetiva': _toDouble(
        cenario['aliquota_efetiva_pct'] ?? cenario['aliquota_efetiva'],
      ),
      'cenario_json':
          (cenario['export_json'] ?? cenario['cenario_json'] ?? '{}').toString(),
    });
  }

  Future<List<Map<String, dynamic>>> listScenarios() async {
    final db = await database;
    return db.query(NexusSqlTables.cenariosTributarios,
        orderBy: 'id DESC', limit: 30);
  }

  Future<int> savePredictiveRisk(Map<String, dynamic> risk) async {
    final db = await database;
    return db.insert(NexusSqlTables.riscosPreditivos, {
      'empresa_id': (risk['empresa_id'] as num?)?.toInt() ?? 1,
      'documento_ref': (risk['documento_ref'] ?? '').toString(),
      'risco_malha_score':
          (risk['risco_malha_score'] as num?)?.toDouble() ?? 0.0,
      'propensao_regularizacao':
          (risk['propensao_regularizacao'] as num?)?.toDouble() ?? 0.0,
      'liquidez_creditos':
          (risk['liquidez_creditos'] as num?)?.toDouble() ?? 0.0,
      'risco_inadimplencia':
          (risk['risco_inadimplencia'] as num?)?.toDouble() ?? 0.0,
      'carga_efetiva_prevista':
          (risk['carga_efetiva_prevista'] as num?)?.toDouble() ?? 0.0,
      'diagnostico_ia': (risk['diagnostico_ia'] ?? '').toString(),
      'acoes_recomendadas': (risk['acoes_recomendadas'] ?? '[]').toString(),
    });
  }

  Future<List<Map<String, dynamic>>> listPredictiveRisks({int limit = 20}) async {
    final db = await database;
    return db.query(NexusSqlTables.riscosPreditivos,
        orderBy: 'id DESC', limit: limit);
  }

  Future<int> saveContract(Map<String, dynamic> contract) async {
    final db = await database;
    return db.insert(NexusSqlTables.propostasContratos, {
      'empresa_id': (contract['empresa_id'] as num?)?.toInt() ?? 1,
      'titulo': (contract['titulo'] ?? 'Contrato Nexus').toString(),
      'eixo': (contract['eixo'] ?? 'REVISAO_CREDITOS').toString(),
      'valor_honorarios':
          (contract['valor_honorarios'] as num?)?.toDouble() ?? 0.0,
      'percentual_exito':
          (contract['percentual_exito'] as num?)?.toDouble() ?? 20.0,
      'status_assinatura':
          (contract['status_assinatura'] ?? 'ASSINADO_ELETRONICAMENTE')
              .toString(),
      'assinante_nome': (contract['assinante_nome'] ?? '').toString(),
      'assinante_doc': (contract['assinante_doc'] ?? '').toString(),
      'padrao_legal': (contract['padrao_legal'] ?? 'ICP_BRASIL').toString(),
      'assinatura_hash': (contract['assinatura_hash'] ?? '').toString(),
      'assinado_em': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<int> saveCompensation(Map<String, dynamic> comp) async {
    final db = await database;
    return db.insert(NexusSqlTables.garantiasCompensacoes, {
      'empresa_id': (comp['empresa_id'] as num?)?.toInt() ?? 1,
      'tipo': (comp['tipo'] ?? 'PER_DCOMP').toString(),
      'numero_processo': (comp['numero_processo'] ?? '').toString(),
      'tributo_origem': (comp['tributo_origem'] ?? '').toString(),
      'tributo_destino': (comp['tributo_destino'] ?? '').toString(),
      'valor_credito': (comp['valor_credito'] as num?)?.toDouble() ?? 0.0,
      'valor_utilizado': (comp['valor_utilizado'] as num?)?.toDouble() ?? 0.0,
      'saldo_remanescente':
          (comp['saldo_remanescente'] as num?)?.toDouble() ?? 0.0,
      'garantia_tipo': (comp['garantia_tipo'] ?? '').toString(),
      'status': (comp['status'] ?? 'PROTOCOLADO').toString(),
    });
  }

  Future<int> saveReferral(Map<String, dynamic> ref) async {
    final db = await database;
    return db.insert(NexusSqlTables.indicacoes, {
      'indicador_uid': (ref['indicador_uid'] ?? 'usr_demo').toString(),
      'indicado_nome': (ref['indicado_nome'] ?? '').toString(),
      'indicado_cnpj': (ref['indicado_cnpj'] ?? '').toString(),
      'codigo_convite': (ref['codigo_convite'] ?? '').toString(),
      'comissao_pct': (ref['comissao_pct'] as num?)?.toDouble() ?? 10.0,
      'valor_bonus': (ref['valor_bonus'] as num?)?.toDouble() ?? 250.0,
      'status': (ref['status'] ?? 'QUALIFICADA').toString(),
    });
  }

  Future<int> saveFiscalDocument(Map<String, dynamic> doc) async {
    final db = await database;
    return db.insert(NexusSqlTables.documentosContabeis, {
      'empresa_id': (doc['empresa_id'] as num?)?.toInt() ?? 1,
      'categoria': (doc['categoria'] ?? 'FISCAL').toString(),
      'nome': (doc['nome'] ?? 'documento.pdf').toString(),
      'caminho': (doc['caminho'] ?? '').toString(),
      'mime': (doc['mime'] ?? 'application/pdf').toString(),
      'tamanho': (doc['tamanho'] as num?)?.toInt() ?? 0,
      'competencia': (doc['competencia'] ?? '').toString(),
      'status': (doc['status'] ?? 'PRE_CLASSIFICADO').toString(),
      'hash_sha256': (doc['hash_sha256'] ?? '').toString(),
      'ocr_json': (doc['ocr_json'] ?? '{}').toString(),
    });
  }

  Future<void> savePixCharge(Map<String, dynamic> charge) async {
    final db = await database;
    final ref = (charge['referencia'] ?? '').toString().trim();
    if (ref.isNotEmpty) {
      final existing = await db.query(
        NexusSqlTables.cobrancasPix,
        where: 'referencia = ?',
        whereArgs: [ref],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        final patch = <String, dynamic>{};
        final nextStatus = (charge['status'] ?? '').toString().trim();
        if (nextStatus.isNotEmpty) patch['status'] = nextStatus;
        final nextMpId = (charge['mp_payment_id'] ?? '').toString().trim();
        if (nextMpId.isNotEmpty) patch['mp_payment_id'] = nextMpId;
        final nextPix = (charge['pix_copia_cola'] ?? '').toString().trim();
        if (nextPix.isNotEmpty) patch['pix_copia_cola'] = nextPix;
        final nextLink = (charge['link_pagamento'] ?? '').toString().trim();
        if (nextLink.isNotEmpty) patch['link_pagamento'] = nextLink;
        final nextPagoEm = (charge['pago_em'] ?? '').toString().trim();
        if (nextPagoEm.isNotEmpty) {
          patch['pago_em'] = nextPagoEm;
        } else if (nextStatus == 'PAGO' || nextStatus == 'APPROVED') {
          patch['pago_em'] = DateTime.now().toUtc().toIso8601String();
        }
        if (charge['valor_final'] != null) {
          final vf = _toDouble(charge['valor_final']);
          if (vf > 0) patch['valor_final'] = vf;
        }
        if (patch.isNotEmpty) {
          await db.update(
            NexusSqlTables.cobrancasPix,
            patch,
            where: 'referencia = ?',
            whereArgs: [ref],
          );
        }
        return;
      }
    }
    final splitEsc = _toDouble(charge['split_escritorio_pct'], 85.0);
    final valorFinal = _toDouble(charge['valor_final']);
    final valorOriginal = _toDouble(charge['valor_original'], valorFinal);
    final nextStatus =
        (charge['status'] ?? 'AGUARDANDO_PAGAMENTO').toString().trim();
    await db.insert(NexusSqlTables.cobrancasPix, {
      'empresa_id': _toInt(charge['empresa_id'], 1),
      'referencia': ref.isEmpty
          ? 'NEX_${DateTime.now().millisecondsSinceEpoch}'
          : ref,
      'descricao': (charge['descricao'] ?? 'Cobrança Nexus').toString(),
      'metodo': (charge['metodo'] ?? 'PIX').toString(),
      'valor_original': valorOriginal,
      'juros': _toDouble(charge['juros']),
      'multa': _toDouble(charge['multa']),
      'correcao_selic': _toDouble(charge['correcao_selic']),
      'valor_final': valorFinal,
      'vencimento': (charge['vencimento'] ??
              DateTime.now().toIso8601String().substring(0, 10))
          .toString(),
      'status': nextStatus.isNotEmpty ? nextStatus : 'AGUARDANDO_PAGAMENTO',
      'mp_payment_id': (charge['mp_payment_id'] ?? '').toString(),
      'pix_copia_cola': (charge['pix_copia_cola'] ?? '').toString(),
      'link_pagamento': (charge['link_pagamento'] ?? '').toString(),
      'split_escritorio_pct': splitEsc,
      'split_parceiro_pct':
          _toDouble(charge['split_parceiro_pct'], 100.0 - splitEsc),
      'parceiro_chave_pix':
          (charge['parceiro_chave_pix'] ?? '').toString(),
      'pago_em': charge['pago_em']?.toString(),
    });
  }

  Future<List<Map<String, dynamic>>> listPixCharges({int limit = 40}) async {
    final db = await database;
    return db.query(NexusSqlTables.cobrancasPix,
        orderBy: 'id DESC', limit: limit);
  }

  Future<void> saveNotification(Map<String, dynamic> n) async {
    final db = await database;
    final key = (n['rtdb_key'] ?? n['firebase_key'] ?? '').toString().trim();
    if (key.isNotEmpty) {
      final ex = await db.query(
        NexusSqlTables.notificacoes,
        columns: ['id'],
        where: 'rtdb_key = ? OR firebase_key = ?',
        whereArgs: [key, key],
        limit: 1,
      );
      if (ex.isNotEmpty) return;
    }
    await db.insert(NexusSqlTables.notificacoes, {
      'empresa_id': (n['empresa_id'] as num?)?.toInt() ?? 1,
      'usuario_id': (n['usuario_id'] ?? '').toString(),
      'titulo': (n['titulo'] ?? 'Notificação Tributária').toString(),
      'mensagem': (n['mensagem'] ?? '').toString(),
      'tipo': (n['tipo'] ?? n['nivel'] ?? 'INFO').toString(),
      'nivel': (n['nivel'] ?? n['tipo'] ?? 'INFO').toString(),
      'lida': (n['lida'] as num?)?.toInt() ?? 0,
      'voice_spoken': (n['voice_spoken'] as num?)?.toInt() ?? 0,
      'firebase_key': key,
      'rtdb_key': key,
    });
  }

  Future<List<Map<String, dynamic>>> listNotifications({int limit = 30}) async {
    final db = await database;
    return db.query(NexusSqlTables.notificacoes,
        orderBy: 'id DESC', limit: limit);
  }

  Future<void> saveTaxCalculation(Map<String, dynamic> tax) async {
    final db = await database;
    await db.insert(NexusSqlTables.tributos, {
      'empresa_id': (tax['empresa_id'] as num?)?.toInt() ?? 1,
      'competencia': (tax['competencia'] ??
              DateTime.now().toIso8601String().substring(0, 7))
          .toString(),
      'tributo': (tax['tributo'] ?? 'DAS').toString(),
      'codigo': (tax['codigo'] ?? '').toString(),
      'base_calculo': (tax['base_calculo'] as num?)?.toDouble() ?? 0.0,
      'aliquota': (tax['aliquota'] as num?)?.toDouble() ?? 0.0,
      'valor_calculado': (tax['valor_calculado'] as num?)?.toDouble() ?? 0.0,
      'vencimento': tax['vencimento']?.toString(),
      'status': (tax['status'] ?? 'CALCULADO').toString(),
      'observacoes': (tax['observacoes'] ?? '').toString(),
    });
  }

  Future<void> saveObligation(Map<String, dynamic> ob) async {
    final db = await database;
    await db.insert(NexusSqlTables.obrigacoes, {
      'empresa_id': (ob['empresa_id'] as num?)?.toInt() ?? 1,
      'competencia': (ob['competencia'] ??
              DateTime.now().toIso8601String().substring(0, 7))
          .toString(),
      'nome': (ob['nome'] ?? 'Obrigação Acessória').toString(),
      'codigo': (ob['codigo'] ?? '').toString(),
      'tipo': (ob['tipo'] ?? 'FISCAL').toString(),
      'vencimento': (ob['vencimento'] ??
              DateTime.now().toIso8601String().substring(0, 10))
          .toString(),
      'status': (ob['status'] ?? 'PENDENTE').toString(),
      'protocolo': (ob['protocolo'] ?? '').toString(),
      'observacoes': (ob['observacoes'] ?? '').toString(),
    });
  }

  /// Snapshot consolidado real das tabelas SQLite locais para o Scanner Tributário offline
  Future<Map<String, dynamic>> getScannerMetricsSnapshot({
    int empresaId = 1,
    String uf = 'SP',
  }) async {
    final db = await database;
    final empresas = await db.query(NexusSqlTables.empresas,
        orderBy: 'id DESC', limit: 10);
    Map<String, dynamic>? empAtiva;
    for (final e in empresas) {
      if (_toInt(e['id']) == empresaId) {
        empAtiva = e;
        break;
      }
    }
    empAtiva ??= empresas.isNotEmpty ? empresas.first : null;
    final targetEmpresaId = _toInt(empAtiva?['id'], empresaId);

    final obs = await db.query(
      NexusSqlTables.obrigacoes,
      where: "empresa_id = ? AND status <> 'ENTREGUE'",
      whereArgs: [targetEmpresaId],
      orderBy: 'vencimento ASC',
      limit: 15,
    );
    final taxAgg = await db.rawQuery(
      'SELECT COALESCE(SUM(base_calculo), 0) AS sum_base, COALESCE(SUM(valor_calculado), 0) AS sum_val, COUNT(*) AS qtd FROM ${NexusSqlTables.tributos} WHERE empresa_id = ?',
      [targetEmpresaId],
    );
    final pixAgg = await db.rawQuery(
      "SELECT COALESCE(SUM(valor_final), 0) AS sum_pix, COUNT(*) AS qtd FROM ${NexusSqlTables.cobrancasPix} WHERE empresa_id = ? AND status NOT IN ('PAGO', 'CANCELADO')",
      [targetEmpresaId],
    );
    final lastScen = await db.query(
      NexusSqlTables.cenariosTributarios,
      where: 'empresa_id = ?',
      whereArgs: [targetEmpresaId],
      orderBy: 'id DESC',
      limit: 1,
    );

    return {
      'empresa': empAtiva,
      'uf': (empAtiva?['estado'] ?? uf).toString(),
      'obrigacoes_pendentes': obs,
      'sum_tributos_base': _toDouble(taxAgg.first['sum_base']),
      'sum_tributos_val': _toDouble(taxAgg.first['sum_val']),
      'sum_cobrancas_abertas': _toDouble(pixAgg.first['sum_pix']),
      'ultimo_cenario': lastScen.isNotEmpty ? lastScen.first : null,
    };
  }

  Future<List<Map<String, dynamic>>> listUpcomingObligationsAndCharges({
    int withinDays = 5,
  }) async {
    final db = await database;
    final cutoff = DateTime.now()
        .add(Duration(days: withinDays))
        .toIso8601String()
        .substring(0, 10);
    final results = <Map<String, dynamic>>[];
    try {
      final obs = await db.query(
        NexusSqlTables.obrigacoes,
        where: "status <> 'ENTREGUE' AND vencimento <= ?",
        whereArgs: [cutoff],
        orderBy: 'vencimento ASC',
        limit: 15,
      );
      for (final r in obs) {
        results.add({...r, 'origem_tabela': NexusSqlTables.obrigacoes});
      }
    } catch (_) {}
    try {
      final pix = await db.query(
        NexusSqlTables.cobrancasPix,
        where: "status NOT IN ('PAGO','CANCELADO') AND vencimento <= ?",
        whereArgs: [cutoff],
        orderBy: 'vencimento ASC',
        limit: 15,
      );
      for (final r in pix) {
        results.add({...r, 'origem_tabela': NexusSqlTables.cobrancasPix});
      }
    } catch (_) {}
    return results;
  }
}
