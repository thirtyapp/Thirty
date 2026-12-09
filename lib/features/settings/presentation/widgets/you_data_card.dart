import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../home/application/circle_journal.dart';
import '../../../home/presentation/widgets/journal_data_controls.dart';
import 'you_group_card.dart';

/// You's "Data & privacy" group: "Copy as text", then "Delete Circle
/// history" as the group's final, destructive row. The legacy "Share usage
/// data" row was removed with the retired telemetry (I-1, COPY-1a). "Reset
/// suggestion preferences" stays in What THIRTY remembers, beside what it
/// resets. The same actions — and
/// the same confirmation — as Circle history's [JournalDataControls],
/// presented stacked here; the history page's own layout is unchanged.
///
/// "Delete Circle history" names exactly what it deletes: the Circle
/// journal and everything learned from it
/// ([JournalDataControls.confirmAndClear]). Kept Circles, suggestion
/// preferences, reminder, appearance and Premium are untouched by it.
class YouDataCard extends ConsumerWidget {
  const YouDataCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final journal = ref.watch(circleJournalRepositoryProvider);
    // Audit remediation R8 (Astra R7-A06): History THIRTY can't read is
    // still the user's to export and delete — never only what it reads.
    final hasEntries = journal.holdsHistory;

    return YouGroupCard(
      children: [
        YouActionRow(
          label: 'Copy as text',
          icon: Icons.content_copy_outlined,
          // L-1 Option B: the same Copy as History's — a preferences record
          // THIRTY can't read included, even when it is all there is.
          onTap: JournalDataControls.canCopyAsText(ref)
              ? () => JournalDataControls.copyAsText(context, ref)
              : null,
        ),
        YouActionRow(
          label: 'Delete Circle history',
          icon: Icons.delete_outline,
          destructive: true,
          onTap: hasEntries
              ? () => JournalDataControls.confirmAndClear(context, journal, ref)
              : null,
        ),
      ],
    );
  }
}
