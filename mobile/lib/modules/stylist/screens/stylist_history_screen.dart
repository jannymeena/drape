import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/models/api_error.dart';
import '../../../shared/theme/app_palette.dart';
import '../stylist_service.dart';
import '../widgets/chat_cards.dart' show StylistMark;
import '../widgets/stylist_widgets.dart';
import 'stylist_chat_screen.dart';

/// Earlier Stylist chats, newest first.
class StylistHistoryScreen extends ConsumerWidget {
  static const path = 'history';
  static const name = 'stylist_history';

  const StylistHistoryScreen({super.key});

  static String ago(DateTime when, {DateTime? now}) {
    final delta = (now ?? DateTime.now()).difference(when);
    if (delta.inMinutes < 60) return '${delta.inMinutes.clamp(1, 59)}m ago';
    if (delta.inHours < 24) return '${delta.inHours}h ago';
    if (delta.inDays == 1) return 'Yesterday';
    return '${delta.inDays}d ago';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(chatHistoryProvider);
    final t = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: context.colors.ivory,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const StylistHeader(title: 'Chat history'),
            Expanded(
              child: async.when(
                loading: () => Center(
                  child: CircularProgressIndicator(color: context.colors.espresso),
                ),
                error: (e, _) => Center(
                  child: Text(
                    e is ApiException
                        ? e.message
                        : "We couldn't load your chats.",
                    style: t.bodyMedium,
                  ),
                ),
                data: (chats) => chats.isEmpty
                    ? Center(
                        child: Text(
                          'No chats yet — ask your stylist anything.',
                          style: t.bodyMedium,
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                        itemCount: chats.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (_, i) {
                          final c = chats[i];
                          final last = c.messages.isEmpty
                              ? ''
                              : c.messages.last.content;
                          return Material(
                            color: context.colors.white,
                            borderRadius: BorderRadius.circular(18),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(18),
                              onTap: () => context.pushNamed(
                                StylistChatScreen.name,
                                extra: StylistChatArgs(conversationId: c.id),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Row(
                                  children: [
                                    const StylistMark(),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            c.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: t.titleSmall,
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            last,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: t.bodySmall?.copyWith(
                                              color: context.colors.inkSoft,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        Text(
                                          ago(c.updatedAt),
                                          style: t.labelSmall?.copyWith(
                                            color: context.colors.taupe,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        // From the weekly chat allowance.
                                        Text(
                                          c.chatsUsed == 1
                                              ? '1 chat'
                                              : '${c.chatsUsed} chats',
                                          style: t.labelSmall?.copyWith(
                                            color: context.colors.espresso,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
