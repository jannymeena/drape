import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/theme/app_palette.dart';
import 'profile_hub_screen.dart';

class BugReportSuccessScreen extends StatelessWidget {
  static const path = 'report-bug/success';
  static const name = 'profile_bug_success';

  const BugReportSuccessScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.colors.sageDim.withValues(alpha: 0.35),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
          child: Column(
            children: [
              const Spacer(),
              Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  color: context.colors.sageDim,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(Icons.check_circle_outline,
                    color: context.colors.sage, size: 44),
              ),
              const SizedBox(height: 20),
              Text(
                'Bug Report Submitted!',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 12),
              Text.rich(
                TextSpan(
                  style: Theme.of(context).textTheme.bodyMedium,
                  children: const [
                    TextSpan(
                        text:
                            "Thanks for helping us improve ZOURA. We'll investigate and email you at "),
                    TextSpan(
                      text: 'alex.chen@email.com',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    TextSpan(text: ' with updates.'),
                  ],
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: BoxDecoration(
                  color: context.colors.white,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '#BUG-2026-0234',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: context.colors.espresso,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
              const SizedBox(height: 24),
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  height: 160,
                  width: double.infinity,
                  color: context.colors.ivoryWarm,
                  alignment: Alignment.center,
                  child: Icon(Icons.checkroom,
                      color: context.colors.taupeSoft, size: 64),
                ),
              ),
              const Spacer(),
              SizedBox(
                width: double.infinity,
                child: Material(
                  color: context.colors.espresso,
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    onTap: () => context.goNamed(ProfileHubScreen.name),
                    borderRadius: BorderRadius.circular(12),
                    child: SizedBox(
                      height: 56,
                      child: Center(
                        child: Text(
                          'BACK TO SETTINGS',
                          style: TextStyle(
                            color: context.colors.onAccent,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.4,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'ZOURA',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: context.colors.taupe,
                      letterSpacing: 4,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
