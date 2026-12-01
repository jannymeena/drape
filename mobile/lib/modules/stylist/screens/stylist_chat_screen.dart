import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/models/api_error.dart';
import '../../../shared/theme/app_palette.dart';
import '../../../shared/widgets/app_bottom_sheet.dart';
import '../../../shared/widgets/drape_toast.dart';
import '../../profile/screens/pro_upgrade_sheet.dart';
import '../../today/models/today_dashboard.dart' show WeatherAttribution;
import '../../today/widgets/weather_chip.dart' show WeatherAttributionLine;
import '../../wardrobe/image_pick.dart';
import '../../wardrobe/screens/wardrobe_screen.dart';
import '../chat_controller.dart';
import '../models/stylist.dart';
import '../pick_photo.dart';
import '../stylist_service.dart';
import '../widgets/chat_cards.dart';
import '../widgets/stylist_widgets.dart';
import 'stylist_history_screen.dart';

/// What to open the chat with: a first question (sent straight away, with
/// an optional photo) or an earlier conversation.
class StylistChatArgs {
  const StylistChatArgs({this.question, this.photo, this.conversationId});

  final String? question;
  final PickedImage? photo;
  final String? conversationId;
}

/// The Stylist chat (`handoff/Stylist_Tab/stylist_chat_*`): questions, the
/// stylist's answers with outfits from the user's wardrobe ("Wear This") and
/// looks to buy, follow-ups to tap, a thinking state while it writes, and
/// the question kept as a draft when a send fails.
class StylistChatScreen extends ConsumerStatefulWidget {
  static const path = 'chat';
  static const name = 'stylist_chat';

  const StylistChatScreen({super.key, this.args = const StylistChatArgs()});

  final StylistChatArgs args;

  @override
  ConsumerState<StylistChatScreen> createState() => _StylistChatScreenState();
}

class _StylistChatScreenState extends ConsumerState<StylistChatScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  PickedImage? _photo;

  AutoDisposeStateNotifierProvider<ChatController, ChatState> get _provider =>
      chatControllerProvider(widget.args.conversationId);

  ChatController get _c => ref.read(_provider.notifier);

  @override
  void initState() {
    super.initState();
    final q = widget.args.question;
    if (q != null && q.trim().isNotEmpty) {
      Future.microtask(() => _c.send(q, photo: widget.args.photo));
    }
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _toEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _send([String? text]) {
    final q = (text ?? _input.text).trim();
    if (q.isEmpty) return;
    final photo = text == null ? _photo : null;
    if (text == null) {
      _input.clear();
      setState(() => _photo = null);
    }
    FocusScope.of(context).unfocus();
    _c.send(q, photo: photo);
  }

  Future<void> _camera() async {
    final (outcome, photo) = await pickStylistPhoto(context);
    if (!mounted) return;
    if (outcome == PhotoPick.denied) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Allow photo access in Settings to add a photo.'),
        ),
      );
      return;
    }
    if (photo != null) setState(() => _photo = photo);
  }

  Future<void> _wear(int index, int outfit) async {
    try {
      await _c.wear(index, outfit);
      if (mounted) showDrapeToast(context, 'Logged as today’s outfit');
    } on ApiException catch (e) {
      if (mounted) _error(e.message);
    }
  }

  Future<void> _save(int index, int outfit) async {
    try {
      final saved = await _c.save(index, outfit);
      if (mounted) {
        showDrapeToast(
          context,
          saved ? 'Saved to favourites' : 'Removed from favourites',
          icon: saved ? Icons.bookmark : Icons.bookmark_remove_outlined,
        );
      }
    } on ApiException catch (e) {
      if (mounted) _error(e.message);
    }
  }

  Future<void> _feedback(int index, String value) async {
    try {
      await _c.feedback(index, value);
    } on ApiException catch (e) {
      if (mounted) _error(e.message);
    }
  }

  void _copy(ChatMessage m) {
    final lines = [
      m.content,
      for (final o in m.outfits)
        '• ${o.name}: ${o.items.map((i) => i.name).join(', ')}',
      for (final l in m.looks)
        '• ${l.name}: ${l.items.map((i) => i.name).join(', ')}',
    ];
    Clipboard.setData(ClipboardData(text: lines.join('\n')));
    showDrapeToast(context, 'Copied', icon: Icons.copy_rounded);
  }

  void _error(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  void _menu() {
    AppBottomSheet.show<void>(
      context,
      builder: (sheet) => AppBottomSheet(
        title: 'Chat',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(
                Icons.add_comment_outlined,
                color: context.colors.espressoDark,
              ),
              title: const Text('New chat'),
              onTap: () {
                Navigator.of(sheet).pop();
                context.pushReplacementNamed(StylistChatScreen.name);
              },
            ),
            ListTile(
              leading: Icon(Icons.history, color: context.colors.espressoDark),
              title: const Text('Chat history'),
              onTap: () {
                Navigator.of(sheet).pop();
                context.pushNamed(StylistHistoryScreen.name);
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(_provider);
    ref.listen<ChatState>(_provider, (prev, next) {
      if (prev?.messages.length != next.messages.length ||
          prev?.thinking != next.thinking ||
          prev?.failed != next.failed) {
        _toEnd();
      }
    });
    final wardrobeCount =
        ref.watch(stylistHomeProvider).valueOrNull?.wardrobeCount ?? 0;
    final lastAssistant = s.messages.lastIndexWhere((m) => !m.isUser);
    final lastUser = s.messages.lastIndexWhere((m) => m.isUser);

    return Scaffold(
      backgroundColor: context.colors.ivory,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            StylistHeader(
              actionIcon: Icons.more_horiz,
              actionTooltip: 'More',
              onAction: _menu,
            ),
            _StatusLine(state: s),
            // The ask bar floats over the conversation.
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: s.loading
                        ? Center(
                            child: CircularProgressIndicator(
                              color: context.colors.espresso,
                            ),
                          )
                        : ListView(
                            controller: _scroll,
                            padding: EdgeInsets.fromLTRB(
                              20,
                              8,
                              20,
                              s.limitReached ? 24 : composerClearance,
                            ),
                            children: [
                              for (var i = 0; i < s.messages.length; i++)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 20),
                                  child: s.messages[i].isUser
                                      ? UserBubble(
                                          text: s.messages[i].content,
                                          photo: s.messages[i].photo,
                                          status:
                                              i == lastUser && s.pending == null
                                              ? 'Delivered'
                                              : null,
                                        )
                                      : _Answer(
                                          message: s.messages[i],
                                          attribution: s.attribution,
                                          latest:
                                              i == lastAssistant &&
                                              s.pending == null,
                                          onWear: (o) => _wear(i, o),
                                          onSave: (o) => _save(i, o),
                                          onFeedback: (v) => _feedback(i, v),
                                          onCopy: () => _copy(s.messages[i]),
                                          onFollowUp:
                                              s.thinking || s.limitReached
                                              ? null
                                              : _send,
                                        ),
                                ),
                              if (s.pending != null) ...[
                                UserBubble(
                                  text: s.pending!.question,
                                  photo: s.pending!.photo != null,
                                  status: s.thinking
                                      ? 'Sending…'
                                      : (s.failed ? 'Not sent · saved' : null),
                                ),
                                const SizedBox(height: 20),
                              ],
                              if (s.thinking)
                                ThinkingCard(
                                  wardrobeCount: wardrobeCount,
                                  photo: s.pending?.photo != null,
                                ),
                              if (s.failed && s.pending != null)
                                InterruptedCard(
                                  offline: s.offline,
                                  message: s.error,
                                  onRetry: _c.retry,
                                  onBrowseWardrobe: () =>
                                      context.goNamed(WardrobeScreen.name),
                                ),
                              if (s.failed &&
                                  s.pending == null &&
                                  s.error != null)
                                Text(
                                  s.error!,
                                  style: TextStyle(
                                    color: context.colors.error,
                                  ),
                                ),
                              if (s.limitReached)
                                _LimitCard(
                                  onSeePro: () =>
                                      showProUpgradeSheet(context, ref),
                                ),
                            ],
                          ),
                  ),
                  if (!s.limitReached)
                    Positioned(
                      left: 16,
                      right: 16,
                      bottom: 12,
                      child: SafeArea(
                        top: false,
                        child: StylistComposer(
                          controller: _input,
                          enabled: !s.thinking && !s.loading,
                          hint: s.messages.isEmpty
                              ? 'Ask your stylist…'
                              : 'Ask a follow-up…',
                          photo: _photo?.bytes,
                          onRemovePhoto: () => setState(() => _photo = null),
                          onCamera: _camera,
                          onSend: _send,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.state});

  final ChatState state;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final usage = state.usage;
    final left = usage == null || usage.limit >= 1000000
        ? null
        : '${usage.remaining} of ${usage.limit} chats left';
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
      child: Row(
        children: [
          if (left != null)
            Flexible(
              child: StylistPill(left, icon: Icons.hourglass_bottom_rounded),
            ),
          const Spacer(),
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: state.offline ? context.colors.error : context.colors.sage,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            state.offline ? 'Offline' : 'Stylist online',
            style: t.labelMedium?.copyWith(
              color: state.offline ? context.colors.error : context.colors.sage,
            ),
          ),
        ],
      ),
    );
  }
}

/// One stylist answer: text, weather line, the outfit/look carousel, the
/// feedback row, and (on the latest answer) follow-ups to tap.
class _Answer extends StatelessWidget {
  const _Answer({
    required this.message,
    required this.attribution,
    required this.latest,
    required this.onWear,
    required this.onSave,
    required this.onFeedback,
    required this.onCopy,
    required this.onFollowUp,
  });

  final ChatMessage message;
  final WeatherAttribution? attribution;
  final bool latest;
  final ValueChanged<int> onWear;
  final ValueChanged<int> onSave;
  final ValueChanged<String> onFeedback;
  final VoidCallback onCopy;
  final ValueChanged<String>? onFollowUp;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final m = message;
    final hasCards = m.outfits.isNotEmpty || m.looks.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        StylistBubble(
          child: Text(
            m.content,
            style: t.bodyLarge?.copyWith(color: context.colors.ink),
          ),
        ),
        if (m.weather != null) ...[
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.only(left: 46),
            child: Row(
              children: [
                Icon(
                  Icons.cloud_outlined,
                  size: 16,
                  color: context.colors.sage,
                ),
                const SizedBox(width: 6),
                Text(
                  weatherCaption(m.weather!),
                  style: t.labelMedium?.copyWith(
                    color: context.colors.sage,
                    letterSpacing: 1,
                  ),
                ),
              ],
            ),
          ),
          if (attribution != null)
            Padding(
              padding: const EdgeInsets.only(left: 46, top: 4),
              child: WeatherAttributionLine(attribution: attribution!),
            ),
        ],
        if (hasCards) ...[
          const SizedBox(height: 14),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var o = 0; o < m.outfits.length; o++) ...[
                  Stack(
                    children: [
                      ChatOutfitCard(
                        outfit: m.outfits[o],
                        weather: m.weather,
                        onWear: () => onWear(o),
                      ),
                      Positioned(
                        top: 16,
                        right: 16,
                        child: _SaveButton(
                          saved: m.outfits[o].saved,
                          onTap: () => onSave(o),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 14),
                ],
                for (final look in m.looks) ...[
                  ChatLookCard(look: look),
                  const SizedBox(width: 14),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        Row(
          children: [
            _RoundAction(
              icon: m.feedback == 'up'
                  ? Icons.thumb_up
                  : Icons.thumb_up_outlined,
              label: 'Helpful',
              selected: m.feedback == 'up',
              onTap: () => onFeedback('up'),
            ),
            const SizedBox(width: 8),
            _RoundAction(
              icon: m.feedback == 'down'
                  ? Icons.thumb_down
                  : Icons.thumb_down_outlined,
              tooltip: 'Not helpful',
              selected: m.feedback == 'down',
              onTap: () => onFeedback('down'),
            ),
            const Spacer(),
            _RoundAction(
              icon: Icons.copy_rounded,
              tooltip: 'Copy',
              onTap: onCopy,
            ),
          ],
        ),
        if (latest && m.followUps.isNotEmpty && onFollowUp != null) ...[
          const SizedBox(height: 18),
          Text(
            'REFINE SELECTION',
            style: t.labelMedium?.copyWith(
              color: context.colors.inkSoft,
              letterSpacing: 1.6,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final f in m.followUps)
                ActionChip(
                  avatar: Icon(
                    Icons.auto_awesome_outlined,
                    size: 16,
                    color: context.colors.espressoDark,
                  ),
                  label: Text(f),
                  onPressed: () => onFollowUp!(f),
                  backgroundColor: context.colors.sand,
                  side: BorderSide.none,
                  shape: const StadiumBorder(),
                  labelStyle: t.labelLarge?.copyWith(
                    color: context.colors.espressoDark,
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _SaveButton extends StatelessWidget {
  const _SaveButton({required this.saved, required this.onTap});

  final bool saved;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: saved ? 'Remove from favourites' : 'Save to favourites',
    child: GestureDetector(
      onTap: onTap,
      child: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: context.colors.white.withValues(alpha: 0.94),
          shape: BoxShape.circle,
        ),
        child: Icon(
          saved ? Icons.bookmark : Icons.bookmark_add_outlined,
          size: 18,
          color: context.colors.espressoDark,
        ),
      ),
    ),
  );
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({
    required this.icon,
    required this.onTap,
    this.label,
    this.tooltip,
    this.selected = false,
  });

  final IconData icon;
  final String? label;
  final String? tooltip;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final child = Container(
      height: 40,
      padding: EdgeInsets.symmetric(horizontal: label == null ? 10 : 14),
      decoration: BoxDecoration(
        color: selected ? context.colors.sand : context.colors.ivoryWarm,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: context.colors.espressoDark),
          if (label != null) ...[
            const SizedBox(width: 6),
            Text(
              label!,
              style: t.labelLarge?.copyWith(color: context.colors.espressoDark),
            ),
          ],
        ],
      ),
    );
    return Semantics(
      button: true,
      label: label ?? tooltip,
      selected: selected,
      child: Tooltip(
        message: tooltip ?? label ?? '',
        child: GestureDetector(onTap: onTap, child: child),
      ),
    );
  }
}

class _LimitCard extends StatelessWidget {
  const _LimitCard({required this.onSeePro});

  final VoidCallback onSeePro;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: context.colors.tanFixed.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text("You've used this week's chats", style: t.titleMedium),
          const SizedBox(height: 6),
          Text(
            'Your chats reset next week. Zoura Pro has unlimited styling chats.',
            style: t.bodySmall,
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: context.colors.espressoDark,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              onPressed: onSeePro,
              child: const Text('See Zoura Pro'),
            ),
          ),
        ],
      ),
    );
  }
}
