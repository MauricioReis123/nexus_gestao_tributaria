import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import '../config/nexus_contracts.dart';
import '../config/nexus_theme.dart';
import '../models/nexus_models.dart';
import 'backends_service.dart';
import 'compilance_service.dart';
import 'inteligence_hardwares_service.dart';

/// Serviço Completo de PDF Profissional do Nexus Tributário (`package:pdf` + `package:printing` + `share_plus`):
/// - Geração multi-páginas de Relatórios Fiscais, Recibos Pix/Split, Contratos ICP-Brasil e Dossiês Multi-Fotos
/// - Validação segura (%PDF- magic header) + Upload/Listagem no Cofre PHP
/// - Visualizador PDF interativo, Carimbo/Marca d'água, Mesclagem/Extração de texto & chaves fiscais (CNPJ/CPF/NF-e)
/// - Ponte direta "Enviar para impressão" e compartilhamento nativo "Compartilhar com..." (Android/iOS/Windows)
class NexusPdfService extends ChangeNotifier {
  NexusPdfService._();
  static final NexusPdfService instance = NexusPdfService._();

  final List<Map<String, dynamic>> _serverVaultDocs = [];
  List<Map<String, dynamic>> get serverVaultDocs => List.unmodifiable(_serverVaultDocs);

  /// Validação estrita do cabeçalho binário `%PDF-` e limite de tamanho (15 MB)
  bool validatePdfBytes(Uint8List bytes) {
    if (bytes.length < 16 || bytes.length > 15 * 1024 * 1024) return false;
    final header = String.fromCharCodes(bytes.sublist(0, 5));
    return header == '%PDF-';
  }

  /// 1. Gera PDF Executivo Completo de Cenário Tributário + Score Preditivo
  Future<Uint8List> generateTaxScenarioReportPdf({
    required TaxScenarioSimulation simulation,
    PredictiveTaxRiskResult? predictive,
    String? watermarkText,
  }) async {
    final doc = pw.Document(
      title: 'Relatório Tributário Nexus - ${simulation.nomeCenario}',
      author: 'Nexus - Gestão Tributária Automática',
    );

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        header: (ctx) => _buildHeader(
          'RELATÓRIO EXECUTIVO DE PLANEJAMENTO TRIBUTÁRIO',
          'Cenário: ${simulation.nomeCenario} · Pág. ${ctx.pageNumber}/${ctx.pagesCount}',
        ),
        footer: (ctx) => _buildFooter(),
        build: (ctx) => [
          if (watermarkText != null && watermarkText.trim().isNotEmpty)
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              margin: const pw.EdgeInsets.only(bottom: 10),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.red700),
                color: PdfColors.red50,
              ),
              child: pw.Text(
                'SELO / MARCA: ${watermarkText.toUpperCase()}',
                style: pw.TextStyle(
                  fontSize: 9,
                  fontWeight: pw.FontWeight.bold,
                  color: PdfColors.red800,
                ),
              ),
            ),
          pw.Container(
            padding: const pw.EdgeInsets.all(14),
            decoration: pw.BoxDecoration(
              color: PdfColors.grey100,
              borderRadius: pw.BorderRadius.circular(6),
              border: pw.Border.all(color: PdfColors.teal700),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        'Regime Recomendado: ${simulation.regimeRecomendado}',
                        style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold, color: PdfColors.teal900),
                      ),
                      pw.SizedBox(height: 4),
                      pw.Text('Economia Anual Estimada: R\$ ${simulation.economiaAnualEstimada.toStringAsFixed(2)}'),
                      pw.Text('Alíquota Efetiva: ${simulation.aliquotaEfetivaPct.toStringAsFixed(2)}% · Fator R: ${simulation.fatorRPercentual.toStringAsFixed(1)}%'),
                    ],
                  ),
                ),
                pw.BarcodeWidget(
                  barcode: pw.Barcode.qrCode(),
                  data: 'NEXUS-TAX|${simulation.nomeCenario}|${simulation.regimeRecomendado}|${simulation.economiaAnualEstimada.toStringAsFixed(2)}',
                  width: 58,
                  height: 58,
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 16),
          pw.Text('Comparativo Carga Tributária Anual por Regime', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            headers: ['Regime / Cenário', 'Carga Anual Projetada (R\$)', 'Status'],
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.blueGrey900),
            cellPadding: const pw.EdgeInsets.all(6),
            data: simulation.comparativo.entries.map((e) {
              final best = e.key == simulation.regimeRecomendado;
              return [
                e.key.replaceAll('_', ' '),
                'R\$ ${e.value.toStringAsFixed(2)}',
                best ? 'OTIMIZADO' : 'Alternativa',
              ];
            }).toList(),
          ),
          if (predictive != null) ...[
            pw.SizedBox(height: 16),
            pw.Text('Motor Preditivo de Risco Fiscal & Inadimplência', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 6),
            pw.Bullet(text: 'Score Risco de Malha: ${predictive.riscoMalhaScore.toStringAsFixed(1)}%'),
            pw.Bullet(text: 'Propensão à Regularização: ${predictive.propensaoRegularizacao.toStringAsFixed(1)}%'),
            pw.Bullet(text: 'Liquidez de Créditos: ${predictive.liquidezCreditos.toStringAsFixed(1)}%'),
            pw.Bullet(text: 'Risco Inadimplência: ${predictive.riscoInadimplencia.toStringAsFixed(1)}%'),
            pw.SizedBox(height: 4),
            pw.Text(predictive.diagnostico, style: const pw.TextStyle(fontSize: 10)),
            ...predictive.acoesRecomendadas.map((a) => pw.Bullet(text: a, style: const pw.TextStyle(fontSize: 9.5))),
          ],
          pw.SizedBox(height: 14),
          pw.Text(
            NexusComplianceService.mandatoryFiscalAiDisclaimer,
            style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700),
          ),
        ],
      ),
    );
    return doc.save();
  }

  /// 2. Gera Recibo Oficial de Cobrança Pix / Guia / Honorários com QR Code
  Future<Uint8List> generateBillingReceiptPdf({
    required String reference,
    required String description,
    required double originalAmount,
    required double finalAmount,
    double fine = 0,
    double interest = 0,
    double selic = 0,
    String pixCopiaCola = '',
    double splitOfficePct = 85,
    double splitPartnerPct = 15,
  }) async {
    final doc = pw.Document(title: 'Recibo Nexus - $reference');
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            _buildHeader('RECIBO / DEMONSTRATIVO DE COBRANÇA PIX & SPLIT', 'Ref.: $reference'),
            pw.SizedBox(height: 14),
            pw.Text('Descrição: $description', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 10),
            pw.TableHelper.fromTextArray(
              headers: ['Componente', 'Valor'],
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white),
              headerDecoration: const pw.BoxDecoration(color: PdfColors.teal800),
              data: [
                ['Valor Original', 'R\$ ${originalAmount.toStringAsFixed(2)}'],
                ['Multa Moratória', 'R\$ ${fine.toStringAsFixed(2)}'],
                ['Juros Legais', 'R\$ ${interest.toStringAsFixed(2)}'],
                ['Correção SELIC', 'R\$ ${selic.toStringAsFixed(2)}'],
                ['TOTAL LIQUIDADO / A PAGAR', 'R\$ ${finalAmount.toStringAsFixed(2)}'],
                ['Rateio Split (Escritório / Parceiro)', '${splitOfficePct.toStringAsFixed(0)}% / ${splitPartnerPct.toStringAsFixed(0)}%'],
              ],
            ),
            if (pixCopiaCola.isNotEmpty) ...[
              pw.SizedBox(height: 18),
              pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.BarcodeWidget(
                    barcode: pw.Barcode.qrCode(),
                    data: pixCopiaCola,
                    width: 110,
                    height: 110,
                  ),
                  pw.SizedBox(width: 14),
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text('Pix EMV Copia e Cola:', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10)),
                        pw.SizedBox(height: 4),
                        pw.Text(pixCopiaCola, style: const pw.TextStyle(fontSize: 8.5)),
                      ],
                    ),
                  ),
                ],
              ),
            ],
            pw.Spacer(),
            _buildFooter(),
          ],
        ),
      ),
    );
    return doc.save();
  }

  /// 3. Gera PDF Certificado de Contrato / Procuração / Termo Assinado Eletronicamente
  Future<Uint8List> generateContractPdf({
    required String title,
    required String signerName,
    required String signerDoc,
    required String legalStandard,
    required String auditHash,
    double feeValue = 0,
    double successPct = 20,
  }) async {
    final doc = pw.Document(title: title);
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(30),
        header: (_) => _buildHeader('INSTRUMENTO ELETRÔNICO DE CONTRATO & PROCURAÇÃO', legalStandard),
        footer: (_) => _buildFooter(),
        build: (_) => [
          pw.Text(title, style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 10),
          pw.Paragraph(
            text: 'Pelo presente instrumento eletrônico, o(a) OUTORGANTE $signerName, inscrito(a) no documento $signerDoc, '
                'autoriza a execução automatizada de diagnóstico tributário, planejamento fiscal, retificações preventivas '
                'e pedidos eletrônicos de restituição/compensação (PER/DCOMP), sob trilha de auditoria padrão $legalStandard.',
          ),
          pw.SizedBox(height: 8),
          pw.Bullet(text: 'Honorários Fixos: R\$ ${feeValue.toStringAsFixed(2)}'),
          pw.Bullet(text: 'Êxito sobre Créditos Recuperados / Economia: ${successPct.toStringAsFixed(1)}%'),
          pw.Bullet(text: 'Regime de Privacidade Ativo: ${NexusComplianceService.instance.activePrivacyRegime}'),
          pw.SizedBox(height: 14),
          pw.Container(
            padding: const pw.EdgeInsets.all(12),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.green800),
              color: PdfColors.green50,
            ),
            child: pw.Row(
              children: [
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text('CERTIFICADO DE ASSINATURA ELETRÔNICA', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.green900)),
                      pw.SizedBox(height: 4),
                      pw.Text('Assinante: $signerName ($signerDoc)', style: const pw.TextStyle(fontSize: 10)),
                      pw.Text('Hash SHA-256: $auditHash', style: const pw.TextStyle(fontSize: 8.5)),
                      pw.Text('Emitido em: ${DateTime.now().toIso8601String()}', style: const pw.TextStyle(fontSize: 8.5)),
                    ],
                  ),
                ),
                pw.BarcodeWidget(
                  barcode: pw.Barcode.qrCode(),
                  data: 'SIGN|$legalStandard|$signerDoc|$auditHash',
                  width: 64,
                  height: 64,
                ),
              ],
            ),
          ),
        ],
      ),
    );
    return doc.save();
  }

  /// 4. Gera Dossiê Fotográfico Multi-Imagens (Grid 2x2 por página) para comprovantes e vistorias fiscais
  Future<Uint8List> generateMultiPhotoSurveyPdf({
    required String title,
    required List<({String caption, Uint8List imageBytes})> photos,
    String? watermarkText,
  }) async {
    final doc = pw.Document(title: title);
    final chunks = <List<({String caption, Uint8List imageBytes})>>[];
    for (int i = 0; i < photos.length; i += 4) {
      chunks.add(photos.sublist(i, (i + 4 > photos.length) ? photos.length : i + 4));
    }
    if (chunks.isEmpty) {
      chunks.add([]);
    }

    for (final group in chunks) {
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(24),
          build: (_) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              _buildHeader(title, watermarkText ?? 'Evidências Documentais Nexus'),
              pw.SizedBox(height: 10),
              if (group.isEmpty)
                pw.Text('Nenhuma foto anexada a este dossiê.')
              else
                pw.Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: group.map((item) {
                    return pw.Container(
                      width: 250,
                      padding: const pw.EdgeInsets.all(6),
                      decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey400)),
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Image(pw.MemoryImage(item.imageBytes), height: 220, fit: pw.BoxFit.contain),
                          pw.SizedBox(height: 4),
                          pw.Text(item.caption, style: const pw.TextStyle(fontSize: 9)),
                        ],
                      ),
                    );
                  }).toList(),
                ),
              pw.Spacer(),
              _buildFooter(),
            ],
          ),
        ),
      );
    }
    return doc.save();
  }

  /// 5. Extrator de texto e identificadores fiscais (CNPJ, CPF, Chave NF-e 44 dígitos, Valores R$) de bytes PDF
  Map<String, dynamic> extractTextAndFiscalFields(Uint8List pdfBytes) {
    final rawLatin = latin1.decode(pdfBytes, allowInvalid: true);
    final textChunks = <String>[];
    for (final m in RegExp(r'\(([^\(\)\\]{3,160})\)').allMatches(rawLatin)) {
      final token = m.group(1)?.trim() ?? '';
      if (token.isNotEmpty && RegExp(r'[a-zA-Z0-9À-ú]').hasMatch(token)) {
        textChunks.add(token);
      }
    }
    final extracted = textChunks.join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    final cnpjs = RegExp(r'\d{2}\.\d{3}\.\d{3}/\d{4}-\d{2}|\b\d{14}\b')
        .allMatches(extracted)
        .map((m) => m.group(0)!)
        .toSet()
        .toList();
    final cpfs = RegExp(r'\d{3}\.\d{3}\.\d{3}-\d{2}')
        .allMatches(extracted)
        .map((m) => m.group(0)!)
        .toSet()
        .toList();
    final nfeKeys = RegExp(r'\b\d{44}\b')
        .allMatches(extracted)
        .map((m) => m.group(0)!)
        .toSet()
        .toList();
    final values = RegExp(r'R\$\s?\d+(?:[\.,]\d{3})*(?:[\.,]\d{2})?')
        .allMatches(extracted)
        .map((m) => m.group(0)!)
        .toSet()
        .toList();

    return {
      'valid_pdf': validatePdfBytes(pdfBytes),
      'size_bytes': pdfBytes.length,
      'extracted_text': extracted.isEmpty
          ? 'PDF rasterizado/comprimido (%PDF- válido, ${pdfBytes.length} bytes). Use pré-classificação OCR no servidor PHP.'
          : extracted,
      'cnpjs': cnpjs,
      'cpfs': cpfs,
      'chaves_nfe': nfeKeys,
      'valores': values,
    };
  }

  /// 6. Carimbo / Marca d'água em relatório sumarizado + Mesclagem/Split lógico seguro
  Future<Uint8List> addWatermarkStampPdf({
    required String documentTitle,
    required String stampText,
    required String summaryContent,
  }) async {
    final doc = pw.Document(title: '$documentTitle ($stampText)');
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (_) => pw.Stack(
          children: [
            pw.Center(
              child: pw.Transform.rotate(
                angle: -0.5,
                child: pw.Text(
                  stampText.toUpperCase(),
                  style: pw.TextStyle(
                    fontSize: 44,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.grey300,
                  ),
                ),
              ),
            ),
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                _buildHeader(documentTitle, 'Documento Carimbado · $stampText'),
                pw.SizedBox(height: 16),
                pw.Text(summaryContent, style: const pw.TextStyle(fontSize: 11)),
                pw.Spacer(),
                _buildFooter(),
              ],
            ),
          ],
        ),
      ),
    );
    return doc.save();
  }

  /// 7. Upload seguro validado (%PDF-) para o cofre no backend PHP
  Future<Map<String, dynamic>> uploadPdfToBackend({
    required Uint8List pdfBytes,
    required String fileName,
    String category = 'DOCUMENTO_PDF',
    int empresaId = 1,
    String extractedText = '',
  }) async {
    if (!validatePdfBytes(pdfBytes)) {
      return {
        'sucesso': false,
        'message': 'Arquivo PDF inválido (cabeçalho %PDF- obrigatório ou tamanho superior a 15MB).',
      };
    }

    final res = await NexusBackendsService.instance.executar(
      targetMethod: NexusBackendMethods.documentoPdfUpload,
      arguments: {
        'empresa_id': empresaId,
        'categoria': category,
        'nome_arquivo': fileName,
        'pdf_base64': base64Encode(pdfBytes),
        'texto_extraido': extractedText,
      },
      queueIfOffline: true,
    );
    final inner = res['data'] is Map
        ? Map<String, dynamic>.from(res['data'] as Map)
        : res;
    if (res['sucesso'] == true) {
      await listServerPdfs(empresaId: empresaId);
    }
    return {...res, ...inner};
  }

  Future<List<Map<String, dynamic>>> listServerPdfs({int empresaId = 0}) async {
    final res = await NexusBackendsService.instance.executar(
      targetMethod: NexusBackendMethods.documentoPdfListar,
      arguments: {'empresa_id': empresaId},
    );
    final inner = res['data'] is Map
        ? Map<String, dynamic>.from(res['data'] as Map)
        : res;
    if (inner['documentos'] is List) {
      _serverVaultDocs
        ..clear()
        ..addAll((inner['documentos'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e)));
      notifyListeners();
    }
    return serverVaultDocs;
  }

  /// 8. Compartilhamento Nativo do SO ("Compartilhar com...") para Mobile & Windows
  Future<void> sharePdfFileNative(
    Uint8List pdfBytes,
    String fileName, {
    String? subject,
    String? text,
  }) async {
    final cleanName = fileName.endsWith('.pdf') ? fileName : '$fileName.pdf';
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$cleanName');
    await file.writeAsBytes(pdfBytes, flush: true);
    await Share.shareXFiles(
      [XFile(file.path, mimeType: 'application/pdf')],
      subject: subject ?? cleanName,
      text: text ?? 'Documento gerado pelo Nexus Gestão Tributária.',
    );
  }

  Future<void> shareTextNative(String text, {String? subject}) async {
    await Share.share(text, subject: subject);
  }

  /// 9. Visualizador PDF Interativo + "Enviar para impressão" + "Compartilhar com..." + Upload PHP + Extrator
  Future<void> openPdfPreviewModal(
    BuildContext context, {
    required String title,
    required Uint8List pdfBytes,
    String category = 'RELATORIO_FISCAL',
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: NexusTheme.bgDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _NexusPdfViewerModal(
        title: title,
        pdfBytes: pdfBytes,
        category: category,
      ),
    );
  }

  pw.Widget _buildHeader(String title, String subtitle) {
    return pw.Container(
      padding: const pw.EdgeInsets.only(bottom: 8),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: PdfColors.teal700, width: 1.5)),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text('NEXUS · GESTÃO TRIBUTÁRIA AUTOMÁTICA', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: PdfColors.teal800)),
                pw.Text(title, style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
              ],
            ),
          ),
          pw.Text(subtitle, style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700)),
        ],
      ),
    );
  }

  pw.Widget _buildFooter() {
    return pw.Container(
      padding: const pw.EdgeInsets.only(top: 6),
      decoration: const pw.BoxDecoration(
        border: pw.Border(top: pw.BorderSide(color: PdfColors.grey300)),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text('Documento processado com trilha de auditoria Nexus', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
          pw.Text(DateTime.now().toIso8601String().substring(0, 19), style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
        ],
      ),
    );
  }
}

class _NexusPdfViewerModal extends StatefulWidget {
  final String title;
  final Uint8List pdfBytes;
  final String category;

  const _NexusPdfViewerModal({
    required this.title,
    required this.pdfBytes,
    required this.category,
  });

  @override
  State<_NexusPdfViewerModal> createState() => _NexusPdfViewerModalState();
}

class _NexusPdfViewerModalState extends State<_NexusPdfViewerModal> {
  late Uint8List _activeBytes;
  String? _statusMsg;
  bool _uploading = false;

  @override
  void initState() {
    super.initState();
    _activeBytes = widget.pdfBytes;
  }

  @override
  Widget build(BuildContext context) {
    final pdfSvc = NexusPdfService.instance;
    return SizedBox(
      height: 640,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
            child: Row(
              children: [
                const Icon(Icons.picture_as_pdf_rounded, color: NexusTheme.neonCyan),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.title,
                    style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                NexusSendToPrintButton(
                  documentTitle: widget.title,
                  pdfBuilder: () async => _activeBytes,
                  compact: true,
                ),
                OutlinedButton.icon(
                  onPressed: () => pdfSvc.sharePdfFileNative(_activeBytes, widget.title),
                  icon: const Icon(Icons.share_rounded, size: 15, color: NexusTheme.neonEmerald),
                  label: const Text('Compartilhar com...', style: TextStyle(fontSize: 11.5)),
                ),
                OutlinedButton.icon(
                  onPressed: _uploading
                      ? null
                      : () async {
                          setState(() => _uploading = true);
                          final extracted = pdfSvc.extractTextAndFiscalFields(_activeBytes);
                          final res = await pdfSvc.uploadPdfToBackend(
                            pdfBytes: _activeBytes,
                            fileName: '${widget.title.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_')}.pdf',
                            category: widget.category,
                            extractedText: (extracted['extracted_text'] ?? '').toString(),
                          );
                          if (!mounted) return;
                          setState(() {
                            _uploading = false;
                            _statusMsg = (res['message'] ?? 'Enviado ao cofre PHP.').toString();
                          });
                        },
                  icon: const Icon(Icons.cloud_upload_rounded, size: 15),
                  label: Text(_uploading ? 'Enviando...' : 'Upload Cofre PHP', style: const TextStyle(fontSize: 11.5)),
                ),
                OutlinedButton.icon(
                  onPressed: () async {
                    final parsed = pdfSvc.extractTextAndFiscalFields(_activeBytes);
                    final stamped = await pdfSvc.addWatermarkStampPdf(
                      documentTitle: widget.title,
                      stampText: 'CONFERIDO NEXUS',
                      summaryContent: (parsed['extracted_text'] ?? '').toString(),
                    );
                    if (!mounted) return;
                    setState(() {
                      _activeBytes = stamped;
                      _statusMsg = 'Selo/Carimbo "CONFERIDO NEXUS" aplicado.';
                    });
                  },
                  icon: const Icon(Icons.approval_rounded, size: 15, color: NexusTheme.amber400),
                  label: const Text('Carimbar', style: TextStyle(fontSize: 11.5)),
                ),
              ],
            ),
          ),
          if (_statusMsg != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 2),
              child: Text(_statusMsg!, style: const TextStyle(fontSize: 11, color: NexusTheme.neonEmerald)),
            ),
          const SizedBox(height: 6),
          Expanded(
            child: PdfPreview(
              build: (_) async => _activeBytes,
              allowPrinting: true,
              allowSharing: true,
              canChangeOrientation: false,
              canChangePageFormat: false,
              canDebug: false,
            ),
          ),
        ],
      ),
    );
  }
}
