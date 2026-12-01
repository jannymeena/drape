import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'modules/auth/auth_controller.dart';
import 'modules/profile/pro/pro_store.dart';
import 'shared/providers/router_provider.dart';
import 'shared/providers/theme_mode_provider.dart';
import 'shared/theme/app_theme.dart';
import 'shared/widgets/keyboard_dismiss_on_tap_outside.dart';

class DrapeApp extends ConsumerWidget {
  const DrapeApp({super.key});

  static final _light = AppTheme.light;
  static final _dark = AppTheme.dark;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    // Signed in: listen to the store from the start, so a purchase that
    // finished while the app was closed is verified on launch.
    if (ref.watch(
      authControllerProvider.select((s) => s.currentUser != null),
    )) {
      ref.watch(proStoreProvider);
    }
    return MaterialApp.router(
      title: 'Zoura',
      theme: _light,
      darkTheme: _dark,
      themeMode: ref.watch(themeModeProvider),
      routerConfig: router,
      debugShowCheckedModeBanner: false,
      builder: (context, child) => KeyboardDismissOnTapOutside(child: child!),
    );
  }
}
