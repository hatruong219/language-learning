import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../data/exam.dart';
import '../data/exam_store.dart';
import '../data/exam_vocab.dart';
import '../data/exam_words.dart';
import '../data/vocabulary.dart';
import '../theme.dart';
import 'exam_screen.dart';

/// Lọc theo tình trạng: đề đã "Mastered" mặc định bị cất đi.
enum ExamShow {
  todo('To do'),
  mastered('Mastered'),
  all('All');

  const ExamShow(this.label);
  final String label;
}

/// Minna bài 1–25 là phạm vi N5.
const n5LastLesson = 25;

/// Danh sách đề thi thử, lọc theo cấp và theo bài.
///
/// Lọc "Bài 2" ra mọi đề có phạm vi chứa bài 2 (đề bài 1–4, bài 1–8…), vì đề
/// gom nhiều bài thì bài nào trong đó cũng được ôn.
class ExamList extends StatefulWidget {
  const ExamList({super.key, this.exams, this.store, this.words, this.vocab});

  /// Chỉ để test. Null thì nạp từ asset và kho thật.
  final ExamSet? exams;
  final ExamStore? store;
  final ExamWords? words;
  final ExamVocabStore? vocab;

  @override
  State<ExamList> createState() => _ExamListState();
}

class _ExamListState extends State<ExamList> {
  late final Future<_Data> _load = _open();
  String? _level;
  int? _lesson;
  ExamShow _show = ExamShow.todo;

  Future<_Data> _open() async {
    final exams = widget.exams ?? await ExamSet.load();
    final store = widget.store ?? await ExamStore.shared();
    final words = widget.words ?? await ExamWords.load();
    final vocab = widget.vocab ?? await ExamVocabStore.shared();
    return _Data(exams, store, words, vocab);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return FutureBuilder<_Data>(
      future: _load,
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'Không mở được bộ đề: ${snap.error}',
                style: TextStyle(color: c.shu),
              ),
            ),
          );
        }
        final data = snap.data;
        if (data == null) {
          return const Center(child: CircularProgressIndicator());
        }
        return AnimatedBuilder(
          animation: Listenable.merge([data.store, data.vocab]),
          builder: (context, _) => _list(context, data),
        );
      },
    );
  }

  Widget _list(BuildContext context, _Data d) {
    final c = context.c;
    final exams = d.exams;
    final store = d.store;
    final byFilter = exams.filter(level: _level, lesson: _lesson);
    bool inShow(Exam e, ExamShow s) => switch (s) {
      ExamShow.todo => !store.isMastered(e.id),
      ExamShow.mastered => store.isMastered(e.id),
      ExamShow.all => true,
    };
    final shown = byFilter.where((e) => inShow(e, _show)).toList();
    final maxLesson = exams.maxLesson;
    int weakIn(Exam e) => d.vocab.weakCountIn(d.words.of(e.id));

    // Đề nên làm tiếp: đề chưa Mastered chứa nhiều từ yếu nhất.
    Exam? next;
    var nextWeak = 0;
    for (final e in byFilter.where((e) => !store.isMastered(e.id))) {
      final w = weakIn(e);
      final better = w > nextWeak ||
          (w == nextWeak && w > 0 && next != null &&
              (store.peek(e.id)?.attempts.length ?? 0) <
                  (store.peek(next.id)?.attempts.length ?? 0));
      if (better) {
        next = e;
        nextWeak = w;
      }
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        Text(
          'Đề theo cấu trúc JLPT: từ vựng, ngữ pháp, đọc hiểu, nghe hiểu, '
          'chỉ dùng kiến thức trong phạm vi bài của đề. Nộp bài là có điểm '
          'theo thang 180 và lời giải từng câu.',
          style: TextStyle(fontSize: 13.5, height: 1.45, color: c.inkSoft),
        ),
        const SizedBox(height: 12),
        _VocabCard(vocab: d.vocab, maxLesson: maxLesson),
        if (next != null) ...[
          const SizedBox(height: 10),
          _NextCard(
            exam: next,
            weak: nextWeak,
            onTap: () => _open_(context, next!, d),
          ),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final s in ExamShow.values)
              ChoiceChip(
                label: Text(
                  s == ExamShow.all
                      ? s.label
                      : '${s.label} (${byFilter.where((e) => inShow(e, s)).length})',
                ),
                selected: _show == s,
                onSelected: (_) => setState(() => _show = s),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final lv in [null, ...exams.levels])
              ChoiceChip(
                label: Text(lv ?? 'Mọi cấp'),
                selected: _level == lv,
                onSelected: (_) => setState(() => _level = lv),
              ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: c.line),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<int?>(
                  value: _lesson,
                  isDense: true,
                  onChanged: (v) => setState(() => _lesson = v),
                  items: [
                    const DropdownMenuItem<int?>(
                      value: null,
                      child: Text('Mọi bài'),
                    ),
                    for (var i = 1; i <= maxLesson; i++)
                      DropdownMenuItem<int?>(value: i, child: Text('Có bài $i')),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (shown.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              _show == ExamShow.todo && byFilter.isNotEmpty
                  ? 'Đề nào cũng đã Mastered. Chọn "Mastered" hoặc "All" để xem lại.'
                  : 'Chưa có đề nào khớp bộ lọc.',
              textAlign: TextAlign.center,
              style: TextStyle(color: c.inkFaint),
            ),
          ),
        for (final e in shown)
          _ExamCard(
            exam: e,
            store: store,
            weak: weakIn(e),
            onTap: () => _open_(context, e, d),
          ),
      ],
    );
  }

  void _open_(BuildContext context, Exam e, _Data d) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ExamScreen(
        exam: e,
        store: d.store,
        words: d.words.of(e.id),
        vocab: d.vocab,
      ),
    ),
  );
}

class _Data {
  const _Data(this.exams, this.store, this.words, this.vocab);
  final ExamSet exams;
  final ExamStore store;
  final ExamWords words;
  final ExamVocabStore vocab;
}

/// Từ vựng tự đủ qua luyện đề: đã gặp / đã nắm / đang yếu.
class _VocabCard extends StatelessWidget {
  const _VocabCard({required this.vocab, required this.maxLesson});

  final ExamVocabStore vocab;
  final int maxLesson;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final all = AppScope.of(context).vocabulary.words;
    final n5 = vocab.statsFor([
      for (final w in all)
        if (w.lesson <= n5LastLesson) w.id,
    ]);
    final range = vocab.statsFor([
      for (final w in all)
        if (w.lesson <= maxLesson) w.id,
    ]);
    final p = n5.total == 0 ? 0.0 : n5.mastered / n5.total;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: c.cardBox(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '${n5.mastered}',
                  style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: c.ink),
                ),
                TextSpan(
                  text: ' / ${n5.total} từ N5 đã nắm',
                  style: TextStyle(fontSize: 14.5, color: c.inkSoft),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: p,
              minHeight: 6,
              backgroundColor: c.sunken,
              color: c.matcha,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Bài 1–$maxLesson (phạm vi các đề đang có): ${range.mastered}/${range.total} đã nắm'
            ' · ${range.seen} đã gặp',
            style: TextStyle(fontSize: 13, color: c.inkSoft),
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Nắm = gặp trong câu làm đúng ${ExamVocabStore.masteredAfter} lần nộp liên tiếp, không sai, không phải tra.',
                  style: TextStyle(fontSize: 12, color: c.inkFaint),
                ),
              ),
              if (n5.weak > 0)
                TextButton(
                  onPressed: () => _showWeak(context, vocab),
                  style: TextButton.styleFrom(foregroundColor: c.shu),
                  child: Text('${n5.weak} từ yếu'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

void _showWeak(BuildContext context, ExamVocabStore vocab) {
  final scope = AppScope.of(context);
  final words = scope.vocabulary.byIds(vocab.weakIds)
    ..sort((a, b) => a.lesson != b.lesson ? a.lesson.compareTo(b.lesson) : a.id.compareTo(b.id));
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) {
      final c = context.c;
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
            children: [
              Text(
                'Từ đang yếu (${words.length})',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: c.ink),
              ),
              const SizedBox(height: 4),
              Text(
                'Làm đúng ở ${ExamVocabStore.masteredAfter} lần nộp bài liên tiếp thì tự gỡ. '
                'Đề có nhiều từ này được gợi ý làm tiếp.',
                style: TextStyle(fontSize: 13, color: c.inkSoft),
              ),
              const SizedBox(height: 8),
              for (final w in words) _WeakRow(word: w),
            ],
          ),
        ),
      );
    },
  );
}

class _WeakRow extends StatelessWidget {
  const _WeakRow({required this.word});
  final Word word;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final scope = AppScope.of(context);
    final w = word;
    return InkWell(
      onTap: () => scope.speech.speak(w.reading, rate: scope.settings.speechRate),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: [
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: (w.kanji?.isNotEmpty ?? false) ? '${w.kanji}  ' : '',
                      style: TextStyle(fontWeight: FontWeight.w600, color: c.ink),
                    ),
                    TextSpan(text: w.word, style: TextStyle(color: c.ink)),
                    TextSpan(text: '  ${w.meaning}', style: TextStyle(color: c.inkSoft)),
                  ],
                ),
                style: const TextStyle(fontSize: 15, height: 1.35),
              ),
            ),
            Text('Bài ${w.lesson}', style: TextStyle(fontSize: 12, color: c.inkFaint)),
            const SizedBox(width: 6),
            Icon(Icons.volume_up_rounded, size: 18, color: c.ai),
          ],
        ),
      ),
    );
  }
}

class _NextCard extends StatelessWidget {
  const _NextCard({required this.exam, required this.weak, required this.onTap});

  final Exam exam;
  final int weak;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Material(
      color: c.kinchaWash,
      borderRadius: BorderRadius.circular(Radii.card),
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.card),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(Icons.replay_circle_filled_rounded, color: c.kincha),
              const SizedBox(width: 12),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      const TextSpan(text: 'Nên làm tiếp: '),
                      TextSpan(
                        text: exam.title,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      TextSpan(text: ' · có $weak từ đang yếu'),
                    ],
                  ),
                  style: TextStyle(fontSize: 14, height: 1.4, color: c.ink),
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: c.inkFaint),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExamCard extends StatelessWidget {
  const _ExamCard({
    required this.exam,
    required this.store,
    required this.weak,
    required this.onTap,
  });

  final Exam exam;
  final ExamStore store;
  final int weak;
  final VoidCallback onTap;

  String _status() {
    final r = store.peek(exam.id);
    if (r == null) return 'Chưa làm';
    if (r.inProgress) return 'Đang làm dở · ${r.answers.length}/${exam.questions.length} câu';
    if (r.attempts.isEmpty) return 'Chưa làm';
    final best = r.attempts.map((a) => a.total).reduce((a, b) => a > b ? a : b);
    return '${r.attempts.length} lần thi · gần nhất ${r.attempts.last.total}/180'
        ' · cao nhất $best/180';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    // Màu theo lần nộp gần nhất: xanh đạt, đỏ chưa đạt, chưa nộp thì không màu.
    final last = store.peek(exam.id)?.last;
    final tone = last == null ? null : (last.pass ? c.matcha : c.shu);
    final mastered = store.isMastered(exam.id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: c.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.card),
          side: BorderSide(color: tone ?? c.edge, width: tone == null ? 1 : 2),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.card),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: c.aiWash,
                    borderRadius: BorderRadius.circular(Radii.control),
                  ),
                  child: Text(
                    exam.level,
                    style: TextStyle(fontWeight: FontWeight.w700, color: c.ai),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        exam.title,
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                          color: c.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Bài ${exam.from}–${exam.to} · ${exam.questions.length} câu'
                        ' · ${exam.minutes} phút',
                        style: TextStyle(fontSize: 13, color: c.inkSoft),
                      ),
                      Text(
                        _status(),
                        style: TextStyle(
                          fontSize: 12.5,
                          color: tone ?? c.inkFaint,
                          fontWeight: tone == null ? FontWeight.w400 : FontWeight.w600,
                        ),
                      ),
                      if (mastered || weak > 0)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Wrap(
                            spacing: 6,
                            children: [
                              if (mastered) _Tag('Mastered', c.matcha, c.matchaWash),
                              if (weak > 0) _Tag('$weak từ yếu', c.kincha, c.kinchaWash),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: c.inkFaint),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, this.fg, this.bg);
  final String text;
  final Color fg, bg;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99)),
    child: Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: fg)),
  );
}
