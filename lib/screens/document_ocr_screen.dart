import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../config/nexus_theme.dart';
import '../services/ai_tax_service.dart';
import '../services/compilance_service.dart';
import '../services/inteligence_hardwares_service.dart';
import '../services/pdf_service.dart';

/// Captura Documental Mobile + Pré-Classificação Fiscal com IA (OCR)
/// Suporta Câmera/Galeria (`image_picker`) e Arquivos XML/PDF (`file_picker`),
/// aplicando obrigatoriamente a Ressalva Legal Contábil e controle de cotas Free vs Pro/Dono.
class NexusDocumentOcrScreen extends StatefulWidget {
  const NexusDocumentOcrScreen({super.key});

  @override
  State<NexusDocumentOcrScreen> createState() => _NexusDocumentOcrScreenState();
}

class _NexusDocumentOcrScreenState extends State<NexusDocumentOcrScreen> {
  final ImagePicker _imagePicker = ImagePicker();
  final _textCtrl = TextEditingController();

  String _selectedCategory = 'NOTA_FISCAL';
  String _selectedFileName = 'comprovante_fiscal.pdf';
  int _selectedFileBytes = 0;
  Uint8List? _selectedRawBytes;
  bool _analyzing = false;
  Map<String, dynamic>? _ocrResult;

  static const List<String> _categories = [
    'NOTA_FISCAL',
    'GUIA_DARF_DAS',
    'SPED_EFD',
    'CERTIDAO_CND',
    'PROCURACAO_TERMO',
  ];

  @override
  void dispose() {
    _textCtrl.dispose();
    super.dispose();
  }

  Future<void> _capturePhoto(ImageSource source) async {
    try {
      final picked = await _imagePicker.pickImage(
        source: source,
        imageQuality: 85,
      );
      if (picked == null || !mounted) return;
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      setState(() {
        _selectedFileName = picked.name;
        _selectedFileBytes = bytes.length;
        _selectedRawBytes = bytes;
        if (_textCtrl.text.trim().isEmpty) {
          _textCtrl.text =
              'Documento fiscal capturado via câmera/galeria (${picked.name}, ${(bytes.length / 1024).toStringAsFixed(1)} KB).';
        }
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Falha ao capturar imagem: $e')),
      );
    }
  }

  Future<void> _pickFile() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['pdf', 'xml', 'txt', 'csv', 'jpg', 'png'],
        withData: true,
      );
      if (result == null || result.files.isEmpty || !mounted) return;
      final file = result.files.first;
      String extractedPreview = '';
      if (file.bytes != null) {
        if (file.extension?.toLowerCase() == 'pdf') {
          final parsed =
              NexusPdfService.instance.extractTextAndFiscalFields(file.bytes!);
          if (parsed['valid_pdf'] != true) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                    'Arquivo rejeitado: PDF sem assinatura binária %PDF- válida.'),
              ),
            );
            return;
          }
          extractedPreview = (parsed['extracted_text'] ?? '').toString();
        } else if (file.extension?.toLowerCase() == 'xml' ||
            file.extension?.toLowerCase() == 'txt' ||
            file.extension?.toLowerCase() == 'csv') {
          extractedPreview =
              String.fromCharCodes(file.bytes!.take(2400)).trim();
        }
      }
      setState(() {
        _selectedFileName = file.name;
        _selectedFileBytes = file.size;
        _selectedRawBytes = file.bytes;
        if (extractedPreview.isNotEmpty) {
          _textCtrl.text = extractedPreview;
        } else if (_textCtrl.text.trim().isEmpty) {
          _textCtrl.text =
              'Arquivo anexo: ${file.name} (${(file.size / 1024).toStringAsFixed(1)} KB).';
        }
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erro ao selecionar arquivo: $e')),
      );
    }
  }

  Future<Uint8List> _buildActivePdfBytes() async {
    if (_selectedRawBytes != null &&
        NexusPdfService.instance.validatePdfBytes(_selectedRawBytes!)) {
      return _selectedRawBytes!;
    }
    if (_selectedRawBytes != null &&
        (_selectedFileName.toLowerCase().endsWith('.jpg') ||
            _selectedFileName.toLowerCase().endsWith('.png') ||
            _selectedFileName.toLowerCase().endsWith('.jpeg'))) {
      return NexusPdfService.instance.generateMultiPhotoSurveyPdf(
        title: 'Dossiê $_selectedFileName',
        photos: [(caption: _selectedFileName, imageBytes: _selectedRawBytes!)],
      );
    }
    return NexusPdfService.instance.addWatermarkStampPdf(
      documentTitle: _selectedFileName,
      stampText: _selectedCategory,
      summaryContent: _textCtrl.text.trim().isEmpty
          ? 'Documento fiscal protocolado no Nexus Tributário.'
          : _textCtrl.text.trim(),
    );
  }

  Future<void> _runAiOcrClassification() async {
    if (_textCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Capture uma imagem, selecione um arquivo ou cole a chave/texto da guia/nota.'),
        ),
      );
      return;
    }
    setState(() {
      _analyzing = true;
      _ocrResult = null;
    });
    try {
      final res = await NexusAiTaxService.instance.analyzeFiscalDocument(
        fileName: _selectedFileName,
        category: _selectedCategory,
        extractedText: _textCtrl.text.trim(),
      );
      if (!mounted) return;
      setState(() => _ocrResult = res);
    } finally {
      if (mounted) setState(() => _analyzing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: NexusTheme.bgDark,
      appBar: AppBar(
        title: const Text(
          'Captura Documental & OCR IA',
          style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          // Banner Obrigatório de Ressalva Contábil IA
          Container(
            padding: const EdgeInsets.all(12),
            decoration: NexusTheme.neonCardDecoration(
              active: true,
              accent: NexusTheme.amber400,
            ),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline_rounded,
                    color: NexusTheme.amber400, size: 19),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    NexusComplianceService.mandatoryFiscalAiDisclaimer,
                    style: TextStyle(
                      fontSize: 11,
                      color: NexusTheme.slate300,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Controles de Captura Mobile (Câmera / Galeria / XML-PDF)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: NexusTheme.neonCardDecoration(active: true),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Capturar Comprovante, Nota Fiscal ou XML/SPED',
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => _capturePhoto(ImageSource.camera),
                      icon: const Icon(Icons.camera_alt_rounded,
                          size: 16, color: NexusTheme.neonCyan),
                      label: const Text('Câmera'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _capturePhoto(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library_rounded,
                          size: 16, color: NexusTheme.neonCyan),
                      label: const Text('Galeria'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _pickFile,
                      icon: const Icon(Icons.upload_file_rounded,
                          size: 16, color: NexusTheme.neonEmerald),
                      label: const Text('PDF / XML'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  'Arquivo ativo: $_selectedFileName${_selectedFileBytes > 0 ? ' (${(_selectedFileBytes / 1024).toStringAsFixed(1)} KB)' : ''}',
                  style: NexusTheme.monoStyle(
                    fontSize: 11,
                    color: NexusTheme.neonCyan,
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: _selectedCategory,
                  dropdownColor: NexusTheme.bgCard,
                  decoration: const InputDecoration(
                    labelText: 'Categoria Documental',
                  ),
                  items: _categories
                      .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _selectedCategory = v);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _textCtrl,
                  maxLines: 5,
                  style: const TextStyle(color: Colors.white, fontSize: 12.5),
                  decoration: const InputDecoration(
                    labelText: 'Conteúdo OCR / Chave NF-e / Código de Barras',
                    hintText:
                        'Cole texto extraído, linha digitável DARF/DAS ou conteúdo XML para classificação IA...',
                    hintStyle:
                        TextStyle(color: NexusTheme.slate500, fontSize: 11.5),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: ElevatedButton.icon(
                    onPressed: _analyzing ? null : _runAiOcrClassification,
                    icon: _analyzing
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Color(0xFF05080F),
                            ),
                          )
                        : const Icon(Icons.auto_awesome_rounded, size: 17),
                    label: Text(
                      _analyzing
                          ? 'CLASSIFICANDO COM IA...'
                          : 'ANALISAR E PRÉ-CLASSIFICAR',
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () async {
                        final bytes = await _buildActivePdfBytes();
                        if (!mounted) return;
                        await NexusPdfService.instance.openPdfPreviewModal(
                          context,
                          title: _selectedFileName,
                          pdfBytes: bytes,
                          category: _selectedCategory,
                        );
                      },
                      icon: const Icon(Icons.picture_as_pdf_rounded,
                          size: 16, color: NexusTheme.neonCyan),
                      label: const Text('Visualizar / Cofre PDF'),
                    ),
                    NexusSendToPrintButton(
                      documentTitle: _selectedFileName,
                      pdfBuilder: _buildActivePdfBytes,
                      summaryText: _textCtrl.text.trim(),
                      compact: true,
                    ),
                    OutlinedButton.icon(
                      onPressed: () {
                        final parsed = NexusInteligenceHardwaresService.instance
                            .parseScannedFiscalBarcode(_textCtrl.text);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                                'Leitura Barcode/NF-e: ${parsed['tipo']} ${parsed['chave'] ?? parsed['codigo_barras'] ?? ''}'),
                          ),
                        );
                      },
                      icon: const Icon(Icons.qr_code_scanner_rounded,
                          size: 16, color: NexusTheme.neonEmerald),
                      label: const Text('Validar Chave/Código'),
                    ),
                  ],
                ),
              ],
            ),
          ),

          if (_ocrResult != null) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: NexusTheme.neonCardDecoration(
                active: true,
                accent: _ocrResult!['sucesso'] == true
                    ? NexusTheme.neonEmerald
                    : NexusTheme.neonRose,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _ocrResult!['sucesso'] == true
                        ? 'Resultado da Pré-Classificação IA'
                        : 'Cota / Validação',
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 14.5,
                      color: _ocrResult!['sucesso'] == true
                          ? NexusTheme.neonEmerald
                          : NexusTheme.neonRose,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    (_ocrResult!['analise_ia'] ??
                            _ocrResult!['message'] ??
                            '')
                        .toString(),
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: Colors.white,
                      height: 1.45,
                    ),
                  ),
                  if ((_ocrResult!['hash_sha256'] ?? '')
                      .toString()
                      .isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      'SHA-256 Cofre: ${_ocrResult!['hash_sha256']}',
                      style: NexusTheme.monoStyle(
                        fontSize: 10,
                        color: NexusTheme.neonCyan,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
