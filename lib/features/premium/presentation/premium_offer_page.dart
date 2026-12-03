import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/premium/entitlement_status.dart';
import '../../../core/premium/premium_access.dart';
import '../../../core/premium/premium_offer_providers.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../core/widgets/thirty_app_bar.dart';
import '../../../core/widgets/thirty_button.dart';
import '../../../core/widgets/thirty_card.dart';
import '../../personal_circle/application/guidance_voice.dart';
import 'widgets/manage_subscription.dart';
import 'widgets/premium_restore_footer.dart';

/// THIRTY's one Premium offer surface — Step 5
/// (`docs/product/adr/ADR-017-v1-step5-revenuecat-billing.md`), recomposed
/// in Phase C2 to match the You funnel ("THIRTY Premium" → "Become
/// Premium").
///
/// Reachable from You's Premium card, Plans' and Insights' Premium entry
/// points, and the quiet, single, non-modal Home invitation after a
/// second closed Circle on a distinct date (frozen architecture §26). No
/// interstitial, no forced paywall on Free Circle launch (§12).
///
/// Answers, in order and without clutter: what you get (the value card —
/// since B7, the three continuing jobs: the Personal Guided Circle, Circle
/// Plans and Insights, with spoken guidance supporting), what it costs
/// (the store's own localized monthly price, never a hardcoded figure),
/// that it renews monthly until cancelled (the disclosure directly under
/// the price), what Free still gives (next to the quiet "Not now"
/// exit), and how to restore or cancel (the shared restore footer and the
/// cancel line). One monthly auto-renewing subscription only — no trial,
/// annual price, urgency, testimonial or comparison (frozen architecture
/// §11/§12).
///
/// Purchase success is only claimed once the entitlement is confirmed
/// active; a pending Google Play payment and a still-confirming purchase
/// are explained, never shown as success or as an error.
class PremiumOfferPage extends ConsumerStatefulWidget {
  const PremiumOfferPage({super.key});

  /// B7 (ADR-024 §1): what Premium does, as the launch service is built —
  /// three continuing jobs: today's guided Circle, a Plan's direction over
  /// several Circles, and Insights from the user's own record. Draft for
  /// founder review; no outcome is promised. True from a subscriber's first
  /// day: Insights wait until there is enough to go on, and the offer never
  /// claims THIRTY already knows what they found useful — only Today's
  /// Circle says that, and only with evidence. The headline is the approved
  /// D2 one; the promise under it names the jobs over the weeks.
  static const headline = 'A Circle made for your day';
  static const promise =
      'One guided Circle for today, made for the time you have. Plans give '
      'your Circles a direction. Insights draw on your Circle history and '
      'answers when there’s enough to go on.';

  /// What Free still gives — never weakened, and never a trial.
  static const freeLine =
      'With Free, THIRTY still gives you one good thing for today, and '
      'learns from what you tell it. What it remembers, your History, the '
      'Circles you keep and reminders stay free.';

  /// The three jobs, then the guidance and the answers that serve them.
  /// Owning things is no Premium benefit: what the user keeps is theirs
  /// either way, said below the purchase and in [lapseLine].
  ///
  /// Founder decision (2026-10-12): "Made for you" / "Guided for you".
  /// Accessibility is never one of the services. These are the words for a
  /// build without THIRTY's voice; [voicedPoints] for one with it, so the
  /// page never promises a voice the build can't play.
  static const points = [
    (
      'Made for you',
      'tell THIRTY what would help most and how much time you have, and it '
          'puts together a new Circle for today, sized to that time',
    ),
    (
      'Guided for you',
      'one part at a time, moving on when each part’s time is up, with '
          'nothing to plan or keep track of',
    ),
    // ADR-024 §4: in the words of the frozen Plan copy.
    (
      'Plans to follow',
      'each Plan is five Circles with a direction, on the days you choose its '
          'need',
    ),
    // ADR-024 §11: one supported observation, one optional change.
    (
      'Insights',
      'when your own Circles and answers show something, THIRTY says what it '
          'noticed, and may suggest one change for you to make or leave',
    ),
    (
      'Shaped by your answers',
      'tell THIRTY what was useful and later Circles can bring it back; '
          'what you leave out stays out',
    ),
  ];

  /// [points] in a build with THIRTY's voice: the guided service says what
  /// the voice does.
  static final voicedPoints = [
    points[0],
    (
      'Guided for you',
      'THIRTY’s own voice tells you when each part begins, so you needn’t '
          'keep watching the screen',
    ),
    ...points.skip(2),
  ];

  /// What changes, truthfully, if Premium ends: new Premium work stops;
  /// nothing the user has is taken.
  static const lapseLine =
      'You can cancel anytime in Google Play. Premium stays active until the '
      'end of your current billing period. After that, Today goes back to '
      'one good thing a day. A Plan keeps its place. The Insights you’ve '
      'seen stay readable, and your History and everything you kept stay '
      'yours.';

  /// [lapseLine] in a build with THIRTY's voice: kept Circles stay whole,
  /// and run on screen without the voice.
  static const voicedLapseLine =
      'You can cancel anytime in Google Play. Premium stays active until the '
      'end of your current billing period. After that, Today goes back to '
      'one good thing a day. A Plan keeps its place. The Insights you’ve '
      'seen stay readable, and your History and everything you kept stay '
      'yours. Kept Circles still show their parts and timing on screen, '
      'without THIRTY’s voice.';

  @override
  ConsumerState<PremiumOfferPage> createState() => _PremiumOfferPageState();
}

class _PremiumOfferPageState extends ConsumerState<PremiumOfferPage> {
  bool _isPurchasing = false;
  String? _message;

  Future<void> _purchase() async {
    setState(() {
      _isPurchasing = true;
      _message = null;
    });
    final outcome = await ref
        .read(entitlementStatusProvider.notifier)
        .purchaseMonthly();
    if (!mounted) return;
    setState(() {
      _isPurchasing = false;
      _message = switch (outcome) {
        PurchaseOutcome.purchased => 'You now have Premium.',
        PurchaseOutcome.userCancelled => null,
        PurchaseOutcome.unavailable =>
          'Premium isn’t available to purchase right now.',
        PurchaseOutcome.error =>
          'Something went wrong. Please try again in a moment.',
        PurchaseOutcome.pending =>
          'Your payment is pending with Google Play. Premium unlocks when '
              'it completes.',
        PurchaseOutcome.confirming =>
          'Your purchase is being confirmed. Premium unlocks as soon as '
              'Google Play confirms it.',
      };
    });
  }

  void _leave() => Navigator.of(context).maybePop();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colors = Theme.of(context).extension<AppColors>()!;
    final status = ref.watch(entitlementStatusProvider);
    final quiet = textTheme.bodySmall?.copyWith(color: colors.textSecondary);

    return Scaffold(
      appBar: const ThirtyAppBar(
        title: Text('THIRTY Premium'),
        parentLocation: '/',
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.page),
          children: [
            Text(PremiumOfferPage.headline, style: textTheme.titleLarge),
            const SizedBox(height: AppSpacing.xs),
            Text(
              PremiumOfferPage.promise,
              style: textTheme.bodyMedium?.copyWith(
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(height: AppSpacing.m),
            const _ValueCard(),
            const SizedBox(height: AppSpacing.m),
            Text(PremiumOfferPage.freeLine, style: quiet),
            const SizedBox(height: AppSpacing.l),
            switch (status) {
              EntitlementStatus.initializing => const _StatusNote(
                label: 'Checking your Premium status…',
              ),
              EntitlementStatus.unavailable => const _StatusNote(
                label: 'Premium status is temporarily unavailable',
                description:
                    'This does not affect your saved records. Please try '
                    'again later.',
              ),
              EntitlementStatus.active => _ActiveBlock(onDone: _leave),
              EntitlementStatus.inactive => _PurchaseBlock(
                isPurchasing: _isPurchasing,
                onPurchase: _purchase,
                onNotNow: _leave,
              ),
            },
            if (_message != null) ...[
              const SizedBox(height: AppSpacing.m),
              Semantics(
                liveRegion: true,
                child: Text(_message!, style: textTheme.bodyMedium),
              ),
            ],
            const SizedBox(height: AppSpacing.l),
            PremiumRestoreFooter(horizontalInset: 0, enabled: !_isPurchasing),
            const SizedBox(height: AppSpacing.s),
            Text(
              ref.watch(spokenGuidanceAvailableProvider)
                  ? PremiumOfferPage.voicedLapseLine
                  : PremiumOfferPage.lapseLine,
              style: quiet,
            ),
          ],
        ),
      ),
    );
  }
}

/// What you get: the paid job, in its points.
class _ValueCard extends ConsumerWidget {
  const _ValueCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final colors = Theme.of(context).extension<AppColors>()!;
    final points = ref.watch(spokenGuidanceAvailableProvider)
        ? PremiumOfferPage.voicedPoints
        : PremiumOfferPage.points;
    return ThirtyCard(
      padding: const EdgeInsets.all(AppSpacing.featuredCard),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, (name, line)) in points.indexed) ...[
            if (i > 0) const SizedBox(height: AppSpacing.m),
            // Its own semantics node: one screen-reader stop per point.
            Semantics(
              container: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Decorative: each point reads as one sentence.
                  ExcludeSemantics(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Icon(
                        Icons.check_circle_outline,
                        size: 20,
                        color: colors.primary,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.s),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: name,
                            style: textTheme.titleSmall?.copyWith(
                              color: colors.textPrimary,
                            ),
                          ),
                          TextSpan(text: ': $line'),
                        ],
                      ),
                      style: textTheme.bodyMedium?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Free user: price, disclosure, the one CTA, and the quiet exit.
class _PurchaseBlock extends ConsumerWidget {
  const _PurchaseBlock({
    required this.isPurchasing,
    required this.onPurchase,
    required this.onNotNow,
  });

  final bool isPurchasing;
  final VoidCallback onPurchase;
  final VoidCallback onNotNow;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final colors = Theme.of(context).extension<AppColors>()!;
    final quiet = textTheme.bodySmall?.copyWith(color: colors.textSecondary);
    final offerState = ref.watch(monthlyOfferProvider);
    final offer = offerState.value;
    final loading = offerState.isLoading;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (loading)
          Semantics(
            liveRegion: true,
            child: Text('Checking the current price…', style: quiet),
          )
        else if (offer == null)
          Text('Pricing isn’t available right now.', style: quiet)
        else ...[
          Text('${offer.localizedPrice} / month', style: textTheme.titleMedium),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Billed monthly. Renews automatically until you cancel.',
            style: quiet,
          ),
        ],
        if (loading || offer != null) ...[
          const SizedBox(height: AppSpacing.m),
          ThirtyButton(
            label: 'Get Premium',
            size: ThirtyButtonSize.hero,
            isLoading: isPurchasing,
            // No purchase before the store has returned a real price.
            onPressed: offer == null || isPurchasing ? null : onPurchase,
          ),
        ],
        const SizedBox(height: AppSpacing.xs),
        TextButton(
          onPressed: isPurchasing ? null : onNotNow,
          style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
          child: const Text('Not now'),
        ),
        Text(
          'What you keep stays yours, with or without Premium.',
          style: quiet,
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

/// Active subscriber: status and management — no price, no acquisition.
class _ActiveBlock extends StatelessWidget {
  const _ActiveBlock({required this.onDone});

  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colors = Theme.of(context).extension<AppColors>()!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Premium is active',
          style: textTheme.bodyLarge?.copyWith(color: colors.primary),
        ),
        const SizedBox(height: AppSpacing.s),
        const ManageSubscription(),
        const SizedBox(height: AppSpacing.xs),
        TextButton(
          onPressed: onDone,
          style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
          child: const Text('Done'),
        ),
      ],
    );
  }
}

/// Checking / unavailable: a truthful status line, no purchase.
class _StatusNote extends StatelessWidget {
  const _StatusNote({required this.label, this.description});

  final String label;
  final String? description;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colors = Theme.of(context).extension<AppColors>()!;
    return Semantics(
      label: description == null ? label : '$label. $description',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: textTheme.bodyLarge),
            if (description != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                description!,
                style: textTheme.bodySmall?.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
