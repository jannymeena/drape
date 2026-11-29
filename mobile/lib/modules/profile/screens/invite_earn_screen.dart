import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../shared/models/api_error.dart';
import '../../../shared/providers/network_provider.dart';
import '../../../shared/providers/session_epoch.dart';
import '../../../shared/theme/app_colors.dart';
import '../../../shared/widgets/drape_toast.dart';
import '../profile_labels.dart';
import '../widgets/hub_widgets.dart';

/// `GET /referrals`.
class ReferralFriend {
  const ReferralFriend({
    required this.name,
    required this.joinedAt,
    required this.activated,
    required this.itemsToGo,
  });

  final String name;
  final DateTime joinedAt;
  final bool activated;
  final int itemsToGo;
}

class ReferralProgress {
  const ReferralProgress({
    required this.code,
    required this.link,
    required this.activated,
    required this.goal,
    required this.inCycle,
    required this.rewardsGranted,
    required this.activationItems,
    required this.friends,
    this.proGrantedUntil,
  });

  final String code;
  final String link;
  final int activated;
  final int goal;
  final int inCycle;
  final int rewardsGranted;
  final int activationItems;
  final DateTime? proGrantedUntil;
  final List<ReferralFriend> friends;

  /// Just completed a set of [goal]: show the reward state.
  bool get justEarned => rewardsGranted > 0 && inCycle == 0 && activated > 0;

  factory ReferralProgress.fromJson(Map<String, dynamic> j) => ReferralProgress(
    code: j['code'] as String,
    link: j['link'] as String,
    activated: j['activated'] as int,
    goal: j['goal'] as int,
    inCycle: j['in_cycle'] as int,
    rewardsGranted: j['rewards_granted'] as int,
    activationItems: j['activation_items'] as int? ?? 5,
    proGrantedUntil: DateTime.tryParse(
      j['pro_granted_until'] as String? ?? '',
    )?.toLocal(),
    friends: [
      for (final f in (j['friends'] as List).cast<Map<String, dynamic>>())
        ReferralFriend(
          name: f['name'] as String,
          joinedAt: DateTime.parse(f['joined_at'] as String).toLocal(),
          activated: f['activated'] as bool,
          itemsToGo: f['items_to_go'] as int,
        ),
    ],
  );
}

final referralProgressProvider = FutureProvider.autoDispose<ReferralProgress>((
  ref,
) async {
  ref.watch(sessionEpochProvider);
  try {
    final r = await ref
        .read(dioProvider)
        .get<Map<String, dynamic>>('/referrals');
    return ReferralProgress.fromJson(r.data!);
  } on DioException catch (e) {
    throw ApiException.fromDio(e);
  }
});

/// Invite & Earn (`handoff/Profile_Settings/invite_and_earn_*`): the link and
/// code, progress to the next free month, sharing, and the friends who
/// joined. Three states: no friends yet, in progress, reward earned.
class InviteEarnScreen extends ConsumerWidget {
  static const path = 'invite';
  static const name = 'profile_invite_earn';

  const InviteEarnScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(referralProgressProvider);
    return Scaffold(
      backgroundColor: AppColors.ivory,
      appBar: AppBar(
        backgroundColor: AppColors.ivory,
        surfaceTintColor: Colors.transparent,
        title: Text(
          'Invite and Earn',
          style: HubText.title(context).copyWith(fontSize: 17),
        ),
      ),
      body: async.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: AppColors.espresso),
        ),
        error: (e, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                e is ApiException ? e.message : "Couldn't load your invites.",
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => ref.invalidate(referralProgressProvider),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
        data: (p) => RefreshIndicator(
          onRefresh: () => ref.refresh(referralProgressProvider.future),
          child: _Body(p: p),
        ),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.p});

  final ReferralProgress p;

  String get _message =>
      'I style my outfits with Zoura — join with my link and we both get closer to a free month of Pro: ${p.link}';

  Future<void> _copy(BuildContext context, String text, String what) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (context.mounted) showDrapeToast(context, '$what copied to clipboard');
  }

  Future<void> _launch(BuildContext context, Uri uri) async {
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      await SharePlus.instance.share(ShareParams(text: _message));
    }
  }

  @override
  Widget build(BuildContext context) {
    final shown = p.justEarned ? p.goal : p.inCycle;
    final text = Uri.encodeComponent(_message);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        if (p.justEarned) ...[
          _RewardBanner(until: p.proGrantedUntil),
          const SizedBox(height: 16),
        ] else ...[
          Text(
            'Invite friends. Earn a month of Pro.',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 6),
          Text(
            'When ${p.goal} friends join with your link and get started, you unlock 1 free month of Pro.',
            style: HubText.subtitle(context).copyWith(fontSize: 13),
          ),
          const SizedBox(height: 16),
        ],
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.white,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '$shown of ${p.goal}',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      p.justEarned ? 'Goal achieved' : 'friends activated',
                      style: HubText.subtitle(context).copyWith(fontSize: 13),
                    ),
                  ),
                  if (shown > 0)
                    Text(
                      p.justEarned
                          ? 'Complete'
                          : '${(shown * 100 / p.goal).round()}% complete',
                      style: HubText.title(
                        context,
                      ).copyWith(fontSize: 12, color: AppColors.espressoDark),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  for (var i = 0; i < p.goal; i++) ...[
                    if (i > 0) const SizedBox(width: 6),
                    Expanded(
                      child: Container(
                        height: 6,
                        decoration: BoxDecoration(
                          color: i < shown
                              ? AppColors.espresso
                              : AppColors.sand,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              Text(
                p.justEarned
                    ? 'The counter starts again at 0 of ${p.goal}. Keep sharing to stack more free months.'
                    : 'Activated means they joined with your link and added ${p.activationItems} items to their wardrobe.',
                style: HubText.subtitle(context),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _LinkBox(link: p.link, onCopy: () => _copy(context, p.link, 'Link')),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              'Or share your code: ',
              style: HubText.subtitle(context).copyWith(fontSize: 13),
            ),
            Text(
              p.code,
              style: HubText.title(
                context,
              ).copyWith(fontSize: 15, letterSpacing: 1.5),
            ),
            TextButton(
              onPressed: () => _copy(context, p.code, 'Code'),
              child: const Text('Copy Code'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 52,
          child: FilledButton.icon(
            onPressed: () =>
                SharePlus.instance.share(ShareParams(text: _message)),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.espressoDark,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            icon: const Icon(Icons.ios_share),
            label: Text(p.justEarned ? 'Keep Inviting Friends' : 'Share Link'),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            _ShareChannel(
              icon: Icons.sms_outlined,
              label: 'Messages',
              onTap: () => _launch(context, Uri.parse('sms:?body=$text')),
            ),
            _ShareChannel(
              icon: Icons.chat_outlined,
              label: 'WhatsApp',
              onTap: () =>
                  _launch(context, Uri.parse('https://wa.me/?text=$text')),
            ),
            _ShareChannel(
              icon: Icons.mail_outline,
              label: 'Email',
              onTap: () => _launch(
                context,
                Uri.parse(
                  'mailto:?subject=${Uri.encodeComponent('Join me on Zoura')}&body=$text',
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        Row(
          children: [
            Expanded(
              child: Text(
                p.friends.isEmpty
                    ? 'Your friends'
                    : 'Your friends (${p.friends.length})',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
            ),
            if (p.activated > 0)
              HubPill('${p.activated} activated', positive: true),
          ],
        ),
        const SizedBox(height: 10),
        if (p.friends.isEmpty)
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppColors.ivoryDim,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              children: [
                const Icon(
                  Icons.group_add_outlined,
                  size: 32,
                  color: AppColors.taupe,
                ),
                const SizedBox(height: 8),
                Text(
                  'No friends yet',
                  style: HubText.title(context).copyWith(fontSize: 15),
                ),
                const SizedBox(height: 4),
                Text(
                  'Share your link to get started. When friends add ${p.activationItems} items, your progress fills up here.',
                  textAlign: TextAlign.center,
                  style: HubText.subtitle(context),
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () => _copy(context, p.link, 'Link'),
                  child: const Text('Copy My Link'),
                ),
              ],
            ),
          )
        else
          HubSection(
            title: 'Friends',
            children: [
              for (final f in p.friends)
                HubRow(
                  icon: Icons.person_outline,
                  title: f.name,
                  subtitle: _joined(f.joinedAt),
                  trailing: f.activated
                      ? const HubPill('Activated', positive: true)
                      : HubPill(
                          'Joined, ${f.itemsToGo} more ${f.itemsToGo == 1 ? 'item' : 'items'}',
                        ),
                ),
            ],
          ),
        const SizedBox(height: 20),
        Text(
          'One free month per ${p.goal} activated friends. Rewards are added to your account automatically.',
          textAlign: TextAlign.center,
          style: HubText.subtitle(context),
        ),
        TextButton(
          onPressed: () => launchUrl(
            Uri.parse('https://zoura.style/referral-terms'),
            mode: LaunchMode.externalApplication,
          ),
          child: const Text('Full terms'),
        ),
      ],
    );
  }

  String _joined(DateTime at) {
    final days = DateTime.now().difference(at).inDays;
    if (days <= 0) return 'Joined today';
    if (days == 1) return 'Joined yesterday';
    if (days < 7) return 'Joined $days days ago';
    if (days < 30) {
      return 'Joined ${days ~/ 7} week${days >= 14 ? 's' : ''} ago';
    }
    return 'Joined ${ProfileLabels.lastChanged(at)!.replaceFirst('Last changed ', '')}';
  }
}

class _RewardBanner extends StatelessWidget {
  const _RewardBanner({required this.until});

  final DateTime? until;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        colors: [AppColors.espressoDark, AppColors.espresso],
      ),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.workspace_premium, color: AppColors.gold, size: 28),
        const SizedBox(height: 8),
        Text(
          'You earned 1 month of Pro!',
          style: Theme.of(
            context,
          ).textTheme.headlineSmall?.copyWith(color: AppColors.white),
        ),
        const SizedBox(height: 4),
        Text(
          until == null
              ? 'Added to your account.'
              : 'Pro active until ${until!.year}-${until!.month.toString().padLeft(2, '0')}-${until!.day.toString().padLeft(2, '0')} · added to your account',
          style: const TextStyle(color: AppColors.brandText),
        ),
      ],
    ),
  );
}

class _LinkBox extends StatelessWidget {
  const _LinkBox({required this.link, required this.onCopy});

  final String link;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
    decoration: BoxDecoration(
      color: AppColors.ivoryWarm,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      children: [
        const Icon(Icons.link, size: 18, color: AppColors.espressoDark),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            link.replaceFirst(RegExp(r'^https?://'), ''),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: HubText.title(context),
          ),
        ),
        TextButton(onPressed: onCopy, child: const Text('Copy')),
      ],
    ),
  );
}

class _ShareChannel extends StatelessWidget {
  const _ShareChannel({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Expanded(
    child: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: const BoxDecoration(
                color: AppColors.sand,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: AppColors.espressoDark, size: 20),
            ),
            const SizedBox(height: 4),
            Text(label, style: HubText.subtitle(context)),
          ],
        ),
      ),
    ),
  );
}
