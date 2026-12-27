import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/nexus_contracts.dart';
import '../config/nexus_theme.dart';
import 'ai_tax_service.dart';
import 'backends_service.dart';
import 'tax_core_service.dart';

enum HardwareCategory {
  printer('IMPRESSORA', 'Impressoras (Térmica / ZPL / Laser)', Icons.print_rounded),
  scale('BALANCA', 'Balanças Comerciais / Fiscais', Icons.scale_rounded),
  posPinpad('POS_PINPAD', 'Maquininhas POS / Pinpads TEF', Icons.point_of_sale_rounded),
  barcodeScanner('LEITOR_CODIGO', 'Leitores Código de Barras / QR', Icons.qr_code_scanner_rounded),
  drawerDisplay('GAVETA_VISOR', 'Gavetas & Visores de Caixa', Icons.inventory_2_rounded);

  final String code;
  final String label;
  final IconData icon;
  const HardwareCategory(this.code, this.label, this.icon);

  static HardwareCategory fromCode(String raw) {
    final up = raw.toUpperCase();
    return HardwareCategory.values.firstWhere(
      (c) => c.code == up,
      orElse: () => HardwareCategory.printer,
    );
  }
}

enum HardwareFeedbackMode {
  voice('voice', 'Voz (TTS)'),
  text('text', 'Texto'),
  both('both', 'Ambos (Voz + Texto)');

  final String code;
  final String label;
  const HardwareFeedbackMode(this.code, this.label);

  static HardwareFeedbackMode fromCode(String? raw) {
    return HardwareFeedbackMode.values.firstWhere(
      (m) => m.code == raw,
      orElse: () => HardwareFeedbackMode.both,
    );
  }
}

enum PrintDispatchTarget {
  localOsDialog('LOCAL_OS', 'Impressora Local / Windows / Spooler SO'),
  mobileShareOrBluetooth('MOBILE_BT', 'Mobile / Bluetooth ESC-POS / Share PDF'),
  remoteServerQueue('REMOTE_QUEUE', 'Fila de Impressão Remota (Filiais / Nuvem)');

  final String code;
  final String label;
  const PrintDispatchTarget(this.code, this.label);
}

class HardwareDeviceProfile {
  final String id;
  final HardwareCategory category;
  final String brand;
  final String model;
  final List<String> ports;
  final String protocol;
  final String driverUrl;
  final String notes;
  final String ipOrMac;
  final bool isCustom;

  const HardwareDeviceProfile({
    required this.id,
    required this.category,
    required this.brand,
    required this.model,
    required this.ports,
    required this.protocol,
    this.driverUrl = '',
    this.notes = '',
    this.ipOrMac = '',
    this.isCustom = false,
  });

  String get displayName => '$brand $model';

  Map<String, dynamic> toJson() => {
        'id': id,
        'category': category.code,
        'brand': brand,
        'model': model,
        'ports': ports,
        'protocol': protocol,
        'driver_url': driverUrl,
        'notes': notes,
        'ip_or_mac': ipOrMac,
        'is_custom': isCustom,
      };

  factory HardwareDeviceProfile.fromJson(Map<String, dynamic> m) {
    return HardwareDeviceProfile(
      id: (m['id'] ?? 'hw_custom_${DateTime.now().millisecondsSinceEpoch}').toString(),
      category: HardwareCategory.fromCode((m['category'] ?? m['categoria'] ?? 'IMPRESSORA').toString()),
      brand: (m['brand'] ?? m['fabricante'] ?? 'Genérico').toString(),
      model: (m['model'] ?? m['modelo'] ?? 'Modelo').toString(),
      ports: m['ports'] is List
          ? (m['ports'] as List).map((e) => e.toString()).toList()
          : [(m['porta_conexao'] ?? 'USB').toString()],
      protocol: (m['protocol'] ?? m['protocolo'] ?? 'ESCPOS').toString(),
      driverUrl: (m['driver_url'] ?? '').toString(),
      notes: (m['notes'] ?? m['observacoes'] ?? '').toString(),
      ipOrMac: (m['ip_or_mac'] ?? '').toString(),
      isCustom: m['is_custom'] == true,
    );
  }
}

class HardwareDiagnosticIssue {
  final String code;
  final String symptomTitle;
  final String probableCause;
  final List<String> stepByStepFix;
  final String voiceScript;

  const HardwareDiagnosticIssue({
    required this.code,
    required this.symptomTitle,
    required this.probableCause,
    required this.stepByStepFix,
    required this.voiceScript,
  });
}

class RemotePrintJobRecord {
  final String id;
  final String hardwareName;
  final String protocol;
  final String documentTitle;
  final String tipoTrabalho;
  final int copies;
  final String status;
  final String createdAt;

  const RemotePrintJobRecord({
    required this.id,
    required this.hardwareName,
    required this.protocol,
    required this.documentTitle,
    required this.tipoTrabalho,
    required this.copies,
    required this.status,
    required this.createdAt,
  });

  factory RemotePrintJobRecord.fromJson(Map<String, dynamic> m) {
    return RemotePrintJobRecord(
      id: (m['id'] ?? m['job_id'] ?? '').toString(),
      hardwareName: (m['hardware_nome'] ?? m['hardware_name'] ?? 'Impressora').toString(),
      protocol: (m['protocolo'] ?? m['protocol'] ?? 'ESCPOS').toString(),
      documentTitle: (m['documento_titulo'] ?? 'Documento Nexus').toString(),
      tipoTrabalho: (m['tipo_trabalho'] ?? 'PDF').toString(),
      copies: (m['copias'] as num?)?.toInt() ?? 1,
      status: (m['status'] ?? 'NA_FILA').toString(),
      createdAt: (m['criado_em'] ?? m['created_at'] ?? '').toString(),
    );
  }
}

/// Serviço Completo de Hardware & Periféricos do Nexus Tributário:
/// - Catálogo pré-mapeado + extensão personalizada pelo usuário (Impressoras, Balanças, POS/Pinpads, Leitores, Gavetas)
/// - Diagnóstico comportamental de falhas (cabo, baud-rate, protocolo ESC/POS vs ZPL, Bluetooth, Spooler Windows)
/// - Orientação passo a passo configurável por Voz (TTS), Texto ou Ambos
/// - Fila local/remota "Enviar para impressão" sincronizada com PHP e Firebase RTDB
class NexusInteligenceHardwaresService extends ChangeNotifier {
  NexusInteligenceHardwaresService._();
  static final NexusInteligenceHardwaresService instance =
      NexusInteligenceHardwaresService._();

  static const String _prefFeedbackMode = 'nexus_hw_feedback_mode_v1';
  static const String _prefCustomDevices = 'nexus_hw_custom_devices_v1';
  static const String _prefSelectedPrinterId = 'nexus_hw_selected_printer_v1';
  static const String _prefEndpointOverrides = 'nexus_hw_endpoint_overrides_v1';

  bool _initialized = false;
  HardwareFeedbackMode _feedbackMode = HardwareFeedbackMode.both;
  String _selectedPrinterId = 'epson_tmt20x';
  final List<HardwareDeviceProfile> _customDevices = [];
  final Map<String, String> _endpointOverrides = {};
  final List<RemotePrintJobRecord> _remoteQueue = [];
  String? _lastStatusMessage;

  HardwareFeedbackMode get feedbackMode => _feedbackMode;
  String get selectedPrinterId => _selectedPrinterId;
  List<HardwareDeviceProfile> get customDevices => List.unmodifiable(_customDevices);
  List<RemotePrintJobRecord> get remoteQueue => List.unmodifiable(_remoteQueue);
  String? get lastStatusMessage => _lastStatusMessage;

  String effectiveEndpointFor(HardwareDeviceProfile device) {
    final override = _endpointOverrides[device.id];
    if (override != null && override.trim().isNotEmpty) {
      return override.trim();
    }
    return device.ipOrMac.trim();
  }

  ({String host, int port}) parseHostPort(String raw, {int defaultPort = 9100}) {
    final cleaned = raw.trim();
    if (cleaned.isEmpty) return (host: '', port: defaultPort);
    final idx = cleaned.lastIndexOf(':');
    if (idx > 0 && idx < cleaned.length - 1 && !cleaned.contains('-')) {
      final host = cleaned.substring(0, idx).trim();
      final p = int.tryParse(cleaned.substring(idx + 1).trim());
      if (p != null && p > 0 && p <= 65535) {
        return (host: host, port: p);
      }
    }
    return (host: cleaned, port: defaultPort);
  }

  static const List<HardwareDeviceProfile> builtInCatalog = [
    // IMPRESSORAS
    HardwareDeviceProfile(
      id: 'epson_tmt20x',
      category: HardwareCategory.printer,
      brand: 'Epson',
      model: 'TM-T20X / TM-T88VII',
      ports: ['USB', 'TCP/IP (9100)', 'Serial'],
      protocol: 'ESCPOS',
      driverUrl: 'https://epson.com.br/Suporte/Ponto-de-venda/c/s300',
      notes: 'Térmica 80mm padrão NFC-e/Pix/Comprovante. Suporta corte automático e abertura de gaveta RJ11.',
    ),
    HardwareDeviceProfile(
      id: 'bematech_mp4200th',
      category: HardwareCategory.printer,
      brand: 'Bematech / Elgin',
      model: 'MP-4200 TH / Bematech High-Speed',
      ports: ['USB', 'Ethernet TCP/IP', 'Serial'],
      protocol: 'ESCPOS_BEMATECH',
      driverUrl: 'https://www.bematech.com.br/suporte',
      notes: 'Alternar DIP-Switch ou utilitário para modo ESC/Bema ou ESC/POS conforme emulador fiscal.',
    ),
    HardwareDeviceProfile(
      id: 'elgin_i9',
      category: HardwareCategory.printer,
      brand: 'Elgin',
      model: 'Elgin i9 / i7 Plus',
      ports: ['USB', 'TCP/IP', 'Bluetooth'],
      protocol: 'ESCPOS',
      driverUrl: 'https://www.elgin.com.br/automacao',
      notes: 'Compatível com guias resumidas, DANFE simplificado e comprovantes Pix.',
    ),
    HardwareDeviceProfile(
      id: 'daruma_dr800',
      category: HardwareCategory.printer,
      brand: 'Daruma',
      model: 'DR800 L / H',
      ports: ['USB', 'Ethernet', 'Serial'],
      protocol: 'ESCPOS_DARUMA',
      notes: 'Driver Windows Spooler ou comunicação direta RAW 9100.',
    ),
    HardwareDeviceProfile(
      id: 'zebra_zd220',
      category: HardwareCategory.printer,
      brand: 'Zebra',
      model: 'ZD220 / ZT230 / GC420t',
      ports: ['USB', 'Ethernet TCP/IP', 'Bluetooth'],
      protocol: 'ZPL / EPL',
      driverUrl: 'https://www.zebra.com/br/pt/support-downloads.html',
      notes: 'Etiquetas patrimoniais, processos fiscais e códigos de barras Code128/QR.',
    ),
    HardwareDeviceProfile(
      id: 'argox_os214',
      category: HardwareCategory.printer,
      brand: 'Argox',
      model: 'OS-214 Plus / OS-2140',
      ports: ['USB', 'Serial'],
      protocol: 'PPLA / PPLB',
      notes: 'Calibrar sensor gap antes da primeira impressão de lote.',
    ),
    HardwareDeviceProfile(
      id: 'laser_a4_ipp',
      category: HardwareCategory.printer,
      brand: 'HP / Brother / Canon / Epson EcoTank',
      model: 'Laser / Jato de Tinta A4 Corporativa (PDF/IPP)',
      ports: ['Wi-Fi', 'Ethernet IPP', 'USB'],
      protocol: 'PDF_IPP',
      notes: 'Ideal para Pareceres Tributários, Contratos ICP-Brasil, Relatórios PDF e Guias DARF/DAS completas.',
    ),
    // BALANÇAS
    HardwareDeviceProfile(
      id: 'toledo_prix',
      category: HardwareCategory.scale,
      brand: 'Toledo',
      model: 'Prix 3 Fit / Prix 4 Uno',
      ports: ['Serial RS232', 'USB-Serial', 'TCP/IP'],
      protocol: 'TOLEDO_P05',
      notes: 'Baud 9600/4800, 8N1 ou 7E1 conforme jumper interno. Útil para conferência de carga/NCM peso bruto.',
    ),
    HardwareDeviceProfile(
      id: 'filizola_cs',
      category: HardwareCategory.scale,
      brand: 'Filizola',
      model: 'CS15 / MF / Platina',
      ports: ['Serial RS232', 'USB'],
      protocol: 'FILIZOLA_P01',
      notes: 'Enviar ENQ (0x05) para leitura contínua ou por demanda.',
    ),
    HardwareDeviceProfile(
      id: 'urano_elgin_ramuza',
      category: HardwareCategory.scale,
      brand: 'Urano / Elgin / Ramuza / Balmak',
      model: 'Pop-S / DP-30 / IDR / Orion',
      ports: ['Serial RS232', 'USB'],
      protocol: 'SERIAL_CONTINUO',
      notes: 'Verificar porta COM no Gerenciador de Dispositivos e estabilidade do prato.',
    ),
    // POS / PINPADS
    HardwareDeviceProfile(
      id: 'mercadopago_point',
      category: HardwareCategory.posPinpad,
      brand: 'Mercado Pago',
      model: 'Point Pro 2 / Point Smart',
      ports: ['Wi-Fi', '4G', 'Bluetooth'],
      protocol: 'MERCADOPAGO_API_POS',
      notes: 'Integrada ao fluxo de cobrança de honorários e Pix dinâmico.',
    ),
    HardwareDeviceProfile(
      id: 'stone_pagseguro_cielo',
      category: HardwareCategory.posPinpad,
      brand: 'Stone / PagSeguro / Cielo / Rede / Getnet',
      model: 'Smart POS / LIO+ / Moderninha Smart',
      ports: ['Wi-Fi', '4G', 'Bluetooth'],
      protocol: 'POS_SMART_SDK',
      notes: 'Conciliação automática de recebíveis para apuração PIS/COFINS/DAS.',
    ),
    HardwareDeviceProfile(
      id: 'gertec_ingenico_pax',
      category: HardwareCategory.posPinpad,
      brand: 'Gertec / Ingenico / Verifone / PAX',
      model: 'PPC930 / IPP320 / VX820 / A910',
      ports: ['USB CDC', 'Bluetooth', 'Serial'],
      protocol: 'ABECS_TEF',
      notes: 'Exige biblioteca compartilhada TEF e cabo USB sem hub passivo.',
    ),
    // LEITORES
    HardwareDeviceProfile(
      id: 'honeywell_zebra_scanner',
      category: HardwareCategory.barcodeScanner,
      brand: 'Honeywell / Zebra / Elgin / Datalogic / Gertec',
      model: 'Voyager 1200g / DS2208 / BS-313 / QD2430 / Nonus',
      ports: ['USB HID', 'Bluetooth HID', 'Serial SPP'],
      protocol: 'HID_KEYBOARD_CR',
      notes: 'Captura imediata de linha digitável de guias DARF/DAS/Boleto e chave de 44 dígitos NF-e/CT-e.',
    ),
    // GAVETAS & VISORES
    HardwareDeviceProfile(
      id: 'gaveta_display_elgin_bematech',
      category: HardwareCategory.drawerDisplay,
      brand: 'Bematech / Elgin / Menno / Gertec',
      model: 'GD-56 / MG-40 / Display VFD-2000',
      ports: ['RJ11 (via Impressora)', 'USB', 'Serial'],
      protocol: 'ESCPOS_PULSE_27_112',
      notes: 'Acionamento via pulso ESC p m t1 t2 diretamente pela porta RJ11 da impressora térmica.',
    ),
  ];

  List<HardwareDeviceProfile> get allDevices => [
        ...builtInCatalog,
        ..._customDevices,
      ];

  HardwareDeviceProfile get activePrinter => allDevices.firstWhere(
        (d) => d.id == _selectedPrinterId,
        orElse: () => builtInCatalog.first,
      );

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      _feedbackMode =
          HardwareFeedbackMode.fromCode(prefs.getString(_prefFeedbackMode));
      _selectedPrinterId =
          prefs.getString(_prefSelectedPrinterId) ?? 'epson_tmt20x';
      final rawOverrides = prefs.getString(_prefEndpointOverrides);
      if (rawOverrides != null && rawOverrides.isNotEmpty) {
        final dec = jsonDecode(rawOverrides);
        if (dec is Map) {
          _endpointOverrides
            ..clear()
            ..addAll(dec.map((k, v) => MapEntry(k.toString(), v.toString())));
        }
      }
      final rawCustom = prefs.getString(_prefCustomDevices);
      if (rawCustom != null && rawCustom.isNotEmpty) {
        final list = jsonDecode(rawCustom);
        if (list is List) {
          _customDevices
            ..clear()
            ..addAll(list
                .whereType<Map>()
                .map((m) => HardwareDeviceProfile.fromJson(Map<String, dynamic>.from(m))));
        }
      }
    } catch (_) {}
    notifyListeners();
  }

  Future<void> setFeedbackMode(HardwareFeedbackMode mode) async {
    await init();
    _feedbackMode = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefFeedbackMode, mode.code);
    notifyListeners();
    await deliverGuidance(
      title: 'Modo de orientação de hardware alterado',
      steps: ['Modo ativo: ${mode.label}.'],
      voiceMessage: 'Modo de orientação de hardware ajustado para ${mode.label}.',
    );
  }

  Future<void> selectActivePrinter(HardwareDeviceProfile device) async {
    await init();
    _selectedPrinterId = device.id;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefSelectedPrinterId, device.id);
    _lastStatusMessage = 'Dispositivo ativo: ${device.displayName} (${device.protocol}).';
    notifyListeners();
  }

  Future<void> updateDeviceEndpoint(String deviceId, String ipOrPort) async {
    await init();
    final trimmed = ipOrPort.trim();
    if (trimmed.isEmpty) {
      _endpointOverrides.remove(deviceId);
    } else {
      _endpointOverrides[deviceId] = trimmed;
    }
    final idx = _customDevices.indexWhere((d) => d.id == deviceId);
    if (idx >= 0) {
      final old = _customDevices[idx];
      _customDevices[idx] = HardwareDeviceProfile(
        id: old.id,
        category: old.category,
        brand: old.brand,
        model: old.model,
        ports: old.ports,
        protocol: old.protocol,
        driverUrl: old.driverUrl,
        notes: old.notes,
        ipOrMac: trimmed,
        isCustom: old.isCustom,
      );
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefEndpointOverrides, jsonEncode(_endpointOverrides));
    await prefs.setString(
      _prefCustomDevices,
      jsonEncode(_customDevices.map((e) => e.toJson()).toList()),
    );
    _lastStatusMessage = trimmed.isEmpty
        ? 'Endereço IP/MAC removido para $deviceId.'
        : 'Endereço configurado para $deviceId: $trimmed.';
    notifyListeners();
  }

  Future<void> removeCustomHardware(String deviceId) async {
    await init();
    _customDevices.removeWhere((d) => d.id == deviceId);
    _endpointOverrides.remove(deviceId);
    if (_selectedPrinterId == deviceId) {
      _selectedPrinterId = builtInCatalog.first.id;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefCustomDevices,
      jsonEncode(_customDevices.map((e) => e.toJson()).toList()),
    );
    await prefs.setString(_prefEndpointOverrides, jsonEncode(_endpointOverrides));
    await prefs.setString(_prefSelectedPrinterId, _selectedPrinterId);
    _lastStatusMessage = 'Hardware personalizado removido do catálogo local.';
    notifyListeners();
  }

  Future<HardwareDeviceProfile> addCustomHardware({
    required HardwareCategory category,
    required String brand,
    required String model,
    required String port,
    required String protocol,
    String ipOrMac = '',
    String driverUrl = '',
    String notes = '',
  }) async {
    await init();
    final device = HardwareDeviceProfile(
      id: 'hw_custom_${DateTime.now().millisecondsSinceEpoch}',
      category: category,
      brand: brand.trim(),
      model: model.trim(),
      ports: [port.trim()],
      protocol: protocol.trim().toUpperCase(),
      ipOrMac: ipOrMac.trim(),
      driverUrl: driverUrl.trim(),
      notes: notes.trim(),
      isCustom: true,
    );
    _customDevices.insert(0, device);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefCustomDevices,
      jsonEncode(_customDevices.map((e) => e.toJson()).toList()),
    );

    if (category == HardwareCategory.printer) {
      await selectActivePrinter(device);
    }

    await NexusBackendsService.instance.executar(
      targetMethod: NexusBackendMethods.hardwareCustomSalvar,
      arguments: {
        'usuario_id':
            NexusTaxCoreService.instance.session?.usuarioId ?? 'usr_demo',
        'categoria': category.code,
        'fabricante': device.brand,
        'modelo': device.model,
        'porta_conexao': port,
        'protocolo': device.protocol,
        'ip_ou_mac': device.ipOrMac,
        'driver_url': device.driverUrl,
        'observacoes': device.notes,
      },
      queueIfOffline: true,
    );
    notifyListeners();
    return device;
  }

  Future<void> deliverGuidance({
    required String title,
    required List<String> steps,
    required String voiceMessage,
  }) async {
    await init();
    _lastStatusMessage = '$title: ${steps.join(' ')}';
    notifyListeners();
    if (_feedbackMode == HardwareFeedbackMode.voice ||
        _feedbackMode == HardwareFeedbackMode.both) {
      await NexusVoiceEngine.instance.speak(voiceMessage, withChime: false);
    }
  }

  /// Motor comportamental de diagnóstico de falhas de hardware/driver/porta/protocolo
  Future<HardwareDiagnosticIssue> runBehavioralDiagnostic({
    required HardwareDeviceProfile device,
    required String symptomKey,
    bool deliverFeedback = true,
  }) async {
    await init();
    late final HardwareDiagnosticIssue issue;
    switch (symptomKey) {
      case 'protocol_garbage':
        issue = HardwareDiagnosticIssue(
          code: 'PROTOCOL_MISMATCH',
          symptomTitle: 'Caracteres estranhos ou etiquetas cortadas (${device.displayName})',
          probableCause: 'Incompatibilidade entre driver Spooler e comandos RAW (${device.protocol}).',
          stepByStepFix: [
            '1. Confirme se a impressora está configurada no modo ${device.protocol}.',
            '2. Em Zebra/Argox, calibre o sensor de etiqueta segurando o botão FEED por 3 piscadas.',
            '3. Para PDFs A4, use o alvo "Impressora Local / Spooler SO" em vez de RAW TCP 9100.',
          ],
          voiceScript:
              'Diagnóstico concluído para ${device.displayName}. Há divergência de protocolo. Verifique se a impressora está operando em ${device.protocol} e envie PDFs A4 pelo Spooler do sistema.',
        );
        break;
      case 'bluetooth_android':
        issue = HardwareDiagnosticIssue(
          code: 'BLUETOOTH_PAIRING_ANDROID',
          symptomTitle: 'Bluetooth desconectando no Android (${device.displayName})',
          probableCause: 'Permissão de Dispositivos Próximos ou pareamento PIN pendente.',
          stepByStepFix: [
            '1. Abra Configurações do Android > Bluetooth e pareie com PIN 0000 ou 1234.',
            '2. Conceda permissão de "Dispositivos Próximos" ao Nexus Tributário.',
            '3. Mantenha a impressora ligada a menos de 5 metros sem economia de bateria.',
          ],
          voiceScript:
              'Para estabilizar o Bluetooth da ${device.displayName}, confira o pareamento com PIN padrão e ative a permissão de dispositivos próximos nas configurações do aparelho.',
        );
        break;
      case 'scale_port':
        issue = HardwareDiagnosticIssue(
          code: 'BAUD_RATE_OR_PORT_MISMATCH',
          symptomTitle: 'Balança/Periférico serial sem leitura (${device.displayName})',
          probableCause: 'Porta COM ocupada por outro software ou Baud Rate diferente de 9600/4800.',
          stepByStepFix: [
            '1. Feche outros softwares de PDV que estejam travando a porta serial COM.',
            '2. Configure velocidade 9600 bps, 8 bits de dados, sem paridade (ou 7E1 para Toledo antiga).',
            '3. Zere/tare o prato antes de acionar a captura.',
          ],
          voiceScript:
              'Verifique se nenhum outro programa está bloqueando a porta serial da ${device.displayName} e ajuste a taxa de comunicação para 9600 bps.',
        );
        break;
      case 'pinpad_tef':
        issue = HardwareDiagnosticIssue(
          code: 'PINPAD_TEF_NOT_FOUND',
          symptomTitle: 'Pinpad/POS não responde ao checkout',
          probableCause: 'Cabo USB em hub sem energia ou tabela de chaves EMV desatualizada.',
          stepByStepFix: [
            '1. Conecte o Pinpad diretamente em porta USB traseira/principal sem adaptadores.',
            '2. Para Smart POS (Mercado Pago/Stone), valide se o Wi-Fi está na mesma sub-rede.',
            '3. Execute a carga de tabelas/chaves no gerenciador da adquirente.',
          ],
          voiceScript:
              'Conecte o Pinpad diretamente à porta USB principal ou confira a rede Wi-Fi da maquininha Smart POS.',
        );
        break;
      default:
        issue = HardwareDiagnosticIssue(
          code: 'OFFLINE_OR_SPOOLER',
          symptomTitle: 'Equipamento offline ou fila travada (${device.displayName})',
          probableCause: 'Cabo solto, IP alterado via DHCP ou Spooler de impressão pausado.',
          stepByStepFix: [
            '1. Imprima uma página de autoteste para confirmar o IP atual (porta padrão 9100).',
            '2. No Windows, reinicie o serviço "Spooler de Impressão" caso haja documentos presos.',
            '3. Se estiver em outra filial, envie pela "Fila de Impressão Remota".',
          ],
          voiceScript:
              'Equipamento ${device.displayName} sem resposta. Confira a alimentação, o endereço IP de rede ou utilize a Fila de Impressão Remota para outra filial.',
        );
    }

    if (deliverFeedback) {
      await deliverGuidance(
        title: issue.symptomTitle,
        steps: issue.stepByStepFix,
        voiceMessage: issue.voiceScript,
      );
    }
    return issue;
  }

  /// Dispatcher universal "Enviar para impressão" (Local OS / Mobile Bluetooth / Fila Remota PHP)
  Future<({bool ok, String message})> sendToPrint({
    required String documentTitle,
    required Uint8List pdfBytes,
    String summaryText = '',
    int copies = 1,
    PrintDispatchTarget target = PrintDispatchTarget.localOsDialog,
    HardwareDeviceProfile? device,
    String tipoTrabalho = 'PDF',
  }) async {
    await init();
    final targetDev = device ?? activePrinter;

    if (target == PrintDispatchTarget.localOsDialog) {
      try {
        await Printing.layoutPdf(
          name: documentTitle,
          onLayout: (_) async => pdfBytes,
        );
        await deliverGuidance(
          title: 'Impressão local iniciada',
          steps: ['Documento "$documentTitle" enviado ao diálogo de impressão do sistema.'],
          voiceMessage: 'Documento $documentTitle enviado para a fila de impressão local.',
        );
        return (ok: true, message: 'Enviado para impressão local ($documentTitle).');
      } catch (e) {
        return (ok: false, message: 'Falha ao abrir diálogo de impressão: $e');
      }
    }

    if (target == PrintDispatchTarget.mobileShareOrBluetooth) {
      // Se houver IP TCP/IP configurado e resumo térmico/etiqueta, tenta socket RAW antes de fallback PDF
      final endpointRaw = effectiveEndpointFor(targetDev);
      final parsed = parseHostPort(endpointRaw);
      if (parsed.host.contains('.') &&
          !targetDev.protocol.contains('PDF') &&
          summaryText.isNotEmpty) {
        try {
          final socket = await Socket.connect(
            parsed.host,
            parsed.port,
            timeout: const Duration(seconds: 4),
          );
          final isZpl = targetDev.protocol.toUpperCase().contains('ZPL');
          final safeCopies = copies.clamp(1, 10);
          final rawBytes = <int>[];
          for (var c = 0; c < safeCopies; c++) {
            if (isZpl) {
              final cleanTitle = documentTitle.replaceAll('^', '').replaceAll('~', '');
              final cleanBody = summaryText.replaceAll('^', '').replaceAll('~', '');
              rawBytes.addAll(utf8.encode(
                '^XA^CF0,28^FO40,30^FD$cleanTitle^FS^CF0,20^FO40,75^FB520,6,4,L^FD$cleanBody^FS^XZ\n',
              ));
            } else {
              rawBytes.addAll([
                0x1B, 0x40, // ESC @ init
                ...utf8.encode('$documentTitle\n\n$summaryText\n\n\n'),
                0x1D, 0x56, 0x42, 0x00, // GS V cut
              ]);
            }
          }
          socket.add(rawBytes);
          await socket.flush();
          await socket.close();
          await deliverGuidance(
            title: 'Impressão TCP/IP concluída',
            steps: ['Enviado via RAW ${parsed.port} para ${targetDev.displayName} (${parsed.host}).'],
            voiceMessage: 'Comprovante impresso na impressora ${targetDev.displayName}.',
          );
          return (ok: true, message: 'Impresso via TCP/IP ${parsed.port} (${targetDev.displayName}).');
        } catch (_) {
          // Segue para Printing.sharePdf como fallback amigável
        }
      }

      try {
        await Printing.sharePdf(
          bytes: pdfBytes,
          filename: '${documentTitle.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_')}.pdf',
        );
        return (ok: true, message: 'PDF compartilhado com aplicativo de impressão Bluetooth/Nativo.');
      } catch (e) {
        return (ok: false, message: 'Falha ao compartilhar para impressão: $e');
      }
    }

    // Fila de Impressão Remota sincronizada com PHP + Firebase RTDB
    final endpointRaw = effectiveEndpointFor(targetDev);
    final parsed = parseHostPort(endpointRaw);
    final res = await NexusBackendsService.instance.executar(
      targetMethod: NexusBackendMethods.hardwareRemotoEnfileirar,
      arguments: {
        'usuario_id':
            NexusTaxCoreService.instance.session?.usuarioId ?? 'usr_demo',
        'hardware_id': targetDev.id,
        'hardware_nome': targetDev.displayName,
        'protocolo': targetDev.protocol,
        'host_ip': parsed.host,
        'porta': parsed.port,
        'documento_titulo': documentTitle,
        'tipo_trabalho': tipoTrabalho,
        'copias': copies,
        'conteudo_resumo': summaryText,
        'payload_base64':
            pdfBytes.length <= 180000 ? base64Encode(pdfBytes) : '',
      },
      queueIfOffline: true,
    );

    final inner = res['data'] is Map
        ? Map<String, dynamic>.from(res['data'] as Map)
        : res;
    _remoteQueue.insert(
      0,
      RemotePrintJobRecord(
        id: (inner['job_id'] ?? DateTime.now().millisecondsSinceEpoch).toString(),
        hardwareName: targetDev.displayName,
        protocol: targetDev.protocol,
        documentTitle: documentTitle,
        tipoTrabalho: tipoTrabalho,
        copies: copies,
        status: (inner['status'] ?? 'NA_FILA').toString(),
        createdAt: DateTime.now().toIso8601String(),
      ),
    );
    await deliverGuidance(
      title: 'Enfileirado na Impressão Remota',
      steps: ['Trabalho enviado para ${targetDev.displayName} no servidor PHP.'],
      voiceMessage: 'Trabalho $documentTitle enfileirado para impressão remota.',
    );
    notifyListeners();
    return (
      ok: true,
      message: (res['message'] ?? 'Enfileirado para impressão remota (${targetDev.displayName}).').toString(),
    );
  }

  /// Teste real de conectividade TCP/IP RAW (porta 9100 ou customizada)
  Future<({bool ok, int latencyMs, String message})> testTcpConnection(
    HardwareDeviceProfile device,
  ) async {
    await init();
    final endpoint = effectiveEndpointFor(device);
    final parsed = parseHostPort(endpoint);
    if (parsed.host.isEmpty || !parsed.host.contains('.')) {
      const msg = 'Configure primeiro um IP de rede válido (ex: 192.168.1.50 ou 192.168.1.50:9100).';
      _lastStatusMessage = msg;
      notifyListeners();
      return (ok: false, latencyMs: 0, message: msg);
    }

    final sw = Stopwatch()..start();
    try {
      final socket = await Socket.connect(
        parsed.host,
        parsed.port,
        timeout: const Duration(seconds: 4),
      );
      sw.stop();
      await socket.close();
      final msg = 'Conexão TCP ativa com ${device.displayName} em ${parsed.host}:${parsed.port} (${sw.elapsedMilliseconds} ms).';
      await deliverGuidance(
        title: 'Conexão TCP confirmada',
        steps: [msg],
        voiceMessage: 'Impressora ${device.displayName} respondeu na rede com latência de ${sw.elapsedMilliseconds} milissegundos.',
      );
      return (ok: true, latencyMs: sw.elapsedMilliseconds, message: msg);
    } catch (e) {
      sw.stop();
      final msg = 'Sem resposta TCP em ${parsed.host}:${parsed.port} ($e).';
      await runBehavioralDiagnostic(device: device, symptomKey: 'offline');
      return (ok: false, latencyMs: sw.elapsedMilliseconds, message: msg);
    }
  }

  /// Gera PDF real de autoteste + resumo térmico ESC/POS ou ZPL e envia ao dispositivo
  Future<Uint8List> buildTestPagePdf(HardwareDeviceProfile device) async {
    final doc = pw.Document();
    final now = DateTime.now().toIso8601String();
    final endpoint = effectiveEndpointFor(device);
    doc.addPage(
      pw.Page(
        pageFormat: device.protocol.contains('PDF')
            ? PdfPageFormat.a4
            : PdfPageFormat.roll80,
        build: (pw.Context ctx) => pw.Padding(
          padding: const pw.EdgeInsets.all(14),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                'NEXUS - GESTAO TRIBUTARIA AUTOMATICA',
                style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 13),
              ),
              pw.SizedBox(height: 6),
              pw.Text('PAGINA DE AUTOTESTE DE HARDWARE', style: const pw.TextStyle(fontSize: 10)),
              pw.Divider(),
              pw.Text('Dispositivo: ${device.displayName}', style: const pw.TextStyle(fontSize: 10)),
              pw.Text('Protocolo: ${device.protocol}', style: const pw.TextStyle(fontSize: 10)),
              pw.Text('Portas: ${device.ports.join(', ')}', style: const pw.TextStyle(fontSize: 10)),
              if (endpoint.isNotEmpty)
                pw.Text('Endpoint: $endpoint', style: const pw.TextStyle(fontSize: 10)),
              pw.Text('Emitido em: $now', style: const pw.TextStyle(fontSize: 9)),
            ],
          ),
        ),
      ),
    );
    return doc.save();
  }

  Future<({bool ok, String message})> printTestPage(
    HardwareDeviceProfile device, {
    PrintDispatchTarget? target,
  }) async {
    await init();
    final pdfBytes = await buildTestPagePdf(device);
    final endpoint = effectiveEndpointFor(device);
    final chosenTarget = target ??
        (endpoint.contains('.') && !device.protocol.contains('PDF')
            ? PrintDispatchTarget.mobileShareOrBluetooth
            : PrintDispatchTarget.localOsDialog);
    return sendToPrint(
      documentTitle: 'Autoteste Hardware ${device.brand} ${device.model}',
      pdfBytes: pdfBytes,
      summaryText:
          'AUTOTESTE NEXUS TRIBUTARIO\nEquipamento: ${device.displayName}\nProtocolo: ${device.protocol}\nData: ${DateTime.now().toIso8601String()}',
      target: chosenTarget,
      device: device,
      tipoTrabalho: 'AUTOTESTE_HARDWARE',
    );
  }

  Future<({bool ok, String message})> updateRemoteJobStatus({
    required String jobId,
    required String status,
  }) async {
    final normalized = status.trim().toUpperCase();
    final res = await NexusBackendsService.instance.executar(
      targetMethod: NexusBackendMethods.hardwareRemotoAtualizarStatus,
      arguments: {
        'job_id': jobId,
        'status': normalized,
      },
      queueIfOffline: true,
    );
    final idx = _remoteQueue.indexWhere((j) => j.id == jobId);
    if (idx >= 0) {
      final old = _remoteQueue[idx];
      _remoteQueue[idx] = RemotePrintJobRecord(
        id: old.id,
        hardwareName: old.hardwareName,
        protocol: old.protocol,
        documentTitle: old.documentTitle,
        tipoTrabalho: old.tipoTrabalho,
        copies: old.copies,
        status: normalized,
        createdAt: old.createdAt,
      );
    }
    _lastStatusMessage = 'Trabalho #$jobId atualizado para $normalized.';
    notifyListeners();
    return (
      ok: res['sucesso'] != false,
      message: (res['message'] ?? _lastStatusMessage!).toString(),
    );
  }

  Future<void> refreshRemoteQueue() async {
    final res = await NexusBackendsService.instance.executar(
      targetMethod: NexusBackendMethods.hardwareRemotoListar,
    );
    final inner = res['data'] is Map
        ? Map<String, dynamic>.from(res['data'] as Map)
        : res;
    if (inner['jobs'] is List) {
      _remoteQueue
        ..clear()
        ..addAll((inner['jobs'] as List)
            .whereType<Map>()
            .map((m) => RemotePrintJobRecord.fromJson(Map<String, dynamic>.from(m))));
    }
    if (inner['hardwares_customizados'] is List) {
      for (final raw in (inner['hardwares_customizados'] as List).whereType<Map>()) {
        final dev = HardwareDeviceProfile.fromJson(Map<String, dynamic>.from(raw));
        if (!_customDevices.any((c) => c.brand == dev.brand && c.model == dev.model)) {
          _customDevices.add(dev);
        }
      }
    }
    notifyListeners();
  }

  /// Validador/Interpretador de códigos lidos por leitores físicos USB HID / câmera (NF-e 44 dígitos ou Boleto/DARF)
  Map<String, dynamic> parseScannedFiscalBarcode(String rawCode) {
    final digits = rawCode.replaceAll(RegExp(r'\D'), '');
    if (digits.length == 44 && !digits.startsWith('8')) {
      return {
        'tipo': 'CHAVE_NFE_CTE_44',
        'uf_codigo': digits.substring(0, 2),
        'aamm': digits.substring(2, 6),
        'cnpj_emitente': digits.substring(6, 20),
        'modelo': digits.substring(20, 22),
        'chave': digits,
      };
    }
    if ((digits.length == 44 || digits.length == 48) && digits.startsWith('8')) {
      final centavos = int.tryParse(digits.substring(4, 15)) ?? 0;
      return {
        'tipo': 'GUIA_ARRECADACAO_DARF_DAS_FGTS',
        'valor_estimado': centavos / 100.0,
        'codigo_barras': digits,
      };
    }
    if (digits.length == 47) {
      return {
        'tipo': 'BOLETO_BANCARIO_HONORARIOS',
        'banco': digits.substring(0, 3),
        'linha_digitavel': digits,
      };
    }
    return {'tipo': 'CODIGO_GENERICO', 'conteudo': rawCode.trim()};
  }
}

/// Botão padrão reutilizável "Enviar para impressão" em relatórios, recibos, contratos e guias
class NexusSendToPrintButton extends StatelessWidget {
  final String documentTitle;
  final Future<Uint8List> Function() pdfBuilder;
  final String summaryText;
  final bool compact;

  const NexusSendToPrintButton({
    super.key,
    required this.documentTitle,
    required this.pdfBuilder,
    this.summaryText = '',
    this.compact = false,
  });

  Future<void> _openPrintOptions(BuildContext context) async {
    final hw = NexusInteligenceHardwaresService.instance;
    await hw.init();
    if (!context.mounted) return;

    final selectedTarget = await showModalBottomSheet<PrintDispatchTarget>(
      context: context,
      backgroundColor: NexusTheme.bgCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.print_rounded, color: NexusTheme.neonCyan),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Enviar para impressão · ${hw.activePrinter.displayName}',
                    style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ...PrintDispatchTarget.values.map(
              (t) => ListTile(
                leading: Icon(
                  t == PrintDispatchTarget.localOsDialog
                      ? Icons.desktop_windows_rounded
                      : (t == PrintDispatchTarget.mobileShareOrBluetooth
                          ? Icons.bluetooth_connected_rounded
                          : Icons.cloud_upload_rounded),
                  color: NexusTheme.neonEmerald,
                ),
                title: Text(t.label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                onTap: () => Navigator.of(ctx).pop(t),
              ),
            ),
            const Divider(),
            TextButton.icon(
              onPressed: () {
                Navigator.of(ctx).pop();
                NexusHardwareManagerSheet.show(context);
              },
              icon: const Icon(Icons.settings_input_component_rounded, size: 16),
              label: const Text('Gerenciar Impressoras / Diagnóstico / Fila Remota'),
            ),
          ],
        ),
      ),
    );

    if (selectedTarget == null || !context.mounted) return;
    final bytes = await pdfBuilder();
    final res = await hw.sendToPrint(
      documentTitle: documentTitle,
      pdfBytes: bytes,
      summaryText: summaryText,
      target: selectedTarget,
    );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(res.message)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (compact) {
      return OutlinedButton.icon(
        onPressed: () => _openPrintOptions(context),
        icon: const Icon(Icons.print_rounded, size: 15, color: NexusTheme.neonCyan),
        label: const Text('Enviar para impressão', style: TextStyle(fontSize: 11.5)),
      );
    }
    return ElevatedButton.icon(
      onPressed: () => _openPrintOptions(context),
      icon: const Icon(Icons.print_rounded, size: 16),
      label: const Text('Enviar para impressão'),
    );
  }
}

/// Modal Completo de Gestão de Hardware, Diagnóstico Voz/Texto/Ambos, Cadastro Personalizado e Fila Remota
class NexusHardwareManagerSheet extends StatefulWidget {
  const NexusHardwareManagerSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: NexusTheme.bgDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (_) => const SizedBox(
        height: 620,
        child: NexusHardwareManagerSheet(),
      ),
    );
  }

  @override
  State<NexusHardwareManagerSheet> createState() => _NexusHardwareManagerSheetState();
}

class _NexusHardwareManagerSheetState extends State<NexusHardwareManagerSheet> {
  int _tab = 0;
  HardwareCategory _filterCat = HardwareCategory.printer;
  HardwareDiagnosticIssue? _lastDiag;

  final _brandCtrl = TextEditingController();
  final _modelCtrl = TextEditingController();
  final _portCtrl = TextEditingController(text: 'USB');
  final _protoCtrl = TextEditingController(text: 'ESCPOS');
  final _ipCtrl = TextEditingController();
  final _driverCtrl = TextEditingController();
  final _barcodeCtrl = TextEditingController();
  Map<String, dynamic>? _parsedBarcode;

  @override
  void initState() {
    super.initState();
    NexusInteligenceHardwaresService.instance.init();
    NexusInteligenceHardwaresService.instance.refreshRemoteQueue();
  }

  @override
  void dispose() {
    _brandCtrl.dispose();
    _modelCtrl.dispose();
    _portCtrl.dispose();
    _protoCtrl.dispose();
    _ipCtrl.dispose();
    _driverCtrl.dispose();
    _barcodeCtrl.dispose();
    super.dispose();
  }

  Future<void> _configureEndpointDialog(
    NexusInteligenceHardwaresService svc,
    HardwareDeviceProfile dev,
  ) async {
    final ctrl = TextEditingController(text: svc.effectiveEndpointFor(dev));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: NexusTheme.slate950,
        title: Text(
          'Endereço Rede / Bluetooth · ${dev.displayName}',
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
        ),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
            labelText: 'IP:Porta ou MAC (ex: 192.168.1.50:9100)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Salvar Endereço'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await svc.updateDeviceEndpoint(dev.id, ctrl.text);
    }
    ctrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: NexusInteligenceHardwaresService.instance,
      builder: (context, _) {
        final svc = NexusInteligenceHardwaresService.instance;
        final filtered = svc.allDevices.where((d) => d.category == _filterCat).toList();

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
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Row(
                children: [
                  const Icon(Icons.memory_rounded, color: NexusTheme.neonCyan),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Central de Hardware, Impressão & Periféricos',
                      style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            if (svc.lastStatusMessage != null && svc.lastStatusMessage!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: NexusTheme.neonCardDecoration(active: false),
                  child: Text(
                    svc.lastStatusMessage!,
                    style: const TextStyle(fontSize: 11, color: NexusTheme.neonCyan),
                  ),
                ),
              ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 0, label: Text('Equipamentos')),
                  ButtonSegment(value: 1, label: Text('Diagnóstico')),
                  ButtonSegment(value: 2, label: Text('Adicionar')),
                  ButtonSegment(value: 3, label: Text('Fila Remota')),
                  ButtonSegment(value: 4, label: Text('Leitor Fiscal')),
                ],
                selected: {_tab},
                onSelectionChanged: (s) => setState(() => _tab = s.first),
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                children: [
                  if (_tab == 0) ...[
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: HardwareCategory.values.map((cat) {
                          final sel = _filterCat == cat;
                          return Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(cat.label.split(' ').first),
                              selected: sel,
                              onSelected: (_) => setState(() => _filterCat = cat),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    ...filtered.map((dev) {
                      final active = svc.selectedPrinterId == dev.id;
                      final endpoint = svc.effectiveEndpointFor(dev);
                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(12),
                        decoration: NexusTheme.neonCardDecoration(active: active),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(dev.category.icon, color: NexusTheme.neonCyan, size: 18),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    dev.displayName,
                                    style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13.5),
                                  ),
                                ),
                                if (dev.isCustom)
                                  const NexusPillBadge(text: 'CUSTOM', color: NexusTheme.neonViolet),
                                const SizedBox(width: 6),
                                NexusPillBadge(
                                  text: dev.protocol,
                                  color: active ? NexusTheme.neonEmerald : NexusTheme.slate400,
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Portas: ${dev.ports.join(', ')}${endpoint.isNotEmpty ? ' · Endereço: $endpoint' : ''}',
                              style: const TextStyle(fontSize: 11, color: NexusTheme.slate300),
                            ),
                            if (dev.notes.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(dev.notes, style: const TextStyle(fontSize: 11, color: NexusTheme.slate400)),
                            ],
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                if (dev.category == HardwareCategory.printer)
                                  ElevatedButton(
                                    onPressed: () => svc.selectActivePrinter(dev),
                                    child: Text(active ? 'ATIVA' : 'DEFINIR PADRÃO'),
                                  ),
                                OutlinedButton.icon(
                                  onPressed: () => _configureEndpointDialog(svc, dev),
                                  icon: const Icon(Icons.lan_rounded, size: 14),
                                  label: const Text('Configurar IP/Porta'),
                                ),
                                if (endpoint.contains('.'))
                                  OutlinedButton.icon(
                                    onPressed: () async {
                                      final test = await svc.testTcpConnection(dev);
                                      if (!context.mounted) return;
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(content: Text(test.message)),
                                      );
                                    },
                                    icon: const Icon(Icons.network_check_rounded, size: 14),
                                    label: const Text('Testar TCP'),
                                  ),
                                if (dev.category == HardwareCategory.printer)
                                  OutlinedButton.icon(
                                    onPressed: () async {
                                      final res = await svc.printTestPage(dev);
                                      if (!context.mounted) return;
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(content: Text(res.message)),
                                      );
                                    },
                                    icon: const Icon(Icons.print_outlined, size: 14),
                                    label: const Text('Imprimir Teste'),
                                  ),
                                OutlinedButton(
                                  onPressed: () async {
                                    final diag = await svc.runBehavioralDiagnostic(
                                      device: dev,
                                      symptomKey: dev.category == HardwareCategory.scale
                                          ? 'scale_port'
                                          : (dev.category == HardwareCategory.posPinpad
                                              ? 'pinpad_tef'
                                              : 'offline'),
                                    );
                                    if (!mounted) return;
                                    setState(() {
                                      _lastDiag = diag;
                                      _tab = 1;
                                    });
                                  },
                                  child: const Text('Diagnosticar'),
                                ),
                                if (dev.isCustom)
                                  TextButton.icon(
                                    onPressed: () => svc.removeCustomHardware(dev.id),
                                    icon: const Icon(Icons.delete_outline_rounded, size: 15, color: NexusTheme.neonRose),
                                    label: const Text('Excluir', style: TextStyle(color: NexusTheme.neonRose)),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      );
                    }),
                  ] else if (_tab == 1) ...[
                    const Text(
                      'Canal de Orientação Passo a Passo:',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                    ),
                    const SizedBox(height: 8),
                    SegmentedButton<HardwareFeedbackMode>(
                      segments: HardwareFeedbackMode.values
                          .map((m) => ButtonSegment(value: m, label: Text(m.label)))
                          .toList(),
                      selected: {svc.feedbackMode},
                      onSelectionChanged: (s) => svc.setFeedbackMode(s.first),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _diagChip(svc, 'Offline / Spooler Windows', 'offline'),
                        _diagChip(svc, 'Caracteres Estranhos ESC/POS vs ZPL', 'protocol_garbage'),
                        _diagChip(svc, 'Bluetooth Android', 'bluetooth_android'),
                        _diagChip(svc, 'Balança Serial / Porta COM', 'scale_port'),
                        _diagChip(svc, 'Pinpad / TEF / POS', 'pinpad_tef'),
                      ],
                    ),
                    if (_lastDiag != null && svc.feedbackMode != HardwareFeedbackMode.voice) ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: NexusTheme.neonCardDecoration(active: true, accent: NexusTheme.amber400),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _lastDiag!.symptomTitle,
                              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13.5, color: NexusTheme.amber400),
                            ),
                            const SizedBox(height: 4),
                            Text(_lastDiag!.probableCause, style: const TextStyle(fontSize: 11.5, color: NexusTheme.slate300)),
                            const SizedBox(height: 8),
                            ..._lastDiag!.stepByStepFix.map(
                              (s) => Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Text(s, style: const TextStyle(fontSize: 12)),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (svc.feedbackMode == HardwareFeedbackMode.voice && _lastDiag != null) ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: NexusTheme.neonCardDecoration(active: true),
                        child: const Text(
                          'Orientação enviada apenas por Voz (TTS), conforme sua preferência atual.',
                          style: TextStyle(fontSize: 12, color: NexusTheme.neonCyan),
                        ),
                      ),
                    ],
                  ] else if (_tab == 2) ...[
                    DropdownButtonFormField<HardwareCategory>(
                      value: _filterCat,
                      dropdownColor: NexusTheme.bgCard,
                      decoration: const InputDecoration(labelText: 'Categoria do Equipamento'),
                      items: HardwareCategory.values
                          .map((c) => DropdownMenuItem(value: c, child: Text(c.label)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _filterCat = v);
                      },
                    ),
                    const SizedBox(height: 8),
                    TextField(controller: _brandCtrl, decoration: const InputDecoration(labelText: 'Fabricante / Marca')),
                    const SizedBox(height: 8),
                    TextField(controller: _modelCtrl, decoration: const InputDecoration(labelText: 'Modelo Exato')),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(child: TextField(controller: _portCtrl, decoration: const InputDecoration(labelText: 'Porta (USB/TCP/BT/COM)'))),
                        const SizedBox(width: 8),
                        Expanded(child: TextField(controller: _protoCtrl, decoration: const InputDecoration(labelText: 'Protocolo (ESCPOS/ZPL/IPP)'))),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(controller: _ipCtrl, decoration: const InputDecoration(labelText: 'IP na Rede (ex: 192.168.1.50:9100) ou MAC Bluetooth')),
                    const SizedBox(height: 8),
                    TextField(controller: _driverCtrl, decoration: const InputDecoration(labelText: 'URL Driver / Manual (Opcional)')),
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      onPressed: () async {
                        if (_brandCtrl.text.trim().isEmpty || _modelCtrl.text.trim().isEmpty) return;
                        await svc.addCustomHardware(
                          category: _filterCat,
                          brand: _brandCtrl.text,
                          model: _modelCtrl.text,
                          port: _portCtrl.text,
                          protocol: _protoCtrl.text,
                          ipOrMac: _ipCtrl.text,
                          driverUrl: _driverCtrl.text,
                        );
                        _brandCtrl.clear();
                        _modelCtrl.clear();
                        _ipCtrl.clear();
                        _driverCtrl.clear();
                        if (mounted) setState(() => _tab = 0);
                      },
                      icon: const Icon(Icons.add_circle_outline_rounded),
                      label: const Text('SALVAR EQUIPAMENTO NO CATÁLOGO'),
                    ),
                  ] else if (_tab == 3) ...[
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Fila Remota Multi-Filiais (PHP + RTDB + PrintNode/TCP)',
                            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
                          ),
                        ),
                        IconButton(
                          onPressed: svc.refreshRemoteQueue,
                          icon: const Icon(Icons.refresh_rounded, color: NexusTheme.neonCyan),
                        ),
                      ],
                    ),
                    if (svc.remoteQueue.isEmpty)
                      const Text(
                        'Nenhum trabalho na fila remota ainda. Use "Enviar para impressão" em qualquer PDF ou comprovante.',
                        style: TextStyle(fontSize: 12, color: NexusTheme.slate400),
                      )
                    else
                      ...svc.remoteQueue.map(
                        (job) => Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(10),
                          decoration: NexusTheme.neonCardDecoration(
                            active: job.status == 'IMPRESSO' || job.status == 'ENVIADO_TCP',
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(Icons.print_rounded, color: NexusTheme.neonEmerald, size: 18),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      job.documentTitle,
                                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                                    ),
                                  ),
                                  NexusPillBadge(
                                    text: job.status,
                                    color: job.status == 'CANCELADO'
                                        ? NexusTheme.neonRose
                                        : (job.status == 'NA_FILA'
                                            ? NexusTheme.amber400
                                            : NexusTheme.neonEmerald),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${job.hardwareName} (${job.protocol}) · ${job.copies} cópia(s) · ${job.tipoTrabalho}',
                                style: const TextStyle(fontSize: 11, color: NexusTheme.slate400),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  if (job.status != 'IMPRESSO')
                                    OutlinedButton.icon(
                                      onPressed: () => svc.updateRemoteJobStatus(
                                        jobId: job.id,
                                        status: 'IMPRESSO',
                                      ),
                                      icon: const Icon(Icons.check_rounded, size: 14),
                                      label: const Text('Marcar Impresso'),
                                    ),
                                  if (job.status != 'NA_FILA')
                                    OutlinedButton.icon(
                                      onPressed: () => svc.updateRemoteJobStatus(
                                        jobId: job.id,
                                        status: 'NA_FILA',
                                      ),
                                      icon: const Icon(Icons.replay_rounded, size: 14),
                                      label: const Text('Reenfileirar'),
                                    ),
                                  if (job.status != 'CANCELADO')
                                    TextButton.icon(
                                      onPressed: () => svc.updateRemoteJobStatus(
                                        jobId: job.id,
                                        status: 'CANCELADO',
                                      ),
                                      icon: const Icon(Icons.cancel_outlined, size: 14, color: NexusTheme.neonRose),
                                      label: const Text('Cancelar', style: TextStyle(color: NexusTheme.neonRose)),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                  ] else ...[
                    const Text(
                      'Leitor Fiscal USB HID / QR Code (NF-e 44 dígitos, DARF/DAS, Boletos)',
                      style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Bipe com o leitor físico USB/Bluetooth ou cole abaixo a chave de acesso / linha digitável para decodificação automática:',
                      style: TextStyle(fontSize: 11.5, color: NexusTheme.slate400),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _barcodeCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Código de Barras / Chave NF-e / Guia Arrecadação',
                        prefixIcon: Icon(Icons.qr_code_scanner_rounded),
                      ),
                      onSubmitted: (val) {
                        setState(() => _parsedBarcode = svc.parseScannedFiscalBarcode(val));
                      },
                    ),
                    const SizedBox(height: 10),
                    ElevatedButton.icon(
                      onPressed: () {
                        setState(() {
                          _parsedBarcode = svc.parseScannedFiscalBarcode(_barcodeCtrl.text);
                        });
                      },
                      icon: const Icon(Icons.document_scanner_rounded),
                      label: const Text('DECODIFICAR CÓDIGO FISCAL'),
                    ),
                    if (_parsedBarcode != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: NexusTheme.neonCardDecoration(active: true, accent: NexusTheme.neonEmerald),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: _parsedBarcode!.entries
                              .map(
                                (e) => Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: Text(
                                    '${e.key.toUpperCase()}: ${e.value}',
                                    style: const TextStyle(fontSize: 11.5),
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _diagChip(NexusInteligenceHardwaresService svc, String label, String key) {
    return ActionChip(
      label: Text(label, style: const TextStyle(fontSize: 11)),
      onPressed: () async {
        final diag = await svc.runBehavioralDiagnostic(
          device: svc.activePrinter,
          symptomKey: key,
        );
        if (mounted) setState(() => _lastDiag = diag);
      },
    );
  }
}
