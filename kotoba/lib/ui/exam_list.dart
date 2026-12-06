import 'package:flutter/material.dart';

import '../data/exam.dart';
import '../data/exam_store.dart';
import '../theme.dart';
import 'exam_screen.dart';

/// Danh sách đề thi thử, lọc theo cấp và theo bài.
///
/// Lọc "Bài 2" ra mọi đề có phạm vi chứa bài 2 (đề bài 1–4, bài 1–8…), vì đề
/// gom nhiều bài thì bài nào trong đó cũng được ôn.
class ExamList extends StatefulWidget {
  const ExamList({super.key, this.exams, this.store});

  /// Chỉ để test. Null thì nạp từ asset và kho thật.
  final ExamSet? exams;
  final ExamStore? store;

  @override
  State<ExamList> createState() => _ExamListState();
}

class _ExamListState extends State<ExamList> {
  late final Future<(ExamSet, ExamStore)> _load = _open();
  String? _level;
  int? _lesson;

  Future<(ExamSet, ExamStore)> _open() async {
    final exams = widget.exams ?? await ExamSet.load();
    final store = widget.store ?? await ExamStore.shared();
    return (exams, store);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return FutureBuilder<(ExamSet, ExamStore)>(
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
        final (exams, store) = data;
        return AnimatedBuilder(
          animation: store,
          builder: (context, _) => _list(context, exams, store),
        );
      },
    );
  }

  Widget _list(BuildContext context, ExamSet exams, ExamStore store) {
    final c = context.c;
    final shown = exams.filter(level: _level, lesson: _lesson);
    final maxLesson = exams.maxLesson;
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
              'Chưa có đề nào khớp bộ lọc.',
              textAlign: TextAlign.center,
              style: TextStyle(color: c.inkFaint),
            ),
          ),
        for (final e in shown) _ExamCard(exam: e, store: store),
      ],
    );
  }
}

class _ExamCard extends StatelessWidget {
  const _ExamCard({required this.exam, required this.store});

  final Exam exam;
  final ExamStore store;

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
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: c.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.card),
          side: BorderSide(color: c.edge),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.card),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => ExamScreen(exam: exam, store: store),
            ),
          ),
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
                        style: TextStyle(fontSize: 12.5, color: c.inkFaint),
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
