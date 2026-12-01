import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/theme/app_palette.dart';
import '../../../shared/widgets/drape_button.dart';
import '../widgets/faq_accordion.dart';
import 'contact_us_screen.dart';
import '../../../shared/widgets/sub_page_app_bar.dart';

/// FAQs: topic pills (All + one per group) and a search over questions and
/// answers. Opened from the Help Centre — on a topic (`?topic=billing`) or a
/// search (`?q=…`) — and from Contact Us.
class FaqsScreen extends StatefulWidget {
  static const path = 'faqs';
  static const name = 'profile_faqs';

  const FaqsScreen({super.key, this.topic, this.query});

  /// A [faqTopics] key to open on; null = All.
  final String? topic;

  /// Search text to open with.
  final String? query;

  @override
  State<FaqsScreen> createState() => _FaqsScreenState();
}

/// The FAQ topics: (key, pill label, group).
const faqTopics = <(String, String, FaqGroup)>[
  (
    'getting_started',
    'Getting started',
    FaqGroup(
      title: 'Getting Started',
      icon: Icons.flag_outlined,
      items: [
        FaqItem(
          'How do I add items to my wardrobe?',
          'In the Wardrobe tab, tap + and scan with your camera, upload '
              'photos (several at once), or enter a piece by hand. You can '
              'edit its details and add photos later from the piece itself.',
        ),
        FaqItem(
          'What measurements do I need to provide?',
          'Five: height, shoulders, chest, waist and hips. Weight, inseam '
              'and thigh are optional. Add them in Profile → Measurements. '
              'Turn on "Use my measurements for fit" there to let your '
              'outfits and stylist use a rough shape — never your numbers.',
        ),
        FaqItem(
          'Can I use Zoura on more than one device?',
          'Yes. Your wardrobe, outfits and settings live in your account, '
              'so they show up wherever you sign in.',
        ),
      ],
    ),
  ),
  (
    'wardrobe',
    'Wardrobe',
    FaqGroup(
      title: 'Wardrobe',
      icon: Icons.checkroom_outlined,
      items: [
        FaqItem(
          'How does the scanner tag items?',
          'It recognises the category, colour and formality from the photo '
              'and fills them in; you can change anything before saving.',
        ),
        FaqItem(
          'What is the starter wardrobe?',
          'Until you\'ve added enough of your own clothes, your outfits '
              'borrow from a set of starter pieces, marked STARTER. They '
              'can\'t be edited, and you can remove any you don\'t like.',
        ),
      ],
    ),
  ),
  (
    'outfits',
    'Outfits',
    FaqGroup(
      title: 'Outfits and Stylist',
      icon: Icons.auto_awesome_outlined,
      items: [
        FaqItem(
          'How are my daily outfits chosen?',
          'Zoura looks at the weather, the plan you set for the day, what '
              'you\'ve worn recently and your style profile.',
        ),
        FaqItem(
          'How many stylist chats do I get?',
          'Free accounts get 25 chats a week; a chat counts once the '
              'stylist has answered. Pro is unlimited.',
        ),
      ],
    ),
  ),
  (
    'shopping',
    'Shopping',
    FaqGroup(
      title: 'Buy or Skip and Shopping',
      icon: Icons.shopping_bag_outlined,
      items: [
        FaqItem(
          'What is Buy or Skip?',
          'A check before you spend: snap or upload a photo of a piece, or '
              'paste a product link, and Zoura weighs it against your '
              'wardrobe — colour, what it pairs with and cost per wear. '
              'Free accounts get 5 checks a week.',
        ),
      ],
    ),
  ),
  (
    'billing',
    'Billing',
    FaqGroup(
      title: 'Subscription and Billing',
      icon: Icons.receipt_long_outlined,
      items: [
        FaqItem(
          'How do I change or cancel my plan?',
          'Pro is billed through the App Store or Google Play. Tap '
              'Profile → Subscription to open your store\'s subscription '
              'settings, where you can switch plans or cancel.',
        ),
        FaqItem(
          'Can I get Pro for free?',
          'Yes — invite friends from Profile → Invite friends. Every 10 '
              'friends who add 5 pieces of their own earn you a free month.',
        ),
      ],
    ),
  ),
  (
    'privacy',
    'Privacy',
    FaqGroup(
      title: 'Privacy and Data',
      icon: Icons.shield_outlined,
      items: [
        FaqItem(
          'Where is my data stored?',
          'All data is stored encrypted in Canada (AWS ca-central-1) in '
              'compliance with PIPEDA. We never sell your data.',
        ),
      ],
    ),
  ),
  (
    'technical',
    'Troubleshooting',
    FaqGroup(
      title: 'Troubleshooting',
      icon: Icons.build_outlined,
      items: [
        FaqItem(
          'My changes aren\'t showing (sync errors)',
          'Pull down on the Wardrobe, Shop or Stylist page to refresh. '
              'Offline, the app shows what\'s saved on your phone and '
              'catches up once you\'re back online.',
        ),
        FaqItem(
          'My photo looks unclear (image clarity)',
          'New photos are cleaned up in the background — a minute or so — '
              'and the card updates on its own. For the best result, shoot '
              'in good light against a plain background.',
        ),
        FaqItem(
          'I can\'t sign in (login issues)',
          'Use "Forgot password?" on the sign-in screen to get a reset '
              'link. If you signed up with Apple or Google, sign in with '
              'that same option.',
        ),
        FaqItem(
          'The scanner is not detecting my item',
          'Ensure good lighting and a plain background. If it still '
              'struggles, use Manual Entry instead.',
        ),
      ],
    ),
  ),
];

class _FaqsScreenState extends State<FaqsScreen> {
  late String? _topic = faqTopics.any((t) => t.$1 == widget.topic)
      ? widget.topic
      : null;
  late final _search = TextEditingController(text: widget.query ?? '');

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// The groups to show: the chosen topic (or all), each cut down to the
  /// questions matching the search; empty groups drop out.
  List<FaqGroup> get _shown {
    final q = _search.text.trim().toLowerCase();
    return [
      for (final (key, _, g) in faqTopics)
        if (_topic == null || _topic == key)
          FaqGroup(
            title: g.title,
            icon: g.icon,
            items: [
              for (final i in g.items)
                if (q.isEmpty ||
                    i.question.toLowerCase().contains(q) ||
                    i.answer.toLowerCase().contains(q))
                  i,
            ],
          ),
    ].where((g) => g.items.isNotEmpty).toList();
  }

  @override
  Widget build(BuildContext context) {
    final groups = _shown;
    final searching = _search.text.trim().isNotEmpty;
    final pills = <(String?, String)>[
      (null, 'All'),
      for (final (key, label, _) in faqTopics) (key, label),
    ];
    return Scaffold(
      backgroundColor: context.colors.ivory,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            SubPageAppBar(
              primary: false,
              title: 'FAQs',
              onBack: () => context.pop(),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                children: [
                  _HeroBanner(),
                  const SizedBox(height: 16),
                  _SearchField(
                    controller: _search,
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 36,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: pills.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (_, i) => _CategoryPill(
                        label: pills[i].$2,
                        selected: pills[i].$1 == _topic,
                        onTap: () => setState(() => _topic = pills[i].$1),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (groups.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Text(
                        'No answers for “${_search.text.trim()}”.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                  for (final (i, g) in groups.indexed)
                    FaqAccordion(
                      // Rebuilt when the filter changes, so a search or a
                      // single topic opens its answers.
                      key: ValueKey('${g.title}|$_topic|${_search.text}'),
                      group: g,
                      initiallyExpanded:
                          searching || _topic != null || i == 0,
                    ),
                  const SizedBox(height: 16),
                  Center(
                    child: Text(
                      "Can't find what you're looking for?",
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                  const SizedBox(height: 12),
                  DrapeButton(
                    label: 'Contact Support',
                    onPressed: () => context.goNamed(ContactUsScreen.name),
                    leading: Icon(
                      Icons.mail_outline,
                      color: context.colors.onAccent,
                      size: 18,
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

class _HeroBanner extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      height: 100,
      decoration: BoxDecoration(
        color: context.colors.espressoDeep,
        borderRadius: BorderRadius.circular(14),
      ),
      alignment: Alignment.bottomLeft,
      padding: const EdgeInsets.all(16),
      child: Text(
        'Atelier Assistance',
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: context.colors.brandText,
              fontStyle: FontStyle.italic,
            ),
      ),
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({required this.controller, required this.onChanged});

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: context.colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.colors.taupeSoft.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          Icon(Icons.search, color: context.colors.taupe, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: controller,
              onChanged: onChanged,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintText: 'Search FAQs...',
                hintStyle: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: context.colors.taupe),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoryPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _CategoryPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? context.colors.espresso : context.colors.tanFixed,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Center(
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: selected ? context.colors.onAccent : context.colors.inkSoft,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
        ),
      ),
    );
  }
}
