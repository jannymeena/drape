import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/theme/app_palette.dart';
import 'contact_us_screen.dart';
import 'faqs_screen.dart';
import '../../../shared/widgets/sub_page_app_bar.dart';

class HelpCenterHubScreen extends StatelessWidget {
  static const path = 'help-center';
  static const name = 'profile_help_center';

  const HelpCenterHubScreen({super.key});

  /// (label, icon, FAQ topic it opens).
  static const _categories = [
    ('Getting Started', Icons.auto_awesome_outlined, 'getting_started'),
    ('Wardrobe', Icons.checkroom_outlined, 'wardrobe'),
    ('AI Styling', Icons.face_retouching_natural, 'outfits'),
    ('Billing', Icons.credit_card_outlined, 'billing'),
  ];

  static void _faqs(BuildContext context, {String? topic, String? query}) =>
      context.goNamed(
        FaqsScreen.name,
        queryParameters: {'topic': ?topic, 'q': ?query},
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.colors.ivory,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            SubPageAppBar(
              primary: false,
              title: 'Help Center', onBack: () => context.pop()),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                children: [
                  _SearchField(
                    // Searches the FAQs.
                    onSubmitted: (q) => q.trim().isEmpty
                        ? null
                        : _faqs(context, query: q.trim()),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    height: 120,
                    decoration: BoxDecoration(
                      color: context.colors.espressoDeep,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    alignment: Alignment.bottomLeft,
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      'Curation Essentials',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            color: context.colors.brandText,
                            fontStyle: FontStyle.italic,
                          ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  GridView.count(
                    crossAxisCount: 2,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    childAspectRatio: 1.6,
                    children: [
                      for (final c in _categories)
                        _CategoryCard(
                          label: c.$1,
                          icon: c.$2,
                          onTap: () => _faqs(context, topic: c.$3),
                        ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'TROUBLESHOOTING',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: context.colors.taupe,
                          letterSpacing: 1.4,
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 72,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        for (final (label, icon, q) in const [
                          ('Sync Errors', Icons.sync_problem, 'sync'),
                          ('Image Clarity', Icons.image_outlined, 'clarity'),
                          ('Login Issues', Icons.lock_outline, 'login'),
                        ]) ...[
                          _TroubleCard(
                            label: label,
                            icon: icon,
                            onTap: () =>
                                _faqs(context, topic: 'technical', query: q),
                          ),
                          const SizedBox(width: 10),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  _StillNeedHelpCard(
                    onContact: () => context.goNamed(ContactUsScreen.name),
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

class _SearchField extends StatelessWidget {
  const _SearchField({required this.onSubmitted});

  final ValueChanged<String> onSubmitted;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 52,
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
              textInputAction: TextInputAction.search,
              onSubmitted: onSubmitted,
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintText: 'How can we help you today?',
                hintStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: context.colors.taupe,
                    ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoryCard extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  const _CategoryCard({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.colors.ivoryWarm,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: context.colors.white,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(icon, color: context.colors.espresso, size: 18),
              ),
              Text(label, style: Theme.of(context).textTheme.titleSmall),
            ],
          ),
        ),
      ),
    );
  }
}

class _TroubleCard extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  const _TroubleCard({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.colors.sageDim.withValues(alpha: 0.4),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: 130,
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(icon, color: context.colors.sage, size: 18),
              Text(label, style: Theme.of(context).textTheme.titleSmall),
            ],
          ),
        ),
      ),
    );
  }
}

class _StillNeedHelpCard extends StatelessWidget {
  final VoidCallback onContact;
  const _StillNeedHelpCard({required this.onContact});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: context.colors.espresso,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Text(
            'Still need help?',
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  color: context.colors.brandText,
                  fontStyle: FontStyle.italic,
                ),
          ),
          const SizedBox(height: 6),
          Text(
            'Our master stylists are available for 1-on-1 consultations to perfect your digital wardrobe.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: context.colors.brandText.withValues(alpha: 0.75),
                ),
          ),
          const SizedBox(height: 16),
          Material(
            color: context.colors.gold,
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
              onTap: onContact,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                child: Text(
                  'Contact Stylist',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: context.colors.espressoDark,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
