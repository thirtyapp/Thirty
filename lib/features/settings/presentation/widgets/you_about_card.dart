import 'package:flutter/material.dart';

import '../../../../core/config/release_info.dart';
import '../../../../core/l10n/thirty_locales.dart';
import '../../../../core/theme/design_tokens.dart';
import 'you_group_card.dart';

/// You's "About" group: informational only — THIRTY and the running build's
/// version ([ReleaseInfo.appVersion], the app's one version source), then
/// the founder-approved wellbeing disclaimer (P3-1). No links: a privacy
/// policy and support contact appear only once real destinations exist.
///
/// Its words come from THIRTY's catalogue (`app_en.arb`): `brandName` and
/// `youAboutVersion`, which inserts [ReleaseInfo.appVersion] verbatim; then
/// `youAboutWellbeingTitle`, `youAboutWellbeingBody` and
/// `youAboutWellbeingConsult`, read in that order.
///
/// The disclaimer is always shown in full, to everyone: it depends on no
/// entitlement, consent or setting, and needs no tap. Its paragraphs wrap
/// freely (no line limit, no ellipsis) and the page scrolls, so they stay
/// readable at any text size.
class YouAboutCard extends StatelessWidget {
  const YouAboutCard({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return YouGroupCard(
      children: [
        YouRow(
          icon: Icons.info_outline,
          child: MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                YouRowTitle(l10n.brandName),
                const SizedBox(height: 2),
                YouRowDetail(l10n.youAboutVersion(ReleaseInfo.appVersion)),
              ],
            ),
          ),
        ),
        // Each part is its own semantics node, so a screen reader reads the
        // title (as a heading), then the body, then the consultation
        // statement — never folded into the page's other text.
        YouRow(
          key: const ValueKey('you.about.wellbeing'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                container: true,
                header: true,
                child: YouRowTitle(l10n.youAboutWellbeingTitle),
              ),
              const SizedBox(height: AppSpacing.xs),
              Semantics(
                container: true,
                child: YouRowDetail(l10n.youAboutWellbeingBody),
              ),
              const SizedBox(height: AppSpacing.s),
              Semantics(
                container: true,
                child: YouRowDetail(l10n.youAboutWellbeingConsult),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
