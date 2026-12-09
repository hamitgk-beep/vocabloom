import 'package:flutter/material.dart';

import '../data/user_db.dart';
import '../l10n.dart';

/// A short guide the first time a book is opened: tap a word, long-press a
/// sentence, the filters, "To learn". It sits at the top of the page and does
/// not block the book, so the learner can try each step right away.
///
/// The step reached is saved ([settingKey]), so every step shows once: closing
/// the book halfway goes on from the next step, "Skip" ends the guide. Settings
/// can start it again ([resetReaderGuide]).
class ReaderGuide extends StatefulWidget {
  final UserDb user;

  /// Learning Turkish has no filters: that step is left out.
  final bool filters;
  final VoidCallback onClose;
  const ReaderGuide({super.key, required this.user, required this.filters, required this.onClose});

  static const settingKey = 'reader_guide_step';

  /// Steps in order; the filter step is left out without filters.
  static List<ReaderGuideStep> steps({required bool filters}) => [
        ReaderGuideStep(
          Icons.touch_app_rounded,
          L('Kelimeye dokun', 'Tap a word'),
          L('Bir kelimeye dokun: anlamı, okunuşu ve örnek cümleleri alttan açılır.',
              'Tap a word: its meaning, pronunciation and example sentences open at the bottom.'),
        ),
        ReaderGuideStep(
          Icons.short_text_rounded,
          L('Cümleye uzun bas', 'Long-press a sentence'),
          L('Bir cümlenin üzerine basılı tut: cümlenin çevirisi ve dilbilgisi açıklaması açılır. Fareyle de basılı tutabilirsin.',
              'Press and hold on a sentence: its translation and grammar explanation open. A held mouse click works too.'),
        ),
        if (filters)
          ReaderGuideStep(
            Icons.filter_alt_outlined,
            L('Filtreler', 'Filters'),
            L('Sağ üstteki huni simgesi: deyimleri, phrasal verb\'leri ve dilbilgisi yapılarını kitapta renkle işaretler. İstediğini aç, istediğini kapat.',
                'The funnel icon at the top right: it marks idioms, phrasal verbs and grammar structures in colour in the book. Turn on only the ones you want.'),
          ),
        ReaderGuideStep(
          Icons.bookmark_add_outlined,
          L('Öğreneceklerine ekle', 'Add it to To learn'),
          L('Kelime panelinde "Öğreneceğim"e bas: kelime kitapta turuncu işaretlenir ve tekrar için Kelimelerim\'de bekler.',
              'In the word panel, press "To learn": the word is marked orange in the book and waits in My words for review.'),
        ),
      ];

  /// The next step to show, or null when the guide is over.
  static int? nextStep(UserDb user, {required bool filters}) {
    final i = int.tryParse(user.getSetting(settingKey) ?? '') ?? 0;
    return i < steps(filters: filters).length ? i : null;
  }

  @override
  State<ReaderGuide> createState() => _ReaderGuideState();
}

/// Starts the guide again: it shows the next time a book is opened.
void resetReaderGuide(UserDb user) => user.setSetting(ReaderGuide.settingKey, null);

class ReaderGuideStep {
  final IconData icon;
  final String title, body;
  const ReaderGuideStep(this.icon, this.title, this.body);
}

class _ReaderGuideState extends State<ReaderGuide> {
  late int step = ReaderGuide.nextStep(widget.user, filters: widget.filters) ?? 0;

  void _save(int v) => widget.user.setSetting(ReaderGuide.settingKey, '$v');

  void _next(int count) {
    if (step + 1 >= count) return _skip();
    setState(() => step++);
    _save(step);
  }

  void _skip() {
    // Saved as a large number, so a step added later does not reopen the guide.
    _save(99);
    widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final steps = ReaderGuide.steps(filters: widget.filters);
    final s = steps[step.clamp(0, steps.length - 1)];
    final last = step >= steps.length - 1;
    return Semantics(
      container: true,
      liveRegion: true,
      child: Material(
        key: const ValueKey('reader-guide'),
        color: cs.inverseSurface,
        elevation: 6,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(s.icon, color: cs.inversePrimary, size: 26),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(s.title, style: theme.textTheme.titleMedium?.copyWith(color: cs.onInverseSurface, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 4),
                        Text(s.body, style: theme.textTheme.bodyMedium?.copyWith(color: cs.onInverseSurface, height: 1.4)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  const SizedBox(width: 38),
                  Text(
                    '${step + 1} / ${steps.length}',
                    style: theme.textTheme.labelMedium?.copyWith(color: cs.onInverseSurface.withValues(alpha: 0.75)),
                  ),
                  const Spacer(),
                  TextButton(
                    key: const ValueKey('reader-guide-skip'),
                    style: TextButton.styleFrom(foregroundColor: cs.onInverseSurface, minimumSize: const Size(48, 48)),
                    onPressed: _skip,
                    child: Text(L('Geç', 'Skip')),
                  ),
                  TextButton(
                    key: const ValueKey('reader-guide-next'),
                    style: TextButton.styleFrom(foregroundColor: cs.inversePrimary, minimumSize: const Size(48, 48)),
                    onPressed: () => _next(steps.length),
                    child: Text(last ? L('Tamam', 'Done') : L('İleri', 'Next'), style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
