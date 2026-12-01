import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/theme/app_palette.dart';
import '../../../shared/theme/app_typography.dart';
import '../buy_check_flow.dart';
import '../pick_photo.dart';
import '../stylist_service.dart';
import '../widgets/stylist_widgets.dart';

/// The link as something we can check, or null: http(s) with a host;
/// a bare "shop.com/…" gets https.
String? validProductLink(String raw) {
  var s = raw.trim();
  if (s.isEmpty || s.contains(' ')) return null;
  if (!s.startsWith('http://') && !s.startsWith('https://')) s = 'https://$s';
  final u = Uri.tryParse(s);
  if (u == null || u.host.isEmpty || !u.host.contains('.')) return null;
  return s;
}

/// "Paste a product link" (`handoff/Stylist_Tab/buy_or_don_t_buy_paste_
/// product_link`): we read the shop's page (name, photo, price) and judge
/// it. A page we can't read costs nothing and offers a screenshot instead.
class BuyCheckLinkScreen extends ConsumerStatefulWidget {
  static const path = 'link';
  static const name = 'stylist_buy_check_link';

  const BuyCheckLinkScreen({super.key});

  @override
  ConsumerState<BuyCheckLinkScreen> createState() => _BuyCheckLinkScreenState();
}

class _BuyCheckLinkScreenState extends ConsumerState<BuyCheckLinkScreen> {
  final _url = TextEditingController();
  String? _copied;

  /// Set when the last link couldn't be read (blocked / login wall …).
  String? _unreadable;

  @override
  void initState() {
    super.initState();
    _url.addListener(() => setState(() {}));
    _readClipboard();
  }

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _readClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (mounted && text != null && validProductLink(text) != null) {
      setState(() => _copied = text);
    }
  }

  static String _short(String url) {
    final u = Uri.tryParse(url);
    if (u == null) return url;
    final s = '${u.host.replaceFirst('www.', '')}${u.path}';
    return s.length > 40 ? '${s.substring(0, 40)}…' : s;
  }

  Future<void> _check() async {
    final link = validProductLink(_url.text);
    if (link == null) return;
    FocusScope.of(context).unfocus();
    setState(() => _unreadable = null);
    final err = await runBuyCheck(
      context,
      ref,
      (s) => s.buyCheckLink(link),
      label: 'Reading the product page…',
    );
    if (err == null || !mounted) return;
    if (const {
      'blocked',
      'unreadable',
      'no_image',
      'invalid_url',
    }.contains(err.code)) {
      setState(() => _unreadable = err.message);
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(err.message)));
    }
  }

  Future<void> _screenshot() async {
    final (outcome, photo) = await pickStylistPhoto(context);
    if (!mounted || photo == null) {
      if (outcome == PhotoPick.denied && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Allow photo access in Settings to upload a screenshot.',
            ),
          ),
        );
      }
      return;
    }
    final err = await runBuyCheck(context, ref, (s) => s.buyCheckPhoto(photo));
    if (err != null && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(err.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final home = ref.watch(stylistHomeProvider).valueOrNull;
    final left = home == null || home.isPro ? null : home.buyChecks.remaining;
    final ready = validProductLink(_url.text) != null;
    return Scaffold(
      backgroundColor: context.colors.ivory,
      body: SafeArea(
        child: Column(
          children: [
            const StylistHeader(title: 'Paste a link'),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                children: [
                  Row(
                    children: [
                      StylistPill(
                        'Stylist Smart Check',
                        icon: Icons.eco_outlined,
                        color: context.colors.sageDim,
                        ink: context.colors.sage,
                      ),
                      const Spacer(),
                      if (left != null) StylistPill('$left free checks left'),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Check an online find',
                    style: AppTypography.greeting(context).copyWith(fontSize: 28),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Paste any product link. Zoura checks how it pairs with '
                    '${home == null ? 'your wardrobe' : 'your ${home.wardrobeCount} wardrobe pieces'} '
                    'before you buy.',
                    style: t.bodyLarge?.copyWith(color: context.colors.inkSoft),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Text(
                        'PRODUCT LINK',
                        style: t.labelMedium?.copyWith(
                          color: context.colors.inkSoft,
                          letterSpacing: 1.6,
                        ),
                      ),
                      const Spacer(),
                      Icon(
                        Icons.lock_outline,
                        size: 14,
                        color: context.colors.sage,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Private check',
                        style: t.labelMedium?.copyWith(color: context.colors.sage),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _url,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    textInputAction: TextInputAction.go,
                    onSubmitted: (_) => _check(),
                    decoration: InputDecoration(
                      hintText: 'https://shop.example.com/…',
                      prefixIcon: Icon(
                        Icons.link,
                        color: context.colors.espressoDark,
                      ),
                      suffixIcon: _url.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear',
                              icon: Icon(
                                Icons.cancel_outlined,
                                color: context.colors.inkSoft,
                              ),
                              onPressed: _url.clear,
                            ),
                      filled: true,
                      fillColor: context.colors.white,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(18),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  if (_copied != null && _url.text != _copied) ...[
                    const SizedBox(height: 10),
                    Material(
                      color: context.colors.ivoryWarm,
                      borderRadius: BorderRadius.circular(16),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () => _url.text = _copied!,
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            children: [
                              Icon(
                                Icons.content_paste,
                                size: 18,
                                color: context.colors.espresso,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text.rich(
                                  TextSpan(
                                    children: [
                                      const TextSpan(
                                        text: 'Paste copied: ',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      TextSpan(text: _short(_copied!)),
                                    ],
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: t.bodySmall?.copyWith(
                                    color: context.colors.espressoDark,
                                  ),
                                ),
                              ),
                              Icon(
                                Icons.arrow_forward,
                                size: 18,
                                color: context.colors.espressoDark,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: context.colors.ivoryDim,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.check_circle_outline,
                          size: 18,
                          color: context.colors.sage,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Works with most online shops. We read the product’s '
                            'name, photo and price from the page.',
                            style: t.bodySmall?.copyWith(
                              color: context.colors.inkSoft,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
                    decoration: BoxDecoration(
                      color: _unreadable != null
                          ? context.colors.tanFixed.withValues(alpha: 0.5)
                          : context.colors.ivoryWarm,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.screenshot_outlined,
                          color: context.colors.espresso,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _unreadable == null
                                    ? 'Link behind a login or blocked?'
                                    : "We couldn't read that page",
                                style: t.titleSmall,
                              ),
                              Text(
                                _unreadable == null
                                    ? 'Upload a screenshot instead.'
                                    : '$_unreadable No check used — try a screenshot.',
                                style: t.bodySmall?.copyWith(
                                  color: context.colors.inkSoft,
                                ),
                              ),
                            ],
                          ),
                        ),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: context.colors.white,
                            foregroundColor: context.colors.espressoDark,
                            shape: const StadiumBorder(),
                          ),
                          onPressed: _screenshot,
                          child: const Text('Upload'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Column(
                children: [
                  SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: context.colors.espressoDark,
                        disabledBackgroundColor: context.colors.sand,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                      ),
                      onPressed: ready ? _check : null,
                      icon: const Icon(Icons.auto_awesome),
                      label: const Text('Check It'),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Takes a few seconds. Checked against your own wardrobe.',
                    style: t.bodySmall?.copyWith(color: context.colors.taupe),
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
