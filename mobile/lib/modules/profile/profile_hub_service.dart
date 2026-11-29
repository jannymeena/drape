import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/models/api_error.dart';
import '../../shared/providers/network_provider.dart';
import '../../shared/providers/session_epoch.dart';
import '../onboarding/models/measurements_draft.dart';
import 'models/profile_hub.dart';
import 'profile_service.dart';

/// The Profile tab's backend: the hub summary, one-answer-at-a-time style
/// profile edits, the profile photo and measurement deletion. Every
/// [DioException] becomes an [ApiException].
class ProfileHubService {
  ProfileHubService(this._dio);

  final Dio _dio;

  Future<T> _call<T>(Future<T> Function() body) async {
    try {
      return await body();
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  /// `GET /profile/hub`.
  Future<ProfileHub> getHub() => _call(() async {
    final r = await _dio.get<Map<String, dynamic>>('/profile/hub');
    return ProfileHub.fromJson(r.data!);
  });

  /// `PATCH /profile/style-profile` — only the keys in [changes] are written
  /// (backend field names; null clears a skippable answer).
  Future<StyleProfileSaved> saveStyle(Map<String, dynamic> changes) =>
      _call(() async {
        final r = await _dio.patch<Map<String, dynamic>>(
          '/profile/style-profile',
          data: changes,
        );
        return StyleProfileSaved(
          StyleProfile.fromJson(r.data!),
          restyled: r.data!['restyled'] as bool? ?? false,
        );
      });

  /// `POST /profile/photo` — the cropped portrait (JPEG/PNG bytes).
  Future<String?> setPhoto(List<int> bytes, {String filename = 'photo.jpg'}) =>
      _call(() async {
        final form = FormData.fromMap({
          'file': MultipartFile.fromBytes(
            bytes,
            filename: filename,
            contentType: DioMediaType(
              'image',
              filename.endsWith('.png') ? 'png' : 'jpeg',
            ),
          ),
        });
        final r = await _dio.post<Map<String, dynamic>>(
          '/profile/photo',
          data: form,
        );
        return r.data?['avatar_url'] as String?;
      });

  /// `DELETE /profile/photo`.
  Future<void> removePhoto() =>
      _call(() => _dio.delete<void>('/profile/photo'));

  /// `DELETE /profile/measurements` (Privacy and Data).
  Future<void> deleteMeasurements() =>
      _call(() => _dio.delete<void>('/profile/measurements'));
}

final profileHubServiceProvider = Provider<ProfileHubService>((ref) {
  ref.watch(sessionEpochProvider);
  return ProfileHubService(ref.read(dioProvider));
});

/// The Profile tab. Refreshed after every save (`ref.invalidate`).
final profileHubProvider = FutureProvider<ProfileHub>((ref) {
  ref.watch(sessionEpochProvider);
  return ref.read(profileHubServiceProvider).getHub();
});

/// The user's measurements (`GET /profile/measurements`; null when none
/// saved). The hub fetches them as it loads so the Measurements sheet opens
/// already filled in; saving invalidates them.
final profileMeasurementsProvider = FutureProvider<MeasurementsDraft?>((ref) {
  ref.watch(sessionEpochProvider);
  return ref.read(profileServiceProvider).getMeasurements();
});
