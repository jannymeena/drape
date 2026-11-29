import 'dart:async';
import 'dart:io' show Platform;

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import '../../../shared/models/api_error.dart';
import '../../../shared/providers/network_provider.dart';
import '../../../shared/providers/session_epoch.dart';
import '../../auth/auth_controller.dart';
import '../profile_hub_service.dart';

/// The Pro products (same ids in App Store Connect and Play Console; backend
/// `store_billing_service.PRODUCTS`).
const proMonthly = 'zoura_pro_monthly';
const proAnnual = 'zoura_pro_annual';

/// One limit on the Free vs Pro screen (`GET /billing/plans`): what the
/// backend enforces on Free; Pro is unlimited.
class PlanLimit {
  const PlanLimit(this.key, this.free, this.period);

  final String
  key; // outfits | wardrobe_items | stylist_chats | buy_dont_buy | mix_and_match
  final int free;
  final String period; // week | total

  String get freeLabel => period == 'week' ? '$free per week' : '$free items';
}

final planLimitsProvider = FutureProvider.autoDispose<List<PlanLimit>>((
  ref,
) async {
  ref.watch(sessionEpochProvider);
  try {
    final r = await ref
        .read(dioProvider)
        .get<Map<String, dynamic>>('/billing/plans');
    return [
      for (final l in (r.data!['limits'] as List).cast<Map<String, dynamic>>())
        PlanLimit(l['key'] as String, l['free'] as int, l['period'] as String),
    ];
  } on DioException catch (e) {
    throw ApiException.fromDio(e);
  }
});

enum ProStoreStatus { loading, ready, unavailable, purchasing, error }

class ProStoreState {
  const ProStoreState({
    this.status = ProStoreStatus.loading,
    this.products = const {},
    this.message,
    this.justPurchased = false,
  });

  final ProStoreStatus status;

  /// Store products by id, with the store's own localized prices. Prices are
  /// never shown from anywhere else ("No fallback prices are displayed").
  final Map<String, ProductDetails> products;
  final String? message;
  final bool justPurchased;

  ProductDetails? get monthly => products[proMonthly];
  ProductDetails? get annual => products[proAnnual];

  /// "Save 23%" — the annual price against twelve monthly ones.
  int? get annualSavingPercent {
    final m = monthly, a = annual;
    if (m == null || a == null || m.rawPrice <= 0) return null;
    final pct = (1 - a.rawPrice / (m.rawPrice * 12)) * 100;
    return pct >= 1 ? pct.round() : null;
  }

  ProStoreState copyWith({
    ProStoreStatus? status,
    Map<String, ProductDetails>? products,
    String? message,
    bool? justPurchased,
  }) => ProStoreState(
    status: status ?? this.status,
    products: products ?? this.products,
    message: message,
    justPurchased: justPurchased ?? false,
  );
}

/// Buying Pro in the app. Loads the store's products; a purchase or restore
/// arriving on the purchase stream is verified by the backend
/// (`POST /billing/iap/verify`), which makes the account Pro, and only then
/// finished with the store — an unverified purchase is retried by the store
/// on the next launch rather than lost.
class ProStoreController extends StateNotifier<ProStoreState> {
  ProStoreController(this._ref) : super(const ProStoreState()) {
    _sub = _iap.purchaseStream.listen(
      _onPurchases,
      onError: (Object _) {
        state = state.copyWith(
          status: ProStoreStatus.error,
          message: 'The store connection dropped.',
        );
      },
    );
    load();
  }

  final Ref _ref;
  final _iap = InAppPurchase.instance;
  late final StreamSubscription<List<PurchaseDetails>> _sub;

  Future<void> load() async {
    state = state.copyWith(status: ProStoreStatus.loading);
    try {
      if (!await _iap.isAvailable()) {
        state = state.copyWith(
          status: ProStoreStatus.unavailable,
          message: "Couldn't reach the store. Check your connection.",
        );
        return;
      }
      final r = await _iap.queryProductDetails({proMonthly, proAnnual});
      if (r.error != null || r.productDetails.isEmpty) {
        state = state.copyWith(
          status: ProStoreStatus.error,
          message: "Couldn't load prices. Check your connection.",
        );
        return;
      }
      state = state.copyWith(
        status: ProStoreStatus.ready,
        products: {for (final p in r.productDetails) p.id: p},
      );
    } catch (_) {
      state = state.copyWith(
        status: ProStoreStatus.error,
        message: "Couldn't load prices. Check your connection.",
      );
    }
  }

  Future<void> buy(ProductDetails product) async {
    final user = _ref.read(authControllerProvider).currentUser;
    state = state.copyWith(status: ProStoreStatus.purchasing);
    try {
      await _iap.buyNonConsumable(
        purchaseParam: PurchaseParam(
          productDetails: product,
          applicationUserName: user?.id,
        ),
      );
    } catch (_) {
      state = state.copyWith(
        status: ProStoreStatus.ready,
        message: "The purchase didn't start. Try again.",
      );
    }
  }

  Future<void> restore() async {
    final user = _ref.read(authControllerProvider).currentUser;
    state = state.copyWith(status: ProStoreStatus.purchasing);
    await _iap.restorePurchases(applicationUserName: user?.id);
    // Restored purchases arrive on the stream; with none, settle back.
    await Future<void>.delayed(const Duration(seconds: 3));
    if (state.status == ProStoreStatus.purchasing) {
      state = state.copyWith(
        status: ProStoreStatus.ready,
        message: 'Nothing to restore on this account.',
      );
    }
  }

  Future<void> _onPurchases(List<PurchaseDetails> purchases) async {
    for (final p in purchases) {
      switch (p.status) {
        case PurchaseStatus.pending:
          state = state.copyWith(status: ProStoreStatus.purchasing);
        case PurchaseStatus.canceled:
          state = state.copyWith(status: ProStoreStatus.ready);
          if (p.pendingCompletePurchase) await _iap.completePurchase(p);
        case PurchaseStatus.error:
          state = state.copyWith(
            status: ProStoreStatus.ready,
            message: p.error?.message ?? 'The purchase failed.',
          );
          if (p.pendingCompletePurchase) await _iap.completePurchase(p);
        case PurchaseStatus.purchased || PurchaseStatus.restored:
          await _verify(p);
      }
    }
  }

  Future<void> _verify(PurchaseDetails p) async {
    try {
      await _ref
          .read(dioProvider)
          .post<void>(
            '/billing/iap/verify',
            data: {
              'platform': Platform.isIOS ? 'apple' : 'google',
              'product_id': p.productID,
              'token': p.verificationData.serverVerificationData,
            },
          );
      if (p.pendingCompletePurchase) await _iap.completePurchase(p);
      _ref.invalidate(profileHubProvider);
      state = state.copyWith(status: ProStoreStatus.ready, justPurchased: true);
    } on DioException catch (e) {
      // Not finished with the store: it's offered again on the next launch.
      state = state.copyWith(
        status: ProStoreStatus.ready,
        message: ApiException.fromDio(e).message,
      );
    }
  }

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}

/// Kept alive for the session so a purchase that completes after its sheet
/// closed is still verified.
final proStoreProvider =
    StateNotifierProvider<ProStoreController, ProStoreState>((ref) {
      ref.watch(sessionEpochProvider);
      return ProStoreController(ref);
    });
