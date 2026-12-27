import 'package:chewie/chewie.dart';
import 'package:flutter/material.dart';
import '../config/nexus_theme.dart';
import '../services/ai_tax_service.dart';
import '../services/i18n_service.dart';
import '../services/inteligence_marketing_service.dart';
import '../services/media_player_service.dart';
import '../services/tax_core_service.dart';

/// Operação Ao Vivo Nexus:
/// 1) Scanner Contínuo de Oportunidades + Triagem IA + Anúncio Real-Time por Voz (TTS) + Escudo de Áudio IA;
/// 2) Player HLS / Consultorias Ao Vivo com PiP, Heatmap de Engajamento e Clipes Verticais (Reels / Shorts).
class NexusLiveOperationScreen extends StatefulWidget {
  final void Function(String actionRoute)? onHotspotAction;

  const NexusLiveOperationScreen({
    super.key,
    this.onHotspotAction,
  });

  @override
  State<NexusLiveOperationScreen> createState() =>
      _NexusLiveOperationScreenState();
}

class _NexusLiveOperationScreenState extends State<NexusLiveOperationScreen> {
  final _streamUrlCtrl = TextEditingController();
  bool _scanningNow = false;
  int _selectedInterval = 30;
  String? _avatarPitchText;

  @override
  void initState() {
    super.initState();
    _selectedInterval = NexusAiTaxService.instance.scannerIntervalMinutes;
  }

  @override
  void dispose() {
    _streamUrlCtrl.dispose();
    super.dispose();
  }

  Future<void> _scanWithVoiceNow() async {
    setState(() => _scanningNow = true);
    try {
      await NexusAiTaxService.instance
          .runOpportunityScanNow(speakImmediately: true);
      await NexusTaxCoreService.instance.loadLocalState();
    } finally {
      if (mounted) setState(() => _scanningNow = false);
    }
  }

  Future<void> _loadVideoStream() async {
    final url = _streamUrlCtrl.text.trim();
    if (url.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Informe uma URL HTTPS válida (.m3u8 ou .mp4) da sua transmissão ao vivo.',
            ),
          ),
        );
      }
      return;
    }
    await NexusMediaPlayerService.instance.loadStreamOrVideo(
      url: url,
      title: 'Consultoria & Apresentação Tributária Ao Vivo',
      autoPlay: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        NexusAiTaxService.instance,
        NexusMediaPlayerService.instance,
        NexusTaxCoreService.instance,
        NexusI18nService.instance,
      ]),
      builder: (context, _) {
        final ai = NexusAiTaxService.instance;
        final media = NexusMediaPlayerService.instance;
        final core = NexusTaxCoreService.instance;
        final i18n = NexusI18nService.instance;
        final voice = NexusVoiceEngine.instance;
        final heatmap = ai.buildPresentationEngagementHeatmap(180);
        final clips = media.getShortClipsCatalog();

        return ListView(
          padding: const EdgeInsets.all(14),
          children: [
            // Card 1: Scanner Periódico de Oportunidades + Anúncio em Voz Real-Time
            Container(
              padding: const EdgeInsets.all(16),
              decoration: NexusTheme.neonCardDecoration(
                active: ai.scannerRunning,
                accent: ai.scannerRunning
                    ? NexusTheme.neonEmerald
                    : NexusTheme.neonCyan,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.podcasts_rounded,
                        color: ai.scannerRunning
                            ? NexusTheme.neonEmerald
                            : NexusTheme.neonCyan,
                      ),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Scanner Contínuo & Voz Real-Time',
                          style: TextStyle(
                              fontWeight: FontWeight.w900, fontSize: 15),
                        ),
                      ),
                      NexusPillBadge(
                        text: ai.scannerRunning ? 'MONITORANDO' : 'MANUAL',
                        color: ai.scannerRunning
                            ? NexusTheme.neonEmerald
                            : NexusTheme.amber400,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Monitora carteira, obrigações vencendo e oportunidades de recuperação com alerta sonoro + síntese de voz automática.',
                    style: TextStyle(fontSize: 11.5, color: NexusTheme.slate400),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Expanded(
                        child: Text('Intervalo Automático:',
                            style: TextStyle(fontSize: 12)),
                      ),
                      DropdownButton<int>(
                        value: _selectedInterval,
                        dropdownColor: NexusTheme.bgCard,
                        items: const [
                          DropdownMenuItem(value: 15, child: Text('15 min')),
                          DropdownMenuItem(value: 30, child: Text('30 min')),
                          DropdownMenuItem(value: 60, child: Text('1 hora')),
                          DropdownMenuItem(value: 360, child: Text('6 horas')),
                        ],
                        onChanged: (m) {
                          if (m == null) return;
                          setState(() => _selectedInterval = m);
                          if (ai.scannerRunning) {
                            ai.startPeriodicOpportunityScanner(
                              intervalMinutes: m,
                            );
                          }
                        },
                      ),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    activeColor: NexusTheme.neonCyan,
                    value: ai.aiAudioShieldEnabled,
                    title: const Text(
                      'Escudo de Áudio IA (Redução de Ruído)',
                      style: TextStyle(fontSize: 12.5),
                    ),
                    onChanged: ai.setAiAudioShield,
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: _scanningNow ? null : _scanWithVoiceNow,
                          icon: const Icon(Icons.campaign_rounded, size: 17),
                          label: Text(
                            _scanningNow
                                ? 'VARRENDO...'
                                : 'VARRER E ANUNCIAR',
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            if (ai.scannerRunning) {
                              ai.stopPeriodicOpportunityScanner();
                            } else {
                              ai.startPeriodicOpportunityScanner(
                                intervalMinutes: _selectedInterval,
                              );
                            }
                          },
                          icon: Icon(
                            ai.scannerRunning
                                ? Icons.pause_circle_outline_rounded
                                : Icons.play_circle_outline_rounded,
                            size: 17,
                            color: NexusTheme.neonEmerald,
                          ),
                          label: Text(
                            ai.scannerRunning ? 'Pausar Loop' : 'Ativar Loop',
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton.icon(
                        onPressed: () => voice.speak(
                          'Motor de voz Nexus Tributário calibrado e pronto para alertas ao vivo.',
                          withChime: true,
                        ),
                        icon: const Icon(Icons.volume_up_rounded,
                            size: 16, color: NexusTheme.neonCyan),
                        label: const Text('Testar Voz + Bip'),
                      ),
                      TextButton.icon(
                        onPressed: voice.stop,
                        icon: const Icon(Icons.volume_off_rounded,
                            size: 16, color: NexusTheme.slate400),
                        label: const Text('Silenciar',
                            style: TextStyle(color: NexusTheme.slate400)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Card 2: Consultorias & Apresentações Ao Vivo (HLS / Chewie / Heatmap)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: NexusTheme.neonCardDecoration(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.live_tv_rounded,
                          color: NexusTheme.neonCyan),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Consultoria & Apresentação Ao Vivo',
                          style: TextStyle(
                              fontWeight: FontWeight.w900, fontSize: 14.5),
                        ),
                      ),
                      if (media.chewieController != null)
                        IconButton(
                          tooltip: 'Modo Picture-in-Picture',
                          onPressed: media.togglePictureInPicture,
                          icon: Icon(
                            media.isPipActive
                                ? Icons.picture_in_picture_alt_rounded
                                : Icons.picture_in_picture_rounded,
                            color: NexusTheme.neonCyan,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _streamUrlCtrl,
                    style:
                        NexusTheme.monoStyle(fontSize: 11, color: Colors.white),
                    decoration: const InputDecoration(
                      labelText: 'URL Stream HLS (.m3u8) ou Vídeo MP4',
                      hintText: 'https://seu-servidor/live/stream.m3u8',
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: media.isLoading ? null : _loadVideoStream,
                      icon: const Icon(Icons.play_arrow_rounded, size: 18),
                      label: Text(
                        media.isLoading
                            ? 'CARREGANDO PLAYER...'
                            : 'ABRIR TRANSMISSÃO / VÍDEO',
                      ),
                    ),
                  ),
                  if (media.chewieController != null) ...[
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: AspectRatio(
                        aspectRatio: 16 / 9,
                        child: Chewie(controller: media.chewieController!),
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Heatmap de Engajamento (Saltar para Momento):',
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: NexusTheme.neonCyan),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: heatmap.map((h) {
                        final sec = (h['second'] as num).toInt();
                        return OutlinedButton(
                          onPressed: () => media.seekToSecond(sec),
                          child: Text(
                            '${sec}s · ${h['label']}',
                            style: const TextStyle(fontSize: 10.5),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Card 3: Clipes Verticais (Reels / Shorts Tributários) + Avatar Sintético Pitch
            Container(
              padding: const EdgeInsets.all(16),
              decoration: NexusTheme.neonCardDecoration(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Auto-Clipper & Reels Tributários (9:16)',
                          style: TextStyle(
                              fontWeight: FontWeight.w900, fontSize: 14.5),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () {
                          final oppTotal = core.opportunities.fold<double>(
                            0.0,
                            (sum, o) => sum + o.valorEstimado,
                          );
                          final sim = ai.lastSimulation;
                          final savings =
                              (sim != null && sim.economiaAnualEstimada > 0)
                                  ? sim.economiaAnualEstimada
                                  : oppTotal;
                          final regime = sim != null
                              ? sim.regimeRecomendado.replaceAll('_', ' ')
                              : (core.companies.isNotEmpty
                                  ? core.companies.first.regimeTributario
                                      .replaceAll('_', ' ')
                                  : 'Regime Tributário Otimizado');
                          final pitch = ai.generateAvatarPresentationPitch(
                            clientName: core.companies.isNotEmpty
                                ? core.companies.first.razaoSocial
                                : 'Sua Empresa',
                            estimatedSavings: savings,
                            targetRegime: regime,
                          );
                          setState(() =>
                              _avatarPitchText = pitch['script'].toString());
                          voice.speak(_avatarPitchText!);
                        },
                        icon: const Icon(Icons.smart_display_rounded,
                            size: 16, color: NexusTheme.neonEmerald),
                        label: const Text('Gerar Pitch Avatar'),
                      ),
                    ],
                  ),
                  if (_avatarPitchText != null) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      margin: const EdgeInsets.only(bottom: 10),
                      decoration: BoxDecoration(
                        color: NexusTheme.slate950,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: NexusTheme.neonEmerald),
                      ),
                      child: Text(
                        _avatarPitchText!,
                        style: const TextStyle(
                            fontSize: 11.5, color: NexusTheme.slate300),
                      ),
                    ),
                  ],
                  ...clips.map((c) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => widget.onHotspotAction
                            ?.call((c['hotspot_action'] ?? '').toString()),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: NexusTheme.slate950,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: NexusTheme.slate800),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.play_circle_fill_rounded,
                                  color: NexusTheme.neonCyan, size: 28),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      c['title'].toString(),
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 12.5),
                                    ),
                                    Text(
                                      'Duração ${c['duration']} · Toque para abrir ferramenta',
                                      style: const TextStyle(
                                          fontSize: 10.5,
                                          color: NexusTheme.slate400),
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(Icons.open_in_new_rounded,
                                  color: NexusTheme.neonCyan, size: 17),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ),

            if (core.opportunities.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(
                'Últimos Alertas Narrados (${core.opportunities.length})',
                style:
                    const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 8),
              ...core.opportunities.take(3).map(
                    (o) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: NexusTheme.neonCardDecoration(),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(o.titulo,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 12)),
                                  Text(
                                    '${o.tributoAlvo} · ${i18n.formatMoneyFromBrl(o.valorEstimado)}',
                                    style: const TextStyle(
                                        fontSize: 11,
                                        color: NexusTheme.neonEmerald),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Divulgar / Compartilhar',
                              onPressed: () {
                                NexusMultichannelMarketingSheet.show(
                                  context,
                                  initialTitle: o.titulo,
                                  initialDescription: o.resumo,
                                  initialPrice: o.valorEstimado,
                                  initialSegment:
                                      MarketingSegment.institutional,
                                  sourceOwner: 'client_user',
                                );
                              },
                              icon: const Icon(Icons.share_rounded,
                                  color: NexusTheme.neonEmerald),
                            ),
                            IconButton(
                              onPressed: () => voice.speak(
                                o.voiceScript.isNotEmpty
                                    ? o.voiceScript
                                    : o.titulo,
                                withChime: true,
                              ),
                              icon: const Icon(Icons.volume_up_rounded,
                                  color: NexusTheme.neonCyan),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
            ],
          ],
        );
      },
    );
  }
}
