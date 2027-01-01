/// Lặp lại ngắt quãng cho từ vựng: xếp buổi flashcard mỗi ngày.
///
/// Mỗi từ có mức nhớ 0–7 ([WordProgress.level]). Nhớ thì lên một mức và hẹn
/// ôn lại sau 1 → 3 → 7 → 14 → 30 → 60 → 120 ngày; quên thì lùi 2 mức và vào
/// danh sách "Cần học lại" (mai ôn lại, nhớ một lần là ra). Mức cao nhất vẫn
/// ôn lại.
///
/// Một ngày tính từ 0h tới 24h. Buổi học chốt MỘT lần lúc mở đầu tiên trong
/// ngày rồi lưu lại ([SrsSession]): thoát giữa chừng thì lần sau học tiếp, qua
/// ngày thì bỏ buổi cũ, xếp buổi mới.
///
/// Thuần logic, không đụng giờ hệ thống hay kho lưu — để test được.
library;

import 'dart:math';

import 'review_schedule.dart' show dayKey;
import 'word_progress.dart';

/// `2027-01-01` + 3 → `2027-01-04`.
String addDays(String day, int n) {
  final d = DateTime.parse(day);
  return dayKey(DateTime(d.year, d.month, d.day + n));
}

enum CardKind {
  /// Từ đã học tới hạn ôn.
  review,

  /// Từ trong "Cần học lại".
  relearn,

  /// Từ mới: xem chữ + nghĩa trước, chưa chấm.
  learn,

  /// Từ mới: kiểm tra ngay sau khi xem cả cụm.
  test,
}

class SrsCard {
  const SrsCard(this.id, this.kind, {this.jpFront = true, this.repeat = 0});

  final String id;
  final CardKind kind;

  /// true: mặt trước tiếng Nhật, nhớ nghĩa. false: mặt trước nghĩa, nhớ chữ.
  final bool jpFront;

  /// > 0: thẻ hiện lại trong buổi sau khi bấm "Chưa nhớ", còn phải nhớ đúng
  /// ngần này lần nữa. Lượt hiện lại KHÔNG đổi mức nhớ hay ngày ôn.
  final int repeat;

  Map<String, dynamic> toJson() => {
    'i': id,
    'k': kind.index,
    if (!jpFront) 'v': 1,
    if (repeat != 0) 'r': repeat,
  };

  factory SrsCard.fromJson(Map<String, dynamic> j) => SrsCard(
    j['i'] as String,
    CardKind.values[(j['k'] as int).clamp(0, CardKind.values.length - 1)],
    jpFront: j['v'] != 1,
    repeat: (j['r'] ?? 0) as int,
  );
}

/// Các con số giới hạn một buổi.
class SrsLimits {
  const SrsLimits({
    this.dailyCards = 150,
    this.maxRelearn = 50,
    this.newPerDay = 15,
  });

  /// Tổng số từ mỗi buổi (ôn + học lại + mới). Dư thì dời sang hôm sau: nghỉ
  /// lâu quay lại cũng không bị dồn cả đống.
  final int dailyCards;

  /// Học lại tối đa ngần này từ "Cần học lại" mỗi ngày.
  final int maxRelearn;

  /// Từ mới mỗi ngày (nằm trong [dailyCards], luôn được giữ chỗ).
  final int newPerDay;
}

/// Từ mới chia cụm ngần này: xem cả cụm rồi kiểm tra xáo trộn.
const clusterSize = 5;

/// Hiện lại thẻ vừa quên sau ít nhất ngần này thẻ.
const repeatGap = 5;

/// Thẻ vừa quên phải nhớ đúng ngần này lần trong buổi.
const repeatTarget = 2;

/// Quên thì lùi ngần này mức (thấp nhất mức 1).
const lapseDrop = 2;

/// Khoảng cách dài nhất (ngày), kể cả khi được thưởng vì trễ mà vẫn nhớ.
const maxIntervalDays = 365;

/// Mức từ đó mặt trước có thể là nghĩa (hai chiều ngẫu nhiên).
const bothWaysFrom = 3;

bool _jpFront(int level, Random rng) =>
    level < bothWaysFrom ? true : rng.nextBool();

/// Xếp buổi học [today].
///
/// [orderedIds] là mọi từ theo thứ tự giáo trình (bài 1 → 50) để từ mới lấy
/// đúng thứ tự bài.
List<SrsCard> buildSession({
  required List<String> orderedIds,
  required WordProgress Function(String id) progressOf,
  required String today,
  SrsLimits limits = const SrsLimits(),
  bool allowNew = true,
  Random? rng,
}) {
  final r = rng ?? Random();
  final starred = <String>[];
  final due = <String>[];
  for (final id in orderedIds) {
    final p = progressOf(id);
    if (p.starred) {
      starred.add(id);
    } else if (p.level > 0 && (p.due == null || p.due!.compareTo(today) <= 0)) {
      due.add(id);
    }
  }
  // Thứ tự lấy khi quá tải: (số ngày trễ ÷ khoảng cách đã hẹn) nhỏ trước —
  // từ còn nhiều khả năng nhớ được ôn trước (trễ 7 ngày là nhỏ với từ 120
  // ngày nhưng rất lớn với từ 3 ngày); bằng nhau thì NGẪU NHIÊN (không theo
  // thứ tự bài, không thì ngày nào cũng toàn bài 1).
  final key = {for (final id in due) id: r.nextDouble()};
  final todayDate = DateTime.parse(today);
  double lateness(String id) {
    final p = progressOf(id);
    final d = p.due;
    if (d == null) return 0;
    final late = todayDate.difference(DateTime.parse(d)).inDays;
    return late / WordProgress.intervals[p.level];
  }

  final late = {for (final id in due) id: lateness(id)};
  due.sort((a, b) {
    final byLate = late[a]!.compareTo(late[b]!);
    return byLate != 0 ? byLate : key[a]!.compareTo(key[b]!);
  });
  // Giữ chỗ cho từ mới ([SrsLimits.newPerDay]) — ôn chưa hết vẫn phát.
  // Không phát khi: [allowNew] tắt (chưa lướt xong bài cũ), hoặc bị ngập
  // thật ([overloaded]). Hết từ mới để học thì chỗ đó trả lại cho ôn.
  final fresh = !allowNew || overloaded(due, progressOf, today, limits)
      ? <String>[]
      : newWords(
          orderedIds: orderedIds,
          progressOf: progressOf,
          count: min(limits.newPerDay, limits.dailyCards),
          rng: r,
        );
  final budget = limits.dailyCards - fresh.length;
  // 1) Ôn tới ~70% phần còn lại. 2) Học lại. 3) Còn chỗ thì ôn tiếp.
  final reviews = due.take((budget * 0.7).round()).toList();
  final relearn = (List.of(
    starred,
  )..shuffle(r)).take(min(limits.maxRelearn, budget - reviews.length)).toList();
  reviews.addAll(
    due
        .skip(reviews.length)
        .take(max(0, budget - reviews.length - relearn.length)),
  );
  reviews.shuffle(r);
  return [
    for (final id in reviews)
      SrsCard(id, CardKind.review, jpFront: _jpFront(progressOf(id).level, r)),
    for (final id in relearn)
      SrsCard(id, CardKind.relearn, jpFront: _jpFront(progressOf(id).level, r)),
    ...newCards(fresh, r),
  ];
}

/// Ngập thật: hơn (tổng thẻ − từ mới) từ đã trễ hạn từ [floodLateDays] ngày
/// trở lên — thường do nghỉ học lâu. Khi đó tạm dừng từ mới, dồn hết cho ôn.
bool overloaded(
  List<String> due,
  WordProgress Function(String id) progressOf,
  String today,
  SrsLimits limits,
) {
  final t = DateTime.parse(today);
  var late = 0;
  for (final id in due) {
    final d = progressOf(id).due;
    if (d != null && t.difference(DateTime.parse(d)).inDays >= floodLateDays) {
      late++;
    }
  }
  return late > limits.dailyCards - limits.newPerDay;
}

/// Trễ hạn từ ngần này ngày trở lên mới tính vào "ngập".
const floodLateDays = 3;

/// [count] từ chưa học, lấy ở bài nhỏ nhất còn từ chưa học (học hết bài này
/// mới sang bài sau) nhưng TRONG bài thì chọn ngẫu nhiên. Bỏ qua [exclude].
///
/// Bài đọc từ mã từ (`7:かさ` → bài 7).
List<String> newWords({
  required List<String> orderedIds,
  required WordProgress Function(String id) progressOf,
  required int count,
  Set<String> exclude = const {},
  Random? rng,
}) {
  final byLesson = <String, List<String>>{};
  for (final id in orderedIds) {
    final p = progressOf(id);
    if (p.level == 0 && !p.starred && !exclude.contains(id)) {
      byLesson.putIfAbsent(id.split(':').first, () => []).add(id);
    }
  }
  final out = <String>[];
  for (final group in byLesson.values) {
    if (out.length >= count) break;
    group.shuffle(rng ?? Random());
    out.addAll(group.take(count - out.length));
  }
  return out;
}

/// Từ mới thành thẻ: mỗi cụm 5 từ xem trước theo thứ tự, rồi kiểm tra xáo.
List<SrsCard> newCards(List<String> ids, Random rng) => [
  for (var i = 0; i < ids.length; i += clusterSize) ...[
    for (final id in ids.skip(i).take(clusterSize)) SrsCard(id, CardKind.learn),
    ...[
      for (final id in ids.skip(i).take(clusterSize))
        SrsCard(id, CardKind.test),
    ]..shuffle(rng),
  ],
];

/// Tiến độ mới của một từ sau lượt chấm ĐẦU TIÊN trong buổi.
///
/// Lượt hiện lại ([SrsCard.repeat] > 0) và thẻ xem trước không gọi hàm này.
WordProgress applyAnswer(
  WordProgress p,
  CardKind kind, {
  required bool remembered,
  required String today,
  Random? rng,
}) {
  final r = rng ?? Random();
  switch (kind) {
    case CardKind.learn:
      return p;
    case CardKind.test:
      // Từ mới: nhớ hay chưa đều hẹn mai ôn lại ở mức 1.
      return p.copyWith(level: max(p.level, 1), due: addDays(today, 1));
    case CardKind.review:
      if (!remembered) {
        // Lùi 2 mức (không về hẳn mức 1), mai ôn lại trong "Cần học lại".
        return p.copyWith(
          level: max(1, p.level - lapseDrop),
          due: addDays(today, 1),
          lapses: p.lapses + 1,
          starred: true,
          recallNeed: 0,
        );
      }
      final level = min(p.level + 1, WordProgress.maxLevel);
      // Trễ hạn mà vẫn nhớ: khoảng cách mới ít nhất bằng số ngày thực tế
      // đã nhớ được (từ lần ôn trước tới hôm nay).
      final gap = _daysSinceLastReview(p, today);
      final days = min(
        maxIntervalDays,
        max(fuzzDays(WordProgress.intervals[level], r), gap),
      );
      return p.copyWith(level: level, due: addDays(today, days));
    case CardKind.relearn:
      if (!remembered) {
        // Quên tiếp: mai ôn lại, không trừ thêm mức.
        return p.copyWith(
          level: max(1, p.level),
          due: addDays(today, 1),
          lapses: p.lapses + 1,
          starred: true,
          recallNeed: 0,
        );
      }
      // Nhớ một lần là ra khỏi "Cần học lại", hẹn theo mức hiện tại (không
      // tăng mức ở lượt này).
      final level = max(1, p.level);
      return p.copyWith(
        starred: false,
        recallNeed: 0,
        level: level,
        due: addDays(today, fuzzDays(WordProgress.intervals[level], r)),
      );
  }
}

/// Số ngày từ lần ôn trước tới [today], suy ra từ ngày hẹn và khoảng cách của
/// mức (bỏ qua phần ±10%). Chưa có ngày hẹn thì 0.
int _daysSinceLastReview(WordProgress p, String today) {
  final d = p.due;
  if (d == null || p.level == 0) return 0;
  final late = DateTime.parse(today).difference(DateTime.parse(d)).inDays;
  return WordProgress.intervals[p.level] + max(0, late);
}

/// Khoảng cách ôn ± ~10% ngẫu nhiên để các từ học cùng ngày không tới hạn
/// cùng một hôm (120 ngày → 108–132). Dưới 7 ngày giữ nguyên.
int fuzzDays(int days, Random rng) {
  if (days < 7) return days;
  final spread = max(1, (days * 0.1).round());
  return days - spread + rng.nextInt(spread * 2 + 1);
}

/// Buổi flashcard của một ngày, lưu lại được để học tiếp.
class SrsSession {
  SrsSession({
    required this.day,
    required this.cards,
    this.pos = 0,
    this.remembered = 0,
    this.forgot = 0,
  });

  final String day;
  final List<SrsCard> cards;
  int pos;

  /// Đếm lượt chấm đầu tiên (không tính lượt hiện lại).
  int remembered;
  int forgot;

  bool get done => pos >= cards.length;
  SrsCard? get current => done ? null : cards[pos];
  int get remaining => cards.length - pos;

  /// Số thẻ còn lại theo loại (xem trước + kiểm tra tính là "mới").
  ({int review, int relearn, int fresh}) get left {
    var review = 0, relearn = 0;
    final fresh = <String>{};
    for (final c in cards.skip(pos)) {
      switch (c.kind) {
        case CardKind.review:
          review++;
        case CardKind.relearn:
          relearn++;
        case CardKind.learn:
        case CardKind.test:
          fresh.add(c.id);
      }
    }
    return (review: review, relearn: relearn, fresh: fresh.length);
  }

  /// Chấm thẻ hiện tại rồi sang thẻ sau. Quên thì chèn lại sau
  /// [repeatGap] thẻ (còn ít hơn thì xếp cuối) tới khi nhớ đúng
  /// [repeatTarget] lần. Trả thẻ vừa chấm.
  SrsCard answer({required bool remembered}) {
    final c = cards[pos];
    pos++;
    if (c.kind == CardKind.learn) return c;
    if (c.repeat == 0) {
      remembered ? this.remembered++ : forgot++;
    }
    final again = remembered ? c.repeat - 1 : repeatTarget;
    if (again > 0) {
      final kind = c.kind;
      cards.insert(
        min(pos + repeatGap, cards.length),
        SrsCard(c.id, kind, jpFront: c.jpFront, repeat: again),
      );
    }
    return c;
  }

  Map<String, dynamic> toJson() => {
    'day': day,
    'pos': pos,
    'ok': remembered,
    'ng': forgot,
    'cards': [for (final c in cards) c.toJson()],
  };

  static SrsSession? fromJson(Map<String, dynamic>? j) {
    if (j == null) return null;
    try {
      final cards = [
        for (final c in j['cards'] as List)
          SrsCard.fromJson((c as Map).cast<String, dynamic>()),
      ];
      return SrsSession(
        day: j['day'] as String,
        cards: cards,
        pos: ((j['pos'] ?? 0) as int).clamp(0, cards.length),
        remembered: (j['ok'] ?? 0) as int,
        forgot: (j['ng'] ?? 0) as int,
      );
    } on Object {
      return null;
    }
  }
}

/// Lần đầu bật lặp lại ngắt quãng: từ [ids] (bài đã học) chưa có mức và
/// không nằm trong "Cần học lại" lên mức 1. Ngày ôn nạp dần [perDay] từ mỗi
/// ngày kể từ [today], xáo ngẫu nhiên giữa các bài.
Map<String, WordProgress> seedLevels({
  required List<String> ids,
  required WordProgress Function(String id) progressOf,
  required String today,
  int perDay = 25,
  Random? rng,
}) {
  final pick = [
    for (final id in ids)
      if (progressOf(id).level == 0 && !progressOf(id).starred) id,
  ]..shuffle(rng ?? Random());
  return {
    for (var i = 0; i < pick.length; i++)
      pick[i]: progressOf(
        pick[i],
      ).copyWith(level: 1, due: addDays(today, i ~/ perDay)),
  };
}

/// Số từ ở mỗi mức 0–7 trong [ids].
List<int> levelCounts(
  Iterable<String> ids,
  WordProgress Function(String id) progressOf,
) {
  final out = List<int>.filled(WordProgress.maxLevel + 1, 0);
  for (final id in ids) {
    out[progressOf(id).level]++;
  }
  return out;
}

/// Mức từ đó coi là "đã thuộc".
const knownLevel = 4;

/// Tiến độ một bài: đã học (có mức hoặc đang "Cần học lại"), đã thuộc (mức
/// ≥ [knownLevel]) trên tổng số từ.
({int learned, int known, int total}) lessonProgress(
  Iterable<String> ids,
  WordProgress Function(String id) progressOf,
) {
  var learned = 0, known = 0, total = 0;
  for (final id in ids) {
    total++;
    final p = progressOf(id);
    if (p.level > 0 || p.starred) learned++;
    if (p.level >= knownLevel && !p.starred) known++;
  }
  return (learned: learned, known: known, total: total);
}

/// Thuộc bài khi ít nhất 90% số từ đã thuộc.
bool lessonMastered(({int learned, int known, int total}) p) =>
    p.total > 0 && p.known * 10 >= p.total * 9;

/// Quên từ ngần này lần trở lên là "từ hay quên".
const frequentLapses = 4;
