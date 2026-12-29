/// Lịch học từ vựng mỗi ngày: ngày nào học những bài nào, có kèm "từ chưa nhớ"
/// hay không.
///
/// Thuần logic, không đụng giờ hệ thống — bên ngoài truyền `today` vào để test.
library;

import 'review_schedule.dart';
import 'vocabulary.dart';

/// Nội dung học của một ngày.
class DayPlan {
  const DayPlan({this.lessons = const {}, this.starred = false});

  /// Mã lưu cho mục "Từ chưa nhớ". Bài lưu bằng số bài dạng chuỗi.
  static const starredToken = 'starred';

  final Set<int> lessons;

  /// Kèm những từ đang nằm trong "Cần học lại" (từ gắn sao).
  final bool starred;

  bool get isEmpty => lessons.isEmpty && !starred;

  factory DayPlan.decode(List<String> tokens) {
    final lessons = <int>{};
    var starred = false;
    for (final t in tokens) {
      if (t == starredToken) {
        starred = true;
      } else {
        final n = int.tryParse(t);
        if (n != null) lessons.add(n);
      }
    }
    return DayPlan(lessons: lessons, starred: starred);
  }

  List<String> encode() => [
    for (final n in (lessons.toList()..sort())) '$n',
    if (starred) starredToken,
  ];

  /// "Bài 1, Bài 2, Từ chưa nhớ" — đúng như ô nội dung trong bảng tuần.
  String get label {
    if (isEmpty) return 'Chưa chọn';
    return [
      for (final n in (lessons.toList()..sort())) 'Bài $n',
      if (starred) 'Từ chưa nhớ',
    ].join(', ');
  }

  @override
  bool operator ==(Object other) =>
      other is DayPlan &&
      other.starred == starred &&
      other.lessons.length == lessons.length &&
      other.lessons.containsAll(lessons);

  @override
  int get hashCode => Object.hash(starred, Object.hashAllUnordered(lessons));
}

/// Bảy ngày bắt đầu từ [today] (bỏ giờ phút).
List<DateTime> weekFrom(DateTime today) {
  final d = DateTime(today.year, today.month, today.day);
  return [for (var i = 0; i < 7; i++) DateTime(d.year, d.month, d.day + i)];
}

const _weekdays = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];

/// `T3 29/12`.
String dayLabel(DateTime d) =>
    '${_weekdays[d.weekday - 1]} ${d.day.toString().padLeft(2, '0')}/'
    '${d.month.toString().padLeft(2, '0')}';

/// Điền những ngày còn trống trong tuần: mỗi ngày [perDay] bài nối tiếp bài
/// lớn nhất đã xếp, kèm "Từ chưa nhớ". Ngày đã chọn thì giữ nguyên.
///
/// Trả về map dayKey → kế hoạch MỚI cho những ngày được điền.
Map<String, DayPlan> autofillWeek({
  required DateTime today,
  required Map<String, DayPlan> plans,
  required List<int> lessonNumbers,
  int perDay = 2,
}) {
  if (lessonNumbers.isEmpty) return const {};
  final sorted = [...lessonNumbers]..sort();
  var last = 0;
  for (final p in plans.values) {
    for (final n in p.lessons) {
      if (n > last) last = n;
    }
  }
  final out = <String, DayPlan>{};
  for (final day in weekFrom(today)) {
    final key = dayKey(day);
    final existing = plans[key];
    if (existing != null && !existing.isEmpty) {
      for (final n in existing.lessons) {
        if (n > last) last = n;
      }
      continue;
    }
    final picked = <int>{};
    for (var i = 0; i < perDay; i++) {
      final next = sorted.firstWhere(
        (n) => n > last,
        orElse: () => sorted.first,
      );
      picked.add(next);
      last = next;
    }
    out[key] = DayPlan(lessons: picked, starred: true);
  }
  return out;
}

/// Một nhóm từ trong màn học: tiêu đề + từ.
class StudySection {
  const StudySection(this.title, this.words);
  final String title;
  final List<Word> words;
}

/// Các nhóm từ của một ngày: từng bài theo thứ tự, rồi "Từ chưa nhớ" (bỏ những
/// từ đã có trong các bài phía trên để không hỏi hai lần).
List<StudySection> sectionsFor(
  DayPlan plan,
  Vocabulary vocab,
  List<String> starredIds,
) {
  final out = <StudySection>[];
  final seen = <String>{};
  for (final n in (plan.lessons.toList()..sort())) {
    final words = vocab.byLessons({n});
    if (words.isEmpty) continue;
    seen.addAll(words.map((w) => w.id));
    out.add(StudySection('Bài $n', words));
  }
  if (plan.starred) {
    final words = vocab
        .byIds(starredIds)
        .where((w) => !seen.contains(w.id))
        .toList();
    if (words.isNotEmpty) out.add(StudySection('Từ chưa nhớ', words));
  }
  return out;
}
