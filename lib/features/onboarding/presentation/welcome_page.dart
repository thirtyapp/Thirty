import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/branding/thirty_brand_lockup.dart';
import '../../../core/l10n/thirty_locales.dart';
import '../../../core/providers/clock_provider.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../core/widgets/thirty_button.dart';
import '../../settings/presentation/widgets/first_use_world_window.dart';
import '../application/onboarding_provider.dart';

/// THIRTY's Welcome (G-01, journey step 1): what THIRTY does and what a
/// Circle is, in a few calm words, before the optional name question —
/// shown on a first start only, never to someone already using THIRTY
/// ([welcomeNeeded]).
///
/// Pass-through: one action, nothing to answer, nothing asked. No language
/// control (Amendment 4: English only), no account, no Premium, no
/// permission, no medical line. The name question's own composition — the
/// lockup, the [FirstUseWorldWindow], the editorial heading — so the two
/// read as one first moment.
class WelcomePage extends ConsumerStatefulWidget {
  const WelcomePage({super.key});

  /// Where the Welcome lives (`app_router.dart`'s first-use redirect).
  static const location = '/welcome';

  @override
  ConsumerState<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends ConsumerState<WelcomePage> {
  bool _passing = false;

  Future<void> _continue() async {
    if (_passing) return;
    setState(() => _passing = true);
    await ref.read(welcomeProvider.notifier).pass();
    // The router decides what follows: the name question, until it has
    // been resolved.
    if (mounted) context.go('/');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).extension<AppColors>()!;
    final textTheme = Theme.of(context).textTheme;
    final now = ref.watch(nowProvider);
    final screen = MediaQuery.sizeOf(context);
    final insets = MediaQuery.paddingOf(context);
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    // Large text: the window's gaps give back a step each, as on the name
    // question.
    final largeText = textScale >= 1.5;

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.page,
            0,
            AppSpacing.page,
            AppSpacing.xl,
          ),
          children: [
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.m),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Semantics(
                  label: l10n.brandName,
                  child: const ThirtyBrandLockup(
                    wordmarkWidth: 96,
                    taglineFontSize: 8,
                  ),
                ),
              ),
            ),
            SizedBox(height: largeText ? AppSpacing.m : AppSpacing.l),
            Center(
              child: FirstUseWorldWindow(
                now: now,
                diameter: FirstUseWorldWindow.diameterFor(
                  width: screen.width - AppSpacing.page * 2,
                  height: screen.height - insets.vertical,
                  textScale: textScale,
                ),
              ),
            ),
            SizedBox(height: largeText ? AppSpacing.l : AppSpacing.xl),
            Semantics(
              header: true,
              child: Text(
                l10n.welcomeHeading,
                textAlign: TextAlign.center,
                style: AppTypography.editorialDisplay(
                  colors,
                ).copyWith(fontSize: 34, height: 1.15),
              ),
            ),
            const SizedBox(height: AppSpacing.s),
            Text(
              l10n.welcomeBody,
              textAlign: TextAlign.center,
              style: textTheme.bodyLarge?.copyWith(color: colors.textSecondary),
            ),
            const SizedBox(height: AppSpacing.xl),
            ThirtyButton(
              label: l10n.welcomeContinueAction,
              onPressed: _passing ? null : _continue,
            ),
          ],
        ),
      ),
    );
  }
}
