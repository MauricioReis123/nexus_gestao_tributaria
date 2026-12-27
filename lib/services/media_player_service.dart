import 'package:chewie/chewie.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import '../config/nexus_theme.dart';

/// Serviço de Mídia Interativa, HLS / Consultorias Ao Vivo, PiP, Markers de Heatmap
/// e Clipes Verticais (Reels / Shorts Tributários) para Nexus.
class NexusMediaPlayerService extends ChangeNotifier {
  NexusMediaPlayerService._();
  static final NexusMediaPlayerService instance =
      NexusMediaPlayerService._();

  VideoPlayerController? _videoController;
  ChewieController? _chewieController;
  bool _isPipActive = false;
  bool _isLoading = false;
  String? _currentMediaTitle;

  ChewieController? get chewieController => _chewieController;
  VideoPlayerController? get videoController => _videoController;
  bool get isPipActive => _isPipActive;
  bool get isLoading => _isLoading;
  String? get currentMediaTitle => _currentMediaTitle;

  Future<void> loadStreamOrVideo({
    required String url,
    required String title,
    bool autoPlay = false,
  }) async {
    _isLoading = true;
    _currentMediaTitle = title;
    notifyListeners();

    await disposePlayer(notify: false);
    try {
      final vc = VideoPlayerController.networkUrl(Uri.parse(url));
      await vc.initialize();
      _videoController = vc;
      _chewieController = ChewieController(
        videoPlayerController: vc,
        autoPlay: autoPlay,
        looping: false,
        materialProgressColors: ChewieProgressColors(
          playedColor: NexusTheme.neonCyan,
          handleColor: NexusTheme.neonCyan,
          bufferedColor: NexusTheme.slate700,
          backgroundColor: NexusTheme.slate950,
        ),
      );
    } catch (e) {
      debugPrint('[NexusMediaPlayerService] Erro ao abrir stream $url: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  void togglePictureInPicture() {
    _isPipActive = !_isPipActive;
    notifyListeners();
  }

  Future<void> seekToSecond(int seconds) async {
    if (_videoController == null || !_videoController!.value.isInitialized) {
      return;
    }
    await _videoController!.seekTo(Duration(seconds: seconds));
  }

  /// Catálogo de clipes educativos & pitches interativos do Studio Tributário
  List<Map<String, dynamic>> getShortClipsCatalog() => const [
        {
          'id': 'clip_fator_r',
          'title': 'Como economizar até 40% no Simples com Fator R',
          'duration': '0:45',
          'axis': 'PLANEJAMENTO_ENQUADRAMENTO',
          'hotspot_action': 'OPEN_SCENARIO_STUDIO',
        },
        {
          'id': 'clip_monofasico',
          'title': 'Recuperação PIS/COFINS Monofásico em 60 meses',
          'duration': '0:58',
          'axis': 'REVISAO_RECUPERACAO',
          'hotspot_action': 'OPEN_RECOVERY_PIPELINE',
        },
        {
          'id': 'clip_reforma',
          'title': 'Split Payment IBS/CBS: impacto no fluxo de caixa',
          'duration': '1:10',
          'axis': 'OBRIGACOES_TRIBUTOS',
          'hotspot_action': 'OPEN_PREDICTIVE_ENGINE',
        },
      ];

  Future<void> disposePlayer({bool notify = true}) async {
    try {
      _chewieController?.dispose();
      await _videoController?.dispose();
    } catch (_) {}
    _chewieController = null;
    _videoController = null;
    if (notify) notifyListeners();
  }
}
