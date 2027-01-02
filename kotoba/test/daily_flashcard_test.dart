import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:mnn_flashcard/data/daily_flashcard.dart';
import 'package:mnn_flashcard/data/progress_store.dart';
import 'package:mnn_flashcard/data/settings_store.dart';
import 'package:mnn_flashcard/data/srs.dart';
import 'package:mnn_flashcard/data/vocabulary.dart';

/// Ba giai đoạn của buổi flashcard: lướt bài 1–6, học đều, bị ngập.
void main() {
  late Vocabulary vocab;
  setUpAll(() {
    vocab = Vocabulary.fromJson(
      jsonDecode(File('assets/vocabulary.json').readAsStringSync())
          as Map<String, dynamic>,
    );
  });

  DailyFlashcard make(SettingsStore s, ProgressStore p, int seed) =>
      DailyFlashcard(
        settings: s,
        progress: p,
        vocabulary: vocab,
        rng: Random(seed),
      );

  /// Học hết buổi hôm đó, nhớ [rate] phần số thẻ (theo thứ tự cố định).
  SrsSession studyDay(DailyFlashcard fc, DateTime day, {double rate = 0.8}) {
    final s = fc.today(day);
    var i = 0;
    while (!s.done) {
      final c = s.current!;
      final ok = c.repeat > 0 || (i++ % 10) < rate * 10;
      fc.answer(s, remembered: ok);
    }
    return s;
  }

  test('1) chưa lướt xong bài 1–6: không từ mới, cả 150 thẻ để ôn', () {
    final s = SettingsStore.inMemory();
    final p = ProgressStore.inMemory();
    final fc = make(s, p, 1);
    final day1 = fc.today(DateTime(2027, 1, 2, 8));
    expect(day1.left.fresh, 0);
    expect(day1.cards.length, 150);
    expect(vocab.byLessons({7}).every((w) => p.of(w.id).level == 0), isTrue);

    // Học vài ngày (nhớ 50%) tới khi lướt hết: trong lúc đó không có từ mới.
    var day = DateTime(2027, 1, 2, 8);
    var sweptOn = -1;
    for (var d = 0; d < 10; d++) {
      final session = studyDay(fc, day, rate: 0.5);
      if (s.srsUnswept.isNotEmpty) {
        expect(session.left.fresh, 0);
        expect(
          {for (final c in session.cards) c.id}.length,
          lessThanOrEqualTo(150),
        );
      } else if (sweptOn < 0) {
        sweptOn = d;
      }
      day = day.add(const Duration(days: 1));
    }
    expect(sweptOn, inInclusiveRange(1, 6)); // lướt xong trong vài ngày
  });

  test(
    '2) lướt xong: 15 từ mới bài 7 + tối đa 135 ôn, ôn chưa hết vẫn có mới',
    () {
      final s = SettingsStore.inMemory();
      final p = ProgressStore.inMemory();
      final fc = make(s, p, 2);
      var day = DateTime(2027, 1, 2, 8);
      while (s.srsUnswept.isNotEmpty || s.srsSession == null) {
        studyDay(fc, day, rate: 0.5);
        day = day.add(const Duration(days: 1));
      }
      final next = fc.today(day);
      final ids = {for (final c in next.cards) c.id};
      expect(next.left.fresh, 15);
      expect(
        next.cards
            .where((c) => c.kind == CardKind.learn)
            .every((c) => c.id.startsWith('7:')),
        isTrue,
      );
      expect(ids.length, lessThanOrEqualTo(150));
      expect(next.left.review + next.left.relearn, lessThanOrEqualTo(135));
    },
  );

  test('3) ngập thật (hơn 135 từ trễ ≥3 ngày): dừng từ mới, 150 thẻ ôn', () {
    final s = SettingsStore.inMemory();
    final p = ProgressStore.inMemory();
    final fc = make(s, p, 3);
    fc.today(DateTime(2027, 1, 2, 8)); // gieo bài 1–6
    s.srsUnswept = []; // coi như đã lướt xong
    // Nghỉ 5 ngày: ~300 từ trễ ≥3 ngày.
    final flooded = fc.today(DateTime(2027, 1, 7, 8));
    expect(flooded.left.fresh, 0);
    expect(flooded.cards.length, 150);

    // Bớt nợ xuống dưới 135 từ trễ ≥3 ngày thì từ mới tự mở lại.
    final pp = ProgressStore.inMemory();
    final ss = SettingsStore.inMemory()
      ..srsSeeded = true
      ..srsSeedAll = true;
    final ids = [
      for (final w in vocab.byLessons({1, 2, 3})) w.id,
    ];
    pp.putAll({
      for (final id in ids.take(100))
        id: const WordProgress(level: 2, due: '2027-01-01'),
    });
    final ok = make(ss, pp, 4).today(DateTime(2027, 1, 7, 8));
    expect(ok.left.fresh, 15);
    expect(ok.left.review, 100);
  });

  test('con số chỉnh được: tổng 80, từ mới 8 → ôn tối đa 72', () {
    final s = SettingsStore.inMemory()
      ..srsSeeded = true
      ..srsSeedAll = true
      ..srsDailyCards = 80
      ..srsNewPerDay = 8;
    final p = ProgressStore.inMemory();
    final ids = [
      for (final w in vocab.byLessons({1, 2, 3, 4})) w.id,
    ];
    p.putAll({
      for (final id in ids.take(150))
        id: const WordProgress(level: 2, due: '2027-01-07'),
    });
    final session = make(s, p, 5).today(DateTime(2027, 1, 7, 8));
    expect(session.left.fresh, 8);
    expect(session.left.review, 72);
  });

  test(
    'máy đã gieo kiểu cũ (25 từ/ngày): kéo về hạn hôm nay, bù buổi đang học',
    () {
      final s = SettingsStore.inMemory()..srsSeeded = true;
      final p = ProgressStore.inMemory();
      final ids = [for (final w in vocab.byLessons(seededLessons)) w.id];
      p.putAll({
        for (var i = 0; i < ids.length; i++)
          ids[i]: WordProgress(level: 1, due: addDays('2027-01-02', i ~/ 25)),
      });
      s.srsSession = SrsSession(
        day: '2027-01-02',
        cards: [for (final id in ids.take(25)) SrsCard(id, CardKind.review)],
      ).toJson();
      final session = make(s, p, 6).today(DateTime(2027, 1, 2, 20));
      expect({for (final c in session.cards) c.id}.length, 150);
      expect(ids.every((id) => p.of(id).due == '2027-01-02'), isTrue);
      expect(s.srsUnswept.length, ids.length - 25);
      expect(s.srsSeedAll, isTrue);
    },
  );

  test('"Cần học lại" nằm trong 135 thẻ ôn; thẻ quay lại không tính thêm', () {
    final s = SettingsStore.inMemory()
      ..srsSeeded = true
      ..srsSeedAll = true;
    final p = ProgressStore.inMemory();
    final ids = [
      for (final w in vocab.byLessons({1, 2, 3, 4, 5, 6})) w.id,
    ];
    p.putAll({
      for (final id in ids.take(200))
        id: const WordProgress(level: 2, due: '2027-01-07'),
    });
    final starred = ids.skip(200).take(30).toList();
    for (final id in starred) {
      p.setStarred(id, true);
    }
    final fc = make(s, p, 7);
    final session = fc.today(DateTime(2027, 1, 7, 8));
    expect(session.left.fresh, 15);
    expect(session.left.relearn, greaterThan(0));
    expect(session.left.review + session.left.relearn, 135);
    Set<String> distinct() => {for (final c in session.cards) c.id};
    expect(distinct().length, 150);

    // Quên 20 thẻ đầu: thẻ quay lại trong buổi, số từ vẫn 150.
    final before = session.cards.length;
    for (var k = 0; k < 20; k++) {
      fc.answer(session, remembered: false);
    }
    expect(session.cards.length, greaterThan(before));
    expect(distinct().length, 150);
  });

  test('bấm X giữa chừng, mở lại trong ngày: học tiếp, không thêm từ mới', () {
    final s = SettingsStore.inMemory()
      ..srsSeeded = true
      ..srsSeedAll = true;
    final p = ProgressStore.inMemory();
    final ids = [
      for (final w in vocab.byLessons({1, 2})) w.id,
    ];
    p.putAll({
      for (final id in ids.take(40))
        id: const WordProgress(level: 2, due: '2027-01-07'),
    });
    final first = make(s, p, 8).today(DateTime(2027, 1, 7, 8));
    final fc = make(s, p, 8);
    for (var k = 0; k < 10; k++) {
      fc.answer(first, remembered: k.isEven);
    }
    final cards = jsonEncode(first.toJson()['cards']);
    final learned = {
      for (final w in vocab.words)
        if (p.of(w.id).level > 0) w.id,
    };

    // Mở lại (app mới, đối tượng mới) lúc 21h cùng ngày.
    final again = make(s, p, 99).today(DateTime(2027, 1, 7, 21));
    expect(again.pos, first.pos);
    expect(again.remembered, first.remembered);
    expect(again.forgot, first.forgot);
    expect(jsonEncode(again.toJson()['cards']), cards);
    expect(again.current!.id, first.current!.id);
    expect(again.left.fresh, first.left.fresh);
    // Không phát thêm từ mới ngoài buổi đã xếp.
    expect({
      for (final w in vocab.words)
        if (p.of(w.id).level > 0) w.id,
    }, learned);

    // Học xong rồi mở lại vẫn là buổi đã xong, không xếp buổi mới.
    while (!again.done) {
      fc.answer(again, remembered: true);
    }
    final done = make(s, p, 5).today(DateTime(2027, 1, 7, 23));
    expect(done.done, isTrue);
    expect(done.cards.length, again.cards.length);
  });
}
