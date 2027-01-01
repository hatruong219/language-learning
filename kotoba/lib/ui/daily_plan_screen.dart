import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../data/daily_plan.dart';
import '../data/review_schedule.dart';
import '../data/srs.dart';
import '../theme.dart';

/// Tab "Lịch tuần": bảy ngày từ hôm nay, mỗi ngày một ô nội dung. Chạm ô để
/// chọn nhiều thứ cùng lúc: Từ chưa nhớ, Bài 1, Bài 2…
class DailyPlanScreen extends StatelessWidget {
  const DailyPlanScreen({super.key, this.now});

  /// Ghi đè giờ cho test.
  final DateTime Function()? now;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.settings;
    final c = context.c;
    return ListenableBuilder(
      listenable: Listenable.merge([s, scope.progress]),
      builder: (context, _) {
        final today = (now ?? DateTime.now)();
        final todayKey = dayKey(today);
        final plans = s.dailyPlans;
        final days = weekFrom(today);
        final hasEmpty = days.any((d) => plans[dayKey(d)]?.isEmpty ?? true);
        return ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
          children: [
            for (final d in days)
              _DayRow(
                day: d,
                isToday: dayKey(d) == todayKey,
                plan: plans[dayKey(d)] ?? const DayPlan(),
                onTap: () async {
                  final picked = await showDayPlanPicker(
                    context,
                    title: dayLabel(d),
                    initial: plans[dayKey(d)] ?? const DayPlan(),
                  );
                  if (picked == null) return;
                  s.setDailyPlans({dayKey(d): picked}, today: todayKey);
                },
              ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: hasEmpty
                  ? () => s.setDailyPlans(
                      autofillWeek(
                        today: today,
                        plans: plans,
                        lessonNumbers: [
                          for (final l in scope.vocabulary.lessons) l.number,
                        ],
                      ),
                      today: todayKey,
                    )
                  : null,
              icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
              label: const Text('Tự điền ngày trống (2 bài/ngày)'),
            ),
            const SizedBox(height: 8),
            Text(
              'Từ chưa nhớ lấy danh sách "Cần học lại" ngay lúc học ngày đó: từ đã gỡ '
              'ở ngày trước thì không còn. Thêm/gỡ bằng nút ☆ dưới đáp án.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: c.inkFaint, height: 1.4),
            ),
            const SizedBox(height: 20),
            const LessonProgressList(),
          ],
        );
      },
    );
  }
}

/// Tiến độ theo bài (đã học / thuộc) và danh sách từ hay quên, tính từ mức
/// nhớ của flashcard lặp lại ngắt quãng.
class LessonProgressList extends StatelessWidget {
  const LessonProgressList({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final c = context.c;
    final vocab = scope.vocabulary;
    final of = scope.progress.of;
    final rows = <Widget>[];
    var shownUnstarted = false;
    for (final l in vocab.lessons) {
      final p = lessonProgress([
        for (final w in vocab.byLessons({l.number})) w.id,
      ], of);
      // Hiện các bài đã học + đúng một bài kế tiếp chưa học.
      if (p.learned == 0) {
        if (shownUnstarted) continue;
        shownUnstarted = true;
      }
      rows.add(_LessonRow(number: l.number, progress: p));
    }
    final hard = [
      for (final w in vocab.words)
        if (of(w.id).lapses >= frequentLapses) w,
    ]..sort((a, b) => of(b.id).lapses.compareTo(of(a.id).lapses));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Text(
            'Tiến độ theo bài',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: c.ink,
            ),
          ),
        ),
        ...rows,
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
          child: Text(
            'Đã học: đã vào flashcard ít nhất một lần. Thuộc: nhớ qua 4 lần '
            'ôn (khoảng 3–4 tuần). Thuộc 90% số từ là thuộc bài.',
            style: TextStyle(fontSize: 12.5, color: c.inkFaint, height: 1.4),
          ),
        ),
        if (hard.isNotEmpty) ...[
          const SizedBox(height: 20),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Text(
              'Từ hay quên (${hard.length})',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: c.ink,
              ),
            ),
          ),
          for (final w in hard)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: c.cardBox(radius: Radii.row),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      w.meaning,
                      style: TextStyle(fontSize: 14.5, color: c.ink),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    w.reading,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'quên ${of(w.id).lapses}×',
                    style: TextStyle(fontSize: 12.5, color: c.shu),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

class _LessonRow extends StatelessWidget {
  const _LessonRow({required this.number, required this.progress});

  final int number;
  final ({int learned, int known, int total}) progress;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final p = progress;
    final mastered = lessonMastered(p);
    final doneLearning = p.learned >= p.total;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: c.cardBox(radius: Radii.row),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                'Bài $number',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: c.ink,
                ),
              ),
              const SizedBox(width: 8),
              if (mastered)
                Icon(Icons.verified_rounded, size: 18, color: c.matcha)
              else if (doneLearning)
                Icon(Icons.check_rounded, size: 18, color: c.ai),
              const Spacer(),
              Flexible(
                flex: 4,
                child: Text(
                  p.learned == 0
                      ? 'Bài kế tiếp'
                      : 'đã học ${p.learned}/${p.total} · '
                            'thuộc ${p.known}/${p.total}',
                  textAlign: TextAlign.right,
                  style: TextStyle(fontSize: 13, color: c.inkSoft),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: Stack(
              children: [
                LinearProgressIndicator(
                  value: p.total == 0 ? 0 : p.learned / p.total,
                  minHeight: 6,
                  color: c.aiWash,
                  backgroundColor: c.sunken,
                ),
                LinearProgressIndicator(
                  value: p.total == 0 ? 0 : p.known / p.total,
                  minHeight: 6,
                  color: c.matcha,
                  backgroundColor: Colors.transparent,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DayRow extends StatelessWidget {
  const _DayRow({
    required this.day,
    required this.isToday,
    required this.plan,
    required this.onTap,
  });

  final DateTime day;
  final bool isToday;
  final DayPlan plan;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(Radii.row),
          child: Ink(
            decoration: c
                .cardBox(radius: Radii.row)
                .copyWith(
                  border: Border.all(
                    color: isToday ? c.ai : c.edge,
                    width: isToday ? 1.5 : 1,
                  ),
                ),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: Row(
              children: [
                SizedBox(
                  width: 76,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        dayLabel(day),
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: isToday ? c.ai : c.ink,
                        ),
                      ),
                      if (isToday)
                        Text(
                          'Hôm nay',
                          style: TextStyle(fontSize: 12, color: c.ai),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: Text(
                    plan.label,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.35,
                      color: plan.isEmpty ? c.inkFaint : c.ink,
                    ),
                  ),
                ),
                Icon(Icons.arrow_drop_down_rounded, color: c.inkFaint),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Danh sách chọn nhiều cho một ngày. Trả null nếu đóng mà không lưu.
Future<DayPlan?> showDayPlanPicker(
  BuildContext context, {
  required String title,
  required DayPlan initial,
}) {
  return showModalBottomSheet<DayPlan>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _DayPlanPicker(title: title, initial: initial),
  );
}

class _DayPlanPicker extends StatefulWidget {
  const _DayPlanPicker({required this.title, required this.initial});
  final String title;
  final DayPlan initial;

  @override
  State<_DayPlanPicker> createState() => _DayPlanPickerState();
}

class _DayPlanPickerState extends State<_DayPlanPicker> {
  late final Set<int> _lessons = {...widget.initial.lessons};
  late bool _starred = widget.initial.starred;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final scope = AppScope.of(context);
    final lessons = scope.vocabulary.lessons;
    final starredCount = scope.progress.starredCount;
    final draft = DayPlan(lessons: _lessons, starred: _starred);
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.82,
      ),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(Radii.sheet),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 14),
          Text(
            'NỘI DUNG ${widget.title.toUpperCase()}',
            style: TextStyle(
              fontSize: 12,
              letterSpacing: 1.2,
              fontWeight: FontWeight.w600,
              color: c.inkFaint,
            ),
          ),
          const SizedBox(height: 8),
          Flexible(
            child: ListView.builder(
              itemCount: lessons.length + 1,
              itemBuilder: (context, i) {
                if (i == 0) {
                  return CheckboxListTile(
                    value: _starred,
                    onChanged: (v) => setState(() => _starred = v ?? false),
                    title: const Text('Từ chưa nhớ'),
                    subtitle: Text('$starredCount từ trong "Cần học lại"'),
                    activeColor: c.ai,
                  );
                }
                final l = lessons[i - 1];
                return CheckboxListTile(
                  value: _lessons.contains(l.number),
                  onChanged: (v) => setState(() {
                    if (v ?? false) {
                      _lessons.add(l.number);
                    } else {
                      _lessons.remove(l.number);
                    }
                  }),
                  title: Text(l.label),
                  subtitle: Text(() {
                    final scope = AppScope.of(context);
                    final p = lessonProgress([
                      for (final w in scope.vocabulary.byLessons({l.number}))
                        w.id,
                    ], scope.progress.of);
                    return p.learned == 0
                        ? '${l.count} từ'
                        : '${l.count} từ · đã học ${p.learned} · '
                              'thuộc ${p.known}';
                  }()),
                  activeColor: c.ai,
                  dense: true,
                );
              },
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              8,
              16,
              12 + MediaQuery.of(context).padding.bottom,
            ),
            child: Row(
              children: [
                TextButton(
                  onPressed: draft.isEmpty
                      ? null
                      : () => setState(() {
                          _lessons.clear();
                          _starred = false;
                        }),
                  child: const Text('Bỏ chọn hết'),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: () => Navigator.pop(context, draft),
                    child: const Text('Lưu'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
