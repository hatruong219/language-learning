import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../data/daily_plan.dart';
import '../data/review_schedule.dart';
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
      listenable: s,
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
          ],
        );
      },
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
                  subtitle: Text('${l.count} từ'),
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
