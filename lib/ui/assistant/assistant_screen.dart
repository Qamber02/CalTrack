import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/tokens.dart';
import '../../data/models/chat_message.dart';
import '../../providers/providers.dart';
import '../widgets/app_widgets.dart';

class AssistantScreen extends ConsumerStatefulWidget {
  const AssistantScreen({super.key});

  @override
  ConsumerState<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends ConsumerState<AssistantScreen> {
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  /// Short prompts. Full sentences pushed the strip mostly off-screen.
  static const List<(String label, String prompt)> _suggestions =
      <(String, String)>[
    ('Protein left', 'How much protein do I have remaining today?'),
    ('Dinner idea', 'Suggest a dinner that fits my remaining calories.'),
    ('Today', "Summarise today's meals and my macro progress."),
    ('High Protein', 'What are high-protein snacks under 200 calories?'),
    ('Macro Check', 'How are my carbs and fat balancing today?'),
  ];

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: Motion.fast,
        curve: Motion.enter,
      );
    });
  }

  void _send(String text) {
    if (text.trim().isEmpty) return;
    _inputController.clear();
    ref.read(assistantNotifierProvider.notifier).sendMessage(text);
    _scrollToBottom();
  }

  @override
  Widget build(BuildContext context) {
    final List<ChatMessage> messages = ref.watch(assistantNotifierProvider);
    final AppColors colors = context.colors;
    final TextTheme textTheme = context.text;

    ref.listen(assistantNotifierProvider, (_, __) => _scrollToBottom());

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: <Widget>[
            Icon(Icons.auto_awesome_rounded, color: colors.accent, size: 20),
            const SizedBox(width: Space.sm),
            const Flexible(
              child: Text('Assistant', overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
        actions: <Widget>[
          IconButton(
            icon: const Icon(Icons.delete_outline_rounded),
            tooltip: 'Clear history',
            onPressed: () {
              ref.read(assistantNotifierProvider.notifier).clearHistory();
            },
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          SizedBox(
            height: kMinTapTarget,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: Space.lg),
              itemCount: _suggestions.length,
              separatorBuilder: (BuildContext _, int __) =>
                  const SizedBox(width: Space.sm),
              itemBuilder: (BuildContext context, int index) {
                final (String label, String prompt) = _suggestions[index];
                return Center(
                  child: ActionChip(
                    label: Text(label),
                    onPressed: () => _send(prompt),
                  ),
                );
              },
            ),
          ),
          Divider(height: 1, color: colors.border),

          Expanded(
            child: messages.isEmpty
                ? const EmptyState(
                    icon: Icons.chat_bubble_outline_rounded,
                    message: 'Ask about your intake. Answers come only from '
                        'what is actually logged in your diary.',
                  )
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.all(Space.lg),
                    itemCount: messages.length,
                    itemBuilder: (BuildContext context, int index) {
                      final ChatMessage msg = messages[index];
                      final bool isUser = msg.role == ChatRole.user;

                      return Align(
                        alignment: isUser
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.only(bottom: Space.md),
                          padding: const EdgeInsets.all(Space.md),
                          constraints: BoxConstraints(
                            maxWidth: MediaQuery.sizeOf(context).width * 0.82,
                          ),
                          decoration: BoxDecoration(
                            color: isUser
                                ? colors.accent
                                : colors.surfaceElevated,
                            borderRadius: BorderRadius.circular(Radii.lg),
                            // No neutral border on the saturated user bubble —
                            // it read as a stray outline on a solid fill.
                            border: isUser
                                ? null
                                : Border.all(color: colors.border),
                          ),
                          child: isUser
                              ? SelectableText(
                                  msg.content,
                                  style: textTheme.bodyLarge?.copyWith(
                                    color: colors.onAccent,
                                    fontWeight: FontWeight.w500,
                                  ),
                                )
                              : MarkdownBody(
                                  data: msg.content,
                                  selectable: true,
                                  styleSheet: MarkdownStyleSheet(
                                    p: textTheme.bodyLarge?.copyWith(
                                      color: colors.textPrimary,
                                      height: 1.45,
                                    ),
                                    h1: textTheme.titleLarge?.copyWith(
                                      color: colors.textPrimary,
                                      fontWeight: FontWeight.bold,
                                    ),
                                    h2: textTheme.titleMedium?.copyWith(
                                      color: colors.textPrimary,
                                      fontWeight: FontWeight.bold,
                                    ),
                                    h3: textTheme.titleSmall?.copyWith(
                                      color: colors.textPrimary,
                                      fontWeight: FontWeight.bold,
                                    ),
                                    strong: TextStyle(
                                      color: colors.textPrimary,
                                      fontWeight: FontWeight.w700,
                                    ),
                                    listBullet: textTheme.bodyLarge?.copyWith(
                                      color: colors.accent,
                                      fontWeight: FontWeight.bold,
                                    ),
                                    code: TextStyle(
                                      color: colors.accent,
                                      backgroundColor: colors.surface,
                                    ),
                                  ),
                                ),
                        ),
                      );
                    },
                  ),
          ),

          // SafeArea wraps the padded container rather than sitting inside it,
          // so the system inset replaces the padding instead of stacking on it.
          Container(
            decoration: BoxDecoration(
              color: colors.surface,
              border: Border(top: BorderSide(color: colors.border)),
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(Space.md),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: TextField(
                        controller: _inputController,
                        textInputAction: TextInputAction.send,
                        decoration: const InputDecoration(
                          hintText: 'Ask a nutrition question…',
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: Space.md,
                            vertical: Space.sm,
                          ),
                        ),
                        onSubmitted: _send,
                      ),
                    ),
                    const SizedBox(width: Space.sm),
                    IconButton.filled(
                      style: IconButton.styleFrom(
                        backgroundColor: colors.accent,
                        foregroundColor: colors.onAccent,
                      ),
                      tooltip: 'Send',
                      onPressed: () => _send(_inputController.text),
                      icon: const Icon(Icons.send_rounded),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
