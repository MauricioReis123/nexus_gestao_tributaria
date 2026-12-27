import 'package:flutter/material.dart';
import '../config/nexus_theme.dart';
import '../models/music_accessibility_models.dart';
import '../services/music_accessibility_engine.dart';

/// Painel simples do usuário para preferências do motor plugável de
/// reconhecimento musical e acessibilidade (Libras + TTS + FCM + Banner).
///
/// Precedência estrita: cada checkbox só pode ser ativado quando a flag
/// correspondente estiver liberada pelo dono no painel PHP isolado ou espelho Dart.
class NexusMusicAccessibilityUserCard extends StatelessWidget {
  const NexusMusicAccessibilityUserCard({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: NexusMusicAccessibilityEngine.instance,
      builder: (context, _) {
        final engine = NexusMusicAccessibilityEngine.instance;
        final owner = engine.ownerFlags;
        final user = engine.userPreferences;
        final eff = engine.effectiveConfig;

        final activeMusic = engine.registry
            .findMusicProvider(engine.registry.activeMusicProviderId);
        final activeLibras = engine.registry
            .findLibrasProvider(engine.registry.activeLibrasProviderId);
        final activeTts = engine.registry
            .findTtsProvider(engine.registry.activeTtsProviderId);

        return Container(
          padding: const EdgeInsets.all(16),
          decoration: NexusTheme.neonCardDecoration(
            active: eff.enableMusicRecognition,
            accent: NexusTheme.neonViolet,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.music_note_rounded,
                    color: NexusTheme.neonViolet,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Reconhecimento Musical & Acessibilidade',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  NexusPillBadge(
                    text: eff.enableMusicRecognition
                        ? (engine.isServiceRunning ? 'ATIVO' : 'PRONTO')
                        : 'BLOQ. DONO',
                    color: eff.enableMusicRecognition
                        ? (engine.isServiceRunning
                            ? NexusTheme.neonEmerald
                            : NexusTheme.neonCyan)
                        : NexusTheme.slate400,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                owner.enableMusicRecognition
                    ? 'Escolha abaixo apenas os canais liberados pelo administrador.'
                    : 'Aguardando liberação das flags globais pelo dono no painel PHP isolado.',
                style: const TextStyle(
                  fontSize: 11,
                  color: NexusTheme.slate400,
                ),
              ),
              const SizedBox(height: 8),
              _buildCheckboxRow(
                title: 'Ativar motor de reconhecimento musical',
                subtitle: 'Inicia junto ao aplicativo respeitando duty-cycle.',
                ownerEnabled: owner.enableMusicRecognition,
                value: user.enableMusicRecognition,
                onChanged: (v) => engine.updateUserPreferences(
                  user.copyWith(enableMusicRecognition: v),
                ),
              ),
              _buildCheckboxRow(
                title: 'Fonte: Microfone ambiente',
                subtitle: 'Captura intermitente em ForegroundService (Android).',
                ownerEnabled:
                    owner.enableMusicRecognition && owner.sourceMicAmbient,
                value: user.sourceMicAmbient,
                onChanged: (v) => engine.updateUserPreferences(
                  user.copyWith(sourceMicAmbient: v),
                ),
              ),
              _buildCheckboxRow(
                title: 'Fonte: Áudio interno (PlaybackCapture API 29+)',
                subtitle: engine.isDrmBlocked
                    ? 'Última tentativa bloqueada por DRM/sistema; fallback ativo.'
                    : 'Opcional; apps com DRM podem bloquear captura interna.',
                ownerEnabled:
                    owner.enableMusicRecognition && owner.sourceInternalAudio,
                value: user.sourceInternalAudio,
                onChanged: (v) => engine.updateUserPreferences(
                  user.copyWith(sourceInternalAudio: v),
                ),
              ),
              const Divider(color: NexusTheme.slate800, height: 14),
              _buildCheckboxRow(
                title: 'Saída: Banner local imediato no topo',
                subtitle: 'Exibe título e artista sem depender de rede.',
                ownerEnabled:
                    owner.enableMusicRecognition && owner.outputLocalBanner,
                value: user.outputLocalBanner,
                onChanged: (v) => engine.updateUserPreferences(
                  user.copyWith(outputLocalBanner: v),
                ),
              ),
              _buildCheckboxRow(
                title: 'Saída: Notificação Push (FCM)',
                subtitle: 'Despacha alerta via backend PHP quando configurado.',
                ownerEnabled:
                    owner.enableMusicRecognition && owner.outputFcmPush,
                value: user.outputFcmPush,
                onChanged: (v) => engine.updateUserPreferences(
                  user.copyWith(outputFcmPush: v),
                ),
              ),
              _buildCheckboxRow(
                title: 'Saída: Leitura por voz (TTS)',
                subtitle:
                    'Frase padrão: "Foi reconhecida a música {título} do artista {artista}".',
                ownerEnabled: owner.enableMusicRecognition && owner.outputTts,
                value: user.outputTts,
                onChanged: (v) => engine.updateUserPreferences(
                  user.copyWith(outputTts: v),
                ),
              ),
              _buildCheckboxRow(
                title: 'Saída: Acessibilidade em Libras',
                subtitle: 'Exibe legenda, glosa e datilologia (ou VLibras).',
                ownerEnabled:
                    owner.enableMusicRecognition && owner.outputLibras,
                value: user.outputLibras,
                onChanged: (v) => engine.updateUserPreferences(
                  user.copyWith(outputLibras: v),
                ),
              ),
              _buildCheckboxRow(
                title: 'Saída: Webhook / log opcional',
                subtitle: 'Envia evento estruturado para destino configurado pelo dono.',
                ownerEnabled:
                    owner.enableMusicRecognition && owner.outputWebhookOrLog,
                value: user.outputWebhookOrLog,
                onChanged: (v) => engine.updateUserPreferences(
                  user.copyWith(outputWebhookOrLog: v),
                ),
              ),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: NexusTheme.slate950,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: NexusTheme.slate800),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Status: ${engine.lastStatusMessage}',
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: NexusTheme.neonCyan,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Provedores ativos → Música: ${activeMusic?.label ?? "-"} | '
                      'Libras: ${activeLibras?.label ?? "-"} | '
                      'TTS: ${activeTts?.label ?? "-"}',
                      style: const TextStyle(
                        fontSize: 10,
                        color: NexusTheme.slate400,
                      ),
                    ),
                    Text(
                      'Duty-cycle: ${engine.registry.listenDurationSec}s escuta / '
                      '${engine.registry.pauseDurationSec}s pausa · '
                      'Deduplicação: ${engine.registry.dedupWindowSec}s',
                      style: const TextStyle(
                        fontSize: 10,
                        color: NexusTheme.slate500,
                      ),
                    ),
                  ],
                ),
              ),
              if (engine.isDrmBlocked) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: NexusTheme.alpha(NexusTheme.amber400, 0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: NexusTheme.alpha(NexusTheme.amber400, 0.45),
                    ),
                  ),
                  child: const Text(
                    'Captura interna bloqueada por DRM ou permissão negada neste aparelho. O microfone ambiente permanece como fallback quando liberado.',
                    style: TextStyle(
                      fontSize: 10.5,
                      color: NexusTheme.amber400,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ElevatedButton.icon(
                    onPressed: !eff.enableMusicRecognition
                        ? null
                        : () async {
                            if (engine.isServiceRunning) {
                              await engine.stopNativeForegroundService();
                            } else {
                              await engine.startNativeForegroundService();
                            }
                          },
                    icon: Icon(
                      engine.isServiceRunning
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      size: 16,
                    ),
                    label: Text(
                      engine.isServiceRunning
                          ? 'Pausar Serviço'
                          : 'Iniciar Serviço',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: !eff.sourceInternalAudio
                        ? null
                        : () => engine.requestInternalAudioProjection(),
                    icon: const Icon(Icons.speaker_group_rounded, size: 16),
                    label: const Text(
                      'Autorizar Áudio Interno',
                      style: TextStyle(fontSize: 11.5),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => engine.syncPublicConfigFromPhp(),
                    icon: const Icon(Icons.sync_rounded, size: 16),
                    label: const Text(
                      'Sincronizar Flags',
                      style: TextStyle(fontSize: 11.5),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCheckboxRow({
    required String title,
    required String subtitle,
    required bool ownerEnabled,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return CheckboxListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      activeColor: NexusTheme.neonCyan,
      checkColor: NexusTheme.slate950,
      value: ownerEnabled ? value : false,
      onChanged: ownerEnabled ? (v) => onChanged(v ?? false) : null,
      title: Text(
        title,
        style: TextStyle(
          fontSize: 12.2,
          fontWeight: FontWeight.w700,
          color: ownerEnabled ? Colors.white : NexusTheme.slate500,
        ),
      ),
      subtitle: Text(
        ownerEnabled ? subtitle : 'Desabilitado pelo administrador · $subtitle',
        style: TextStyle(
          fontSize: 10.2,
          color: ownerEnabled ? NexusTheme.slate400 : NexusTheme.slate500,
        ),
      ),
    );
  }
}

/// Espelho exclusivo em Dart do painel PHP isolado do dono
/// (`painel_dono_musica_acessibilidade.php`), autenticado por usuário e senha
/// do WP Admin do WordPress.
class NexusMusicAccessibilityOwnerSection extends StatefulWidget {
  const NexusMusicAccessibilityOwnerSection({super.key});

  @override
  State<NexusMusicAccessibilityOwnerSection> createState() =>
      _NexusMusicAccessibilityOwnerSectionState();
}

class _NexusMusicAccessibilityOwnerSectionState
    extends State<NexusMusicAccessibilityOwnerSection> {
  final _panelUrlCtrl = TextEditingController();
  final _wpUserCtrl = TextEditingController();
  final _wpPassCtrl = TextEditingController();
  final _listenCtrl = TextEditingController();
  final _pauseCtrl = TextEditingController();
  final _dedupCtrl = TextEditingController();
  final _webhookCtrl = TextEditingController();

  late ProviderRegistryConfig _draft;
  bool _busy = false;
  bool _phpAuthenticated = false;
  String _feedback = '';

  @override
  void initState() {
    super.initState();
    _syncDraftFromEngine();
  }

  void _syncDraftFromEngine() {
    final engine = NexusMusicAccessibilityEngine.instance;
    _draft = engine.registry;
    _panelUrlCtrl.text = engine.ownerPanelUrl;
    _listenCtrl.text = _draft.listenDurationSec.toString();
    _pauseCtrl.text = _draft.pauseDurationSec.toString();
    _dedupCtrl.text = _draft.dedupWindowSec.toString();
    _webhookCtrl.text = _draft.webhookUrl;
  }

  @override
  void dispose() {
    _panelUrlCtrl.dispose();
    _wpUserCtrl.dispose();
    _wpPassCtrl.dispose();
    _listenCtrl.dispose();
    _pauseCtrl.dispose();
    _dedupCtrl.dispose();
    _webhookCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleLogin() async {
    setState(() {
      _busy = true;
      _feedback = '';
    });
    final engine = NexusMusicAccessibilityEngine.instance;
    if (_panelUrlCtrl.text.trim().isNotEmpty) {
      await engine.setCustomPanelUrl(_panelUrlCtrl.text.trim());
    }
    final res = await engine.loginOwnerPanel(
      username: _wpUserCtrl.text.trim(),
      password: _wpPassCtrl.text,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _phpAuthenticated = res['ok'] == true;
      if (_phpAuthenticated) {
        _syncDraftFromEngine();
        _wpPassCtrl.clear();
        _feedback = 'Autenticado no painel PHP isolado via WP Admin.';
      } else {
        _feedback = (res['error'] ?? 'Falha de autenticação WP Admin.').toString();
      }
    });
  }

  Future<void> _handleSave() async {
    setState(() {
      _busy = true;
      _feedback = '';
    });
    final listen =
        (int.tryParse(_listenCtrl.text.trim()) ?? _draft.listenDurationSec)
            .clamp(3, 30);
    final pause =
        (int.tryParse(_pauseCtrl.text.trim()) ?? _draft.pauseDurationSec)
            .clamp(5, 600);
    final dedup =
        (int.tryParse(_dedupCtrl.text.trim()) ?? _draft.dedupWindowSec)
            .clamp(10, 900);

    final next = _draft.copyWith(
      listenDurationSec: listen,
      pauseDurationSec: pause,
      dedupWindowSec: dedup,
      webhookUrl: _webhookCtrl.text.trim(),
      updatedAtIso: DateTime.now().toIso8601String(),
    );
    final engine = NexusMusicAccessibilityEngine.instance;
    if (_panelUrlCtrl.text.trim().isNotEmpty) {
      await engine.setCustomPanelUrl(_panelUrlCtrl.text.trim());
    }
    final res = await engine.saveOwnerConfigToPhp(next);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _draft = engine.registry;
      if (res['ok'] == true) {
        _feedback =
            'Configuração salva e sincronizada no painel PHP isolado e no espelho Dart.';
      } else {
        _feedback = (res['error'] ??
                'Salvo apenas localmente no espelho Dart (autentique WP Admin para gravar no PHP).')
            .toString();
      }
    });
  }

  Future<void> _editProviderDialog({
    required String category,
    required PluginProviderConfig current,
    required ValueChanged<PluginProviderConfig> onUpdated,
  }) async {
    final endpointCtrl = TextEditingController(text: current.endpointUrl);
    final authTypeCtrl = TextEditingController(text: current.authType);
    final voiceCtrl = TextEditingController(text: current.voiceId);
    final langCtrl = TextEditingController(text: current.languageCode);
    final timeoutCtrl = TextEditingController(text: current.timeoutMs.toString());
    final credControllers = <String, TextEditingController>{};
    current.credentials.forEach((k, v) {
      credControllers[k] = TextEditingController(text: v);
    });
    var tier = current.tier;
    var enabled = current.enabled;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: NexusTheme.bgCard,
          title: Text(
            'Editar $category · ${current.providerId}',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (current.pendingNote.isNotEmpty)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: NexusTheme.alpha(
                        current.endpointVerified
                            ? NexusTheme.neonCyan
                            : NexusTheme.amber400,
                        0.12,
                      ),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      current.pendingNote,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: current.endpointVerified
                            ? NexusTheme.neonCyan
                            : NexusTheme.amber400,
                      ),
                    ),
                  ),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Habilitado no catálogo',
                      style: TextStyle(fontSize: 12)),
                  value: enabled,
                  onChanged: (v) => setDlg(() => enabled = v),
                ),
                DropdownButtonFormField<ProviderTier>(
                  value: tier,
                  decoration: const InputDecoration(labelText: 'Nível (Tier)'),
                  items: ProviderTier.values
                      .map(
                        (t) => DropdownMenuItem(
                          value: t,
                          child: Text(t.label,
                              style: const TextStyle(fontSize: 12)),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setDlg(() => tier = v);
                  },
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: endpointCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Endpoint URL (HTTPS)',
                  ),
                  style: const TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: authTypeCtrl,
                  decoration: const InputDecoration(labelText: 'authType'),
                  style: const TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: voiceCtrl,
                        decoration:
                            const InputDecoration(labelText: 'voiceId (TTS)'),
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: langCtrl,
                        decoration:
                            const InputDecoration(labelText: 'languageCode'),
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: timeoutCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'timeoutMs'),
                  style: const TextStyle(fontSize: 12),
                ),
                if (credControllers.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const Text(
                    'Credenciais (enviadas apenas ao painel PHP seguro):',
                    style: TextStyle(
                      fontSize: 10.5,
                      color: NexusTheme.slate400,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  ...credControllers.entries.map(
                    (entry) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: TextField(
                        controller: entry.value,
                        obscureText: entry.key.contains('secret') ||
                            entry.key.contains('key') ||
                            entry.key.contains('token'),
                        decoration: InputDecoration(labelText: entry.key),
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              onPressed: () {
                final updatedCreds = <String, String>{};
                credControllers.forEach((k, ctrl) {
                  updatedCreds[k] = ctrl.text.trim();
                });
                final cleanUrl = endpointCtrl.text.trim();
                final looksVerified = current.endpointVerified ||
                    (cleanUrl.startsWith('https://') &&
                        !cleanUrl.contains('<'));
                onUpdated(
                  current.copyWith(
                    tier: tier,
                    enabled: enabled,
                    endpointUrl: cleanUrl,
                    authType: authTypeCtrl.text.trim(),
                    voiceId: voiceCtrl.text.trim(),
                    languageCode: langCtrl.text.trim(),
                    timeoutMs: (int.tryParse(timeoutCtrl.text.trim()) ??
                            current.timeoutMs)
                        .clamp(1000, 60000),
                    credentials: updatedCreds,
                    endpointVerified: looksVerified,
                  ),
                );
                Navigator.of(ctx).pop();
              },
              child: const Text('Aplicar'),
            ),
          ],
        ),
      ),
    );

    endpointCtrl.dispose();
    authTypeCtrl.dispose();
    voiceCtrl.dispose();
    langCtrl.dispose();
    timeoutCtrl.dispose();
    for (final c in credControllers.values) {
      c.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final flags = _draft.ownerFlags;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: NexusTheme.neonCardDecoration(
        active: flags.enableMusicRecognition,
        accent: NexusTheme.neonViolet,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.admin_panel_settings_rounded,
                color: NexusTheme.neonViolet,
                size: 20,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Motor Plugável: Música, Libras, TTS & FCM (Espelho do Painel PHP)',
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13.5),
                ),
              ),
              NexusPillBadge(
                text: _phpAuthenticated ? 'PHP AUTH OK' : 'ESPELHO LOCAL',
                color: _phpAuthenticated
                    ? NexusTheme.neonEmerald
                    : NexusTheme.amber400,
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Arquivo isolado: painel_dono_musica_acessibilidade.php (fora do menu nativo do WP Admin, validado com usuário e senha WP Admin).',
            style: TextStyle(fontSize: 10.5, color: NexusTheme.slate400),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _panelUrlCtrl,
            decoration: const InputDecoration(
              labelText: 'URL do painel PHP isolado',
              hintText:
                  'https://seu-dominio/painel_dono_musica_acessibilidade.php',
            ),
            style: const TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _wpUserCtrl,
                  decoration: const InputDecoration(labelText: 'Usuário WP Admin'),
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _wpPassCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Senha WP Admin'),
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ElevatedButton.icon(
                onPressed: _busy ? null : _handleLogin,
                icon: const Icon(Icons.lock_open_rounded, size: 16),
                label: const Text('Entrar WP Admin (PHP)',
                    style: TextStyle(fontSize: 11.5)),
              ),
              OutlinedButton.icon(
                onPressed: _busy
                    ? null
                    : () async {
                        await NexusMusicAccessibilityEngine.instance
                            .syncPublicConfigFromPhp();
                        if (mounted) {
                          setState(() {
                            _syncDraftFromEngine();
                            _feedback = 'Flags públicas recarregadas do PHP.';
                          });
                        }
                      },
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('Recarregar',
                    style: TextStyle(fontSize: 11.5)),
              ),
            ],
          ),
          if (_feedback.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              _feedback,
              style: TextStyle(
                fontSize: 11,
                color: _feedback.toLowerCase().contains('falha') ||
                        _feedback.toLowerCase().contains('apenas localmente')
                    ? NexusTheme.amber400
                    : NexusTheme.neonEmerald,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          const Divider(color: NexusTheme.slate800, height: 22),
          const Text(
            'Flags Globais de Disponibilidade (AppOutputConfig)',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900),
          ),
          _flagSwitch(
            'enableMusicRecognition (Mestre)',
            flags.enableMusicRecognition,
            (v) => _draft = _draft.copyWith(
              ownerFlags: flags.copyWith(enableMusicRecognition: v),
            ),
          ),
          _flagSwitch(
            'sourceMicAmbient (Microfone ambiente)',
            flags.sourceMicAmbient,
            (v) => _draft = _draft.copyWith(
              ownerFlags: flags.copyWith(sourceMicAmbient: v),
            ),
          ),
          _flagSwitch(
            'sourceInternalAudio (AudioPlaybackCapture API 29+)',
            flags.sourceInternalAudio,
            (v) => _draft = _draft.copyWith(
              ownerFlags: flags.copyWith(sourceInternalAudio: v),
            ),
          ),
          _flagSwitch(
            'outputFcmPush (Notificação FCM)',
            flags.outputFcmPush,
            (v) => _draft = _draft.copyWith(
              ownerFlags: flags.copyWith(outputFcmPush: v),
            ),
          ),
          _flagSwitch(
            'outputLocalBanner (Banner imediato no topo)',
            flags.outputLocalBanner,
            (v) => _draft = _draft.copyWith(
              ownerFlags: flags.copyWith(outputLocalBanner: v),
            ),
          ),
          _flagSwitch(
            'outputTts (Síntese de voz TTS)',
            flags.outputTts,
            (v) => _draft = _draft.copyWith(
              ownerFlags: flags.copyWith(outputTts: v),
            ),
          ),
          _flagSwitch(
            'outputLibras (Acessibilidade em Libras)',
            flags.outputLibras,
            (v) => _draft = _draft.copyWith(
              ownerFlags: flags.copyWith(outputLibras: v),
            ),
          ),
          _flagSwitch(
            'outputWebhookOrLog (Webhook / Log opcional)',
            flags.outputWebhookOrLog,
            (v) => _draft = _draft.copyWith(
              ownerFlags: flags.copyWith(outputWebhookOrLog: v),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _listenCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Escuta (s)'),
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _pauseCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Pausa (s)'),
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _dedupCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Dedup (s)'),
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _webhookCtrl,
            decoration: const InputDecoration(
              labelText: 'Webhook URL opcional (HTTPS)',
            ),
            style: const TextStyle(fontSize: 12),
          ),
          const Divider(color: NexusTheme.slate800, height: 22),
          _buildCategorySection(
            title: 'Provedores de Reconhecimento Musical',
            activeId: _draft.activeMusicProviderId,
            providers: _draft.musicProviders,
            onSelectActive: (id) => setState(
              () => _draft = _draft.copyWith(activeMusicProviderId: id),
            ),
            onEdit: (cfg) => _editProviderDialog(
              category: 'Música',
              current: cfg,
              onUpdated: (updated) {
                setState(() {
                  _draft = _draft.copyWith(
                    musicProviders: _draft.musicProviders
                        .map((e) =>
                            e.providerId == updated.providerId ? updated : e)
                        .toList(),
                  );
                });
              },
            ),
          ),
          const SizedBox(height: 12),
          _buildCategorySection(
            title: 'Provedores de Libras',
            activeId: _draft.activeLibrasProviderId,
            providers: _draft.librasProviders,
            onSelectActive: (id) => setState(
              () => _draft = _draft.copyWith(activeLibrasProviderId: id),
            ),
            onEdit: (cfg) => _editProviderDialog(
              category: 'Libras',
              current: cfg,
              onUpdated: (updated) {
                setState(() {
                  _draft = _draft.copyWith(
                    librasProviders: _draft.librasProviders
                        .map((e) =>
                            e.providerId == updated.providerId ? updated : e)
                        .toList(),
                  );
                });
              },
            ),
          ),
          const SizedBox(height: 12),
          _buildCategorySection(
            title: 'Provedores de TTS (Síntese de Voz)',
            activeId: _draft.activeTtsProviderId,
            providers: _draft.ttsProviders,
            onSelectActive: (id) => setState(
              () => _draft = _draft.copyWith(activeTtsProviderId: id),
            ),
            onEdit: (cfg) => _editProviderDialog(
              category: 'TTS',
              current: cfg,
              onUpdated: (updated) {
                setState(() {
                  _draft = _draft.copyWith(
                    ttsProviders: _draft.ttsProviders
                        .map((e) =>
                            e.providerId == updated.providerId ? updated : e)
                        .toList(),
                  );
                });
              },
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ElevatedButton.icon(
                onPressed: _busy ? null : _handleSave,
                icon: const Icon(Icons.save_rounded, size: 16),
                label: const Text(
                  'Salvar & Aplicar em Runtime',
                  style: TextStyle(fontSize: 11.5),
                ),
              ),
              OutlinedButton.icon(
                onPressed: !NexusMusicAccessibilityEngine
                        .instance.effectiveConfig.enableMusicRecognition
                    ? null
                    : () async {
                        await NexusMusicAccessibilityEngine.instance
                            .dispatchRecognizedMatch(
                          MusicMatchResult(
                            matchId:
                                'diag_${DateTime.now().millisecondsSinceEpoch}',
                            title: 'Diagnóstico do Pipeline',
                            artist: 'Painel do Dono',
                            confidence: 1.0,
                            source: AudioCaptureSource.manualSample,
                            detectedAt: DateTime.now(),
                            providerId: 'owner_diagnostic',
                          ),
                        );
                        if (mounted) {
                          setState(() {
                            _feedback =
                                'Diagnóstico de saída disparado apenas nos canais habilitados (teste de pipeline, não é reconhecimento de áudio).';
                          });
                        }
                      },
                icon: const Icon(Icons.campaign_rounded, size: 16),
                label: const Text(
                  'Testar Saídas Habilitadas',
                  style: TextStyle(fontSize: 11.5),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _flagSwitch(String label, bool value, ValueChanged<bool> onChanged) {
    return SwitchListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      activeColor: NexusTheme.neonEmerald,
      title: Text(label, style: const TextStyle(fontSize: 11.8)),
      value: value,
      onChanged: (v) => setState(() => onChanged(v)),
    );
  }

  Widget _buildCategorySection({
    required String title,
    required String activeId,
    required List<PluginProviderConfig> providers,
    required ValueChanged<String> onSelectActive,
    required ValueChanged<PluginProviderConfig> onEdit,
  }) {
    final safeActiveId = providers.any((p) => p.providerId == activeId)
        ? activeId
        : (providers.isNotEmpty ? providers.first.providerId : '');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 6),
        if (providers.isNotEmpty)
          DropdownButtonFormField<String>(
            value: safeActiveId,
            decoration: const InputDecoration(labelText: 'Provedor ativo'),
            items: providers
                .map(
                  (p) => DropdownMenuItem(
                    value: p.providerId,
                    child: Text(
                      '${p.label} (${p.tier.code})',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ),
                )
                .toList(),
            onChanged: (v) {
              if (v != null) onSelectActive(v);
            },
          ),
        const SizedBox(height: 6),
        ...providers.map(
          (p) => Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: NexusTheme.slate950,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: p.providerId == safeActiveId
                    ? NexusTheme.neonCyan
                    : NexusTheme.slate800,
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${p.label} · ${p.endpointVerified ? "OK" : "PENDENTE"}',
                        style: TextStyle(
                          fontSize: 11.2,
                          fontWeight: FontWeight.w800,
                          color: p.endpointVerified
                              ? Colors.white
                              : NexusTheme.amber400,
                        ),
                      ),
                      Text(
                        p.endpointUrl.isEmpty
                            ? 'Sem endpoint remoto (local/custom)'
                            : p.endpointUrl,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 9.8,
                          color: NexusTheme.slate400,
                        ),
                      ),
                      if (p.pendingNote.isNotEmpty)
                        Text(
                          p.pendingNote,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 9.6,
                            color: NexusTheme.slate500,
                          ),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Editar provedor',
                  onPressed: () => onEdit(p),
                  icon: const Icon(
                    Icons.tune_rounded,
                    size: 18,
                    color: NexusTheme.neonCyan,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
