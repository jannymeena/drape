import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/models/api_error.dart';
import '../../shared/providers/analytics_provider.dart';
import '../../shared/services/analytics/analytics_events.dart';
import '../../shared/services/location_service.dart';
import '../today/models/today_dashboard.dart' show WeatherAttribution;
import '../wardrobe/image_pick.dart';
import 'models/stylist.dart';
import 'stylist_service.dart';

/// A question on its way (or kept as a draft after a failed send).
class PendingTurn {
  const PendingTurn(this.question, {this.photo});

  final String question;
  final PickedImage? photo;
}

class ChatState {
  const ChatState({
    this.conversationId,
    this.messages = const [],
    this.pending,
    this.thinking = false,
    this.loading = false,
    this.offline = false,
    this.error,
    this.limitReached = false,
    this.usage,
    this.attribution,
  });

  final String? conversationId;
  final List<ChatMessage> messages;
  final PendingTurn? pending;

  /// Waiting for the stylist's answer to [pending].
  final bool thinking;

  /// Loading an earlier conversation.
  final bool loading;

  /// The last send failed: no connection ([offline]) or another error
  /// ([error]). [pending] is kept so it can be sent again.
  final bool offline;
  final String? error;

  /// Out of chats this week (429).
  final bool limitReached;
  final UsageCounters? usage;
  final WeatherAttribution? attribution;

  bool get failed => offline || error != null;

  ChatState copyWith({
    String? conversationId,
    List<ChatMessage>? messages,
    PendingTurn? Function()? pending,
    bool? thinking,
    bool? loading,
    bool? offline,
    String? Function()? error,
    bool? limitReached,
    UsageCounters? usage,
    WeatherAttribution? attribution,
  }) => ChatState(
    conversationId: conversationId ?? this.conversationId,
    messages: messages ?? this.messages,
    pending: pending != null ? pending() : this.pending,
    thinking: thinking ?? this.thinking,
    loading: loading ?? this.loading,
    offline: offline ?? this.offline,
    error: error != null ? error() : this.error,
    limitReached: limitReached ?? this.limitReached,
    usage: usage ?? this.usage,
    attribution: attribution ?? this.attribution,
  );
}

/// One stylist conversation: sends a question (one call per turn, with the
/// weather where the user is), keeps it as a draft when the send fails,
/// and applies Wear This / Save / feedback in place.
class ChatController extends StateNotifier<ChatState> {
  ChatController(this._ref, {String? conversationId})
    : super(
        ChatState(
          conversationId: conversationId,
          loading: conversationId != null,
        ),
      ) {
    if (conversationId != null) _load(conversationId);
  }

  final Ref _ref;
  DeviceCoords? _coords;
  bool _askedCoords = false;

  StylistService get _service => _ref.read(stylistServiceProvider);

  Future<void> _load(String id) async {
    try {
      final c = await _service.conversation(id);
      if (!mounted) return;
      _apply(c);
      state = state.copyWith(loading: false);
    } on ApiException catch (e) {
      if (!mounted) return;
      state = state.copyWith(loading: false, error: () => e.message);
    }
  }

  void _apply(ChatConversation c) {
    state = state.copyWith(
      conversationId: c.id,
      messages: c.messages,
      usage: c.usage,
      attribution: c.weatherAttribution,
    );
  }

  Future<DeviceCoords?> _location() async {
    if (_askedCoords) return _coords;
    _askedCoords = true;
    return _coords = await _ref.read(chatLocationProvider)();
  }

  Future<void> send(String question, {PickedImage? photo}) async {
    final q = question.trim();
    if (q.isEmpty || state.thinking || state.limitReached) return;
    state = state.copyWith(
      pending: () => PendingTurn(q, photo: photo),
      thinking: true,
      offline: false,
      error: () => null,
    );
    // Length only — never the question text (free-form user input).
    _ref.read(analyticsProvider).capture(
      AnalyticsEvents.aiStyleAdvisorQuestionAsked,
      {'question_length': q.length, 'photo': photo != null},
    );
    final at = await _location();
    try {
      final c = await _service.ask(
        q,
        conversationId: state.conversationId,
        photo: photo,
        lat: at?.lat,
        lon: at?.lon,
      );
      if (!mounted) return;
      _apply(c);
      state = state.copyWith(pending: () => null, thinking: false);
      _ref.invalidate(chatHistoryProvider);
      _ref.invalidate(stylistHomeProvider);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.statusCode == 429) {
        _ref
            .read(analyticsProvider)
            .capture(AnalyticsEvents.aiAdvisorLimitReached);
        state = state.copyWith(thinking: false, limitReached: true);
        return;
      }
      final offline = e.code == 'network' || e.code == 'timeout';
      state = state.copyWith(
        thinking: false,
        offline: offline,
        error: () => offline ? null : e.message,
      );
    }
  }

  /// Send the kept draft again.
  Future<void> retry() async {
    final p = state.pending;
    if (p == null) return;
    await send(p.question, photo: p.photo);
  }

  /// Drop the kept draft (after a failed send).
  void discardDraft() {
    state = state.copyWith(
      pending: () => null,
      offline: false,
      error: () => null,
    );
  }

  void _replace(int index, ChatMessage m) {
    final list = [...state.messages];
    list[index] = m;
    state = state.copyWith(messages: list);
  }

  /// Helpful / not helpful; tapping the same one again clears it.
  Future<void> feedback(int index, String value) async {
    final id = state.conversationId;
    if (id == null) return;
    final before = state.messages[index];
    final next = before.feedback == value ? null : value;
    _replace(index, before.copyWith(feedback: () => next));
    try {
      await _service.feedback(id, index, next);
    } on ApiException {
      if (mounted) _replace(index, before);
      rethrow;
    }
  }

  ChatOutfit _outfit(int index, int outfit) =>
      state.messages[index].outfits[outfit];

  void _setOutfit(int index, int outfit, ChatOutfit o) {
    final m = state.messages[index];
    final outfits = [...m.outfits];
    outfits[outfit] = o;
    _replace(index, m.copyWith(outfits: outfits));
  }

  /// "Wear This": logs it as worn today.
  Future<void> wear(int index, int outfit) async {
    final id = state.conversationId;
    if (id == null) return;
    final before = _outfit(index, outfit);
    _setOutfit(index, outfit, before.copyWith(worn: true));
    try {
      final outfitId = await _service.wear(id, index, outfit);
      if (mounted) {
        _setOutfit(
          index,
          outfit,
          _outfit(index, outfit).copyWith(outfitId: outfitId),
        );
      }
    } on ApiException {
      if (mounted) _setOutfit(index, outfit, before);
      rethrow;
    }
  }

  /// Save ↔ unsave to favourites. Returns whether it's now saved.
  Future<bool> save(int index, int outfit) async {
    final id = state.conversationId;
    if (id == null) return false;
    final before = _outfit(index, outfit);
    _setOutfit(index, outfit, before.copyWith(saved: !before.saved));
    try {
      final (outfitId, saved) = await _service.save(id, index, outfit);
      if (mounted) {
        _setOutfit(
          index,
          outfit,
          _outfit(index, outfit).copyWith(outfitId: outfitId, saved: saved),
        );
      }
      return saved;
    } on ApiException {
      if (mounted) _setOutfit(index, outfit, before);
      rethrow;
    }
  }
}

/// Where the user is, so the stylist can dress them for the weather —
/// best-effort and quick (null when unknown).
final chatLocationProvider = Provider<Future<DeviceCoords?> Function()>(
  (ref) =>
      () => currentDeviceCoords(timeout: const Duration(seconds: 2)),
);

/// Keyed by the conversation to open (null = a new chat).
final chatControllerProvider = StateNotifierProvider.autoDispose
    .family<ChatController, ChatState, String?>(
      (ref, conversationId) =>
          ChatController(ref, conversationId: conversationId),
    );
