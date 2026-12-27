import 'package:flutter/material.dart';
import '../config/nexus_theme.dart';
import '../services/ai_tax_service.dart';
import '../services/auth_service.dart';
import '../services/entitlements_and_billing_service.dart';
import '../services/help_service.dart';

class _HelpChatMessage {
  final bool isUser;
  final String text;
  final String source;
  final String? autoExecuteRoute;
  final bool quotaExceeded;

  const _HelpChatMessage({
    required this.isUser,
    required this.text,
    this.source = 'local_map',
    this.autoExecuteRoute,
    this.quotaExceeded = false,
  });
}

Future<void> showNexusHelpAgentModal(
  BuildContext context, {
  required void Function(String route) onAutoExecuteRoute,
  String currentScreenTitle = 'Painel Principal Nexus',
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: NexusTheme.bgDark,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(ctx).viewInsets.bottom,
      ),
      child: NexusHelpAgentPanel(
        currentScreenTitle: currentScreenTitle,
        onAutoExecuteRoute: (route) {
          Navigator.of(ctx).pop();
          onAutoExecuteRoute(route);
        },
      ),
    ),
  );
}

/// Agente Híbrido de Ajuda & Autoexecução + Modo Ao Vivo (Gemini Live) Nexus:
/// - Saudação falada imediata via TTS na abertura
/// - Autoexecução determinística sobre mapa oficial do projeto
/// - Modo Ao Vivo em Tempo Real contextualizado na tela atual com cota estrita
/// - Resposta via IA configurada pelo WP Admin com guardrail rígido de sigilo
/// - Botão individual de leitura em voz (TTS) por resposta
class NexusHelpAgentPanel extends StatefulWidget {
  final void Function(String route) onAutoExecuteRoute;
  final String currentScreenTitle;

  const NexusHelpAgentPanel({
    super.key,
    required this.onAutoExecuteRoute,
    this.currentScreenTitle = 'Painel Principal Nexus',
  });

  @override
  State<NexusHelpAgentPanel> createState() => _NexusHelpAgentPanelState();
}

class _NexusHelpAgentPanelState extends State<NexusHelpAgentPanel> {
  final _inputCtrl = TextEditingController();
  final List<_HelpChatMessage> _messages = [
    const _HelpChatMessage(
      isUser: false,
      text: NexusHelpService.initialVoiceGreeting,
      source: 'greeting',
    ),
  ];

  static const List<String> _quickPrompts = [
    'Simular Simples vs Lucro Real',
    'Executar scanner de oportunidades',
    'Gerar cobrança Pix / Split',
    'Abrir impressoras e fila remota',
    'Abrir divulgação multicanal',
    'Configurar IP do servidor PHP',
    'Abrir Motor Preditivo de Risco',
  ];

  @override
  void initState() {
    super.initState();
    NexusHelpService.instance.playInitialVoiceGreetingIfEnabled();
  }

  @override
  void dispose() {
    _inputCtrl.dispose();
    super.dispose();
  }

  Future<void> _send([String? preset]) async {
    final text = (preset ?? _inputCtrl.text).trim();
    if (text.isEmpty) return;
    if (preset == null) _inputCtrl.clear();

    setState(() {
      _messages.add(_HelpChatMessage(isUser: true, text: text));
    });

    final help = NexusHelpService.instance;
    final NexusHelpActionResult result;
    if (help.liveModeActive && preset == null) {
      final session = NexusAuthService.instance.currentSession;
      result = await help.askLiveSessionTurn(
        userMessage: text,
        screenContext: widget.currentScreenTitle,
        usuarioId: session?.usuarioId ?? 'usr_demo',
        speakAutomatically: true,
      );
    } else {
      result = await help.askOrExecute(
        text,
        speakAutomatically: true,
      );
    }

    if (!mounted) return;
    setState(() {
      _messages.add(
        _HelpChatMessage(
          isUser: false,
          text: result.answer,
          source: result.source,
          autoExecuteRoute: result.autoExecuteRoute,
          quotaExceeded: result.quotaExceeded,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        NexusHelpService.instance,
        NexusEntitlementsAndBillingService.instance,
      ]),
      builder: (context, _) {
        final help = NexusHelpService.instance;
        final ent = NexusEntitlementsAndBillingService.instance.state;
        final ownerOverride =
            NexusEntitlementsAndBillingService.instance.isOwnerTestActive;
        final available = help.enabledByAdmin || ownerOverride;
        final liveAvailable =
            (help.liveAiEnabledByAdmin && available) || ownerOverride;
        final liveQuotaText = ent.isLiveAiUnlimited
            ? 'AO VIVO ILIMITADO'
            : '${ent.liveAiTurnsUsed}/${ent.liveAiTurnsLimit} Live grátis';

        return SafeArea(
          child: SizedBox(
            height: MediaQuery.of(context).size.height * 0.80,
            child: Column(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  decoration: const BoxDecoration(
                    color: NexusTheme.slate950,
                    borderRadius:
                        BorderRadius.vertical(top: Radius.circular(22)),
                    border: Border(
                      bottom: BorderSide(color: NexusTheme.slate800),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        help.liveModeActive
                            ? Icons.graphic_eq_rounded
                            : Icons.support_agent_rounded,
                        color: help.liveModeActive
                            ? NexusTheme.neonEmerald
                            : NexusTheme.neonCyan,
                        size: 22,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              help.liveModeActive
                                  ? 'Modo Ao Vivo (Tempo Real) · ${widget.currentScreenTitle}'
                                  : 'Assistente Híbrido & Autoexecução',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w900, fontSize: 13.5),
                            ),
                            Text(
                              available
                                  ? 'IA: ${help.configuredAiProvider.toUpperCase()} · $liveQuotaText · LGPD Ativo'
                                  : 'Desativado pelo administrador WP-Admin',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 10.5, color: NexusTheme.slate400),
                            ),
                          ],
                        ),
                      ),
                      if (liveAvailable)
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: FilterChip(
                            selected: help.liveModeActive,
                            selectedColor:
                                NexusTheme.alpha(NexusTheme.neonEmerald, 0.25),
                            checkmarkColor: NexusTheme.neonEmerald,
                            backgroundColor: NexusTheme.bgCard,
                            side: BorderSide(
                              color: help.liveModeActive
                                  ? NexusTheme.neonEmerald
                                  : NexusTheme.slate700,
                            ),
                            label: Text(
                              'Ao Vivo',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: help.liveModeActive
                                    ? NexusTheme.neonEmerald
                                    : NexusTheme.slate300,
                              ),
                            ),
                            onSelected: (v) {
                              help.setLiveModeActive(v);
                              if (v) {
                                help.speakAnswer(
                                  'Modo Ao Vivo ativado na tela ${widget.currentScreenTitle}. Pode falar ou digitar sua dúvida.',
                                );
                              }
                            },
                          ),
                        ),
                      IconButton(
                        tooltip: 'Repetir saudação por voz',
                        onPressed: () => help.playInitialVoiceGreetingIfEnabled(
                            force: true),
                        icon: const Icon(Icons.record_voice_over_rounded,
                            color: NexusTheme.neonEmerald, size: 20),
                      ),
                      IconButton(
                        tooltip: 'Parar voz',
                        onPressed: NexusVoiceEngine.instance.stop,
                        icon: const Icon(Icons.volume_off_rounded,
                            color: NexusTheme.slate400, size: 20),
                      ),
                    ],
                  ),
                ),

                // Sugestões rápidas de autoexecução
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Row(
                    children: _quickPrompts
                        .map(
                          (q) => Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ActionChip(
                              backgroundColor: NexusTheme.slate950,
                              side: const BorderSide(color: NexusTheme.slate700),
                              label: Text(
                                q,
                                style: const TextStyle(
                                    fontSize: 11, color: NexusTheme.neonCyan),
                              ),
                              onPressed: available && !help.busy
                                  ? () => _send(q)
                                  : null,
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ),

                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    itemCount: _messages.length,
                    itemBuilder: (_, idx) {
                      final m = _messages[idx];
                      return Align(
                        alignment: m.isUser
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(12),
                          constraints: BoxConstraints(
                            maxWidth: MediaQuery.of(context).size.width * 0.84,
                          ),
                          decoration: BoxDecoration(
                            color: m.isUser
                                ? NexusTheme.alpha(NexusTheme.neonCyan, 0.16)
                                : NexusTheme.bgCard,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: m.isUser
                                  ? NexusTheme.neonCyan
                                  : (m.source == 'guardrail' || m.quotaExceeded
                                      ? NexusTheme.neonRose
                                      : (m.source == 'live_ai'
                                          ? NexusTheme.neonEmerald
                                          : NexusTheme.slate800)),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                m.text,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: Colors.white,
                                  height: 1.4,
                                ),
                              ),
                              if (!m.isUser) ...[
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 12,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    InkWell(
                                      onTap: () => help.speakAnswer(m.text),
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.volume_up_rounded,
                                              size: 15,
                                              color: NexusTheme.neonCyan),
                                          SizedBox(width: 4),
                                          Text(
                                            'Ouvir',
                                            style: TextStyle(
                                                fontSize: 11,
                                                color: NexusTheme.neonCyan,
                                                fontWeight: FontWeight.w800),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (m.autoExecuteRoute != null)
                                      ElevatedButton.icon(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: m.quotaExceeded
                                              ? NexusTheme.amber400
                                              : null,
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 10, vertical: 6),
                                          minimumSize: Size.zero,
                                        ),
                                        onPressed: () => widget
                                            .onAutoExecuteRoute(
                                                m.autoExecuteRoute!),
                                        icon: Icon(
                                            m.quotaExceeded
                                                ? Icons.workspace_premium_rounded
                                                : Icons.bolt_rounded,
                                            size: 14),
                                        label: Text(
                                          m.quotaExceeded
                                              ? 'ADICIONAR MODO AO VIVO NO UPGRADE'
                                              : 'EXECUTAR AGORA',
                                          style: const TextStyle(fontSize: 10.5),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),

                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: const BoxDecoration(
                    color: NexusTheme.slate950,
                    border: Border(top: BorderSide(color: NexusTheme.slate800)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _inputCtrl,
                          enabled: available && !help.busy,
                          onSubmitted: (_) => _send(),
                          style: const TextStyle(
                              color: Colors.white, fontSize: 13),
                          decoration: const InputDecoration(
                            hintText:
                                'Pergunte ou peça para abrir/executar um módulo...',
                            hintStyle: TextStyle(
                                color: NexusTheme.slate500, fontSize: 12),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filled(
                        style: IconButton.styleFrom(
                          backgroundColor: NexusTheme.neonCyan,
                          foregroundColor: const Color(0xFF05080F),
                        ),
                        onPressed:
                            available && !help.busy ? () => _send() : null,
                        icon: help.busy
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Color(0xFF05080F),
                                ),
                              )
                            : const Icon(Icons.send_rounded),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
