import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:mnn_flashcard/data/srs.dart';
import 'package:mnn_flashcard/data/word_progress.dart';

void main() {
  const today = '2027-01-01';
  WordProgress review(
    WordProgress p, {
    required bool ok,
    String day = today,
    int seed = 1,
  }) => applyAnswer(
    p,
    CardKind.review,
    remembered: ok,
    today: day,
    rng: Random(seed),
  );

  group('applyAnswer', () {
    test('nhớ thì lên mức, hẹn 1 → 3 → 7 → 14 ngày (±10% từ 7 ngày)', () {
      var p = const WordProgress(level: 1, due: today);
      p = review(p, ok: true);
      expect(p.level, 2);
      expect(p.due, '2027-01-04');
      p = review(p, ok: true);
      expect(p.level, 3);
      expect(p.due, isIn(['2027-01-07', '2027-01-08', '2027-01-09']));
      p = review(p, ok: true);
      expect(p.level, 4);
      final d = DateTime.parse(p.due!).difference(DateTime(2027)).inDays;
      expect(d, inInclusiveRange(13, 15));
    });

    test('mức 7 nhớ vẫn là mức 7, hẹn ~120 ngày (108–132)', () {
      for (var seed = 0; seed < 50; seed++) {
        final p = review(
          const WordProgress(level: 7, due: today),
          ok: true,
          seed: seed,
        );
        expect(p.level, 7);
        final d = DateTime.parse(p.due!).difference(DateTime(2027)).inDays;
        expect(d, inInclusiveRange(108, 132));
      }
    });

    test('quên ở mức 6: lùi 2 mức (còn 4), mai ôn, vào Cần học lại', () {
      final p = review(const WordProgress(level: 6, due: today), ok: false);
      expect(p.level, 4);
      expect(p.due, '2027-01-02');
      expect(p.starred, isTrue);
      expect(p.lapses, 1);
      // Mức 2 quên thì thấp nhất mức 1.
      expect(
        review(const WordProgress(level: 2, due: today), ok: false).level,
        1,
      );
    });

    test(
      'học lại: nhớ 1 lần là ra, hẹn theo mức hiện tại (không tăng mức)',
      () {
        const p = WordProgress(starred: true, level: 4, due: today);
        final ok = applyAnswer(
          p,
          CardKind.relearn,
          remembered: true,
          today: today,
        );
        expect(ok.starred, isFalse);
        expect(ok.level, 4);
        final d = DateTime.parse(ok.due!).difference(DateTime(2027)).inDays;
        expect(d, inInclusiveRange(13, 15));
        // Quên tiếp: mai ôn lại, không trừ thêm mức.
        final ng = applyAnswer(
          p,
          CardKind.relearn,
          remembered: false,
          today: today,
        );
        expect(ng.level, 4);
        expect(ng.starred, isTrue);
        expect(ng.due, '2027-01-02');
        // Dữ liệu cũ còn "phải nhớ 3 lần": giờ nhớ 1 lần là ra luôn.
        final old = applyAnswer(
          const WordProgress(starred: true, recallNeed: 3),
          CardKind.relearn,
          remembered: true,
          today: today,
        );
        expect(old.starred, isFalse);
        expect(old.level, 1);
        expect(old.due, '2027-01-02');
      },
    );

    test('trễ hạn mà vẫn nhớ: khoảng cách ≥ số ngày đã nhớ, tối đa 365', () {
      // Mức 3 (7 ngày) trễ 40 ngày → đã nhớ 47 ngày → lần sau ≥ 47 ngày.
      final p = review(
        const WordProgress(level: 3, due: '2026-11-22'),
        ok: true,
      );
      expect(p.level, 4);
      expect(DateTime.parse(p.due!).difference(DateTime(2027)).inDays, 47);
      // Mức 7 trễ 300 ngày → chặn 365.
      final q = review(
        const WordProgress(level: 7, due: '2026-03-07'),
        ok: true,
      );
      expect(DateTime.parse(q.due!).difference(DateTime(2027)).inDays, 365);
    });

    test('từ mới: kiểm tra xong là mức 1, mai ôn', () {
      final p = applyAnswer(
        const WordProgress(),
        CardKind.test,
        remembered: false,
        today: today,
      );
      expect(p.level, 1);
      expect(p.due, '2027-01-02');
      expect(p.starred, isFalse);
    });

    test('lưu/đọc JSON giữ mức, ngày, số lần quên', () {
      const p = WordProgress(level: 5, due: today, lapses: 4, correct: 2);
      final back = WordProgress.fromJson(p.toJson());
      expect(back.level, 5);
      expect(back.due, today);
      expect(back.lapses, 4);
      expect(WordProgress.fromJson(const {'c': 1}).level, 0);
    });
  });

  group('buildSession', () {
    List<String> ids(int lesson, int n) => [
      for (var i = 0; i < n; i++) '$lesson:w$i',
    ];

    test('không bao giờ quá 150 thẻ, dù 300 từ tới hạn (nghỉ 3 tuần)', () {
      final all = [for (var l = 1; l <= 6; l++) ...ids(l, 50)];
      final map = {
        for (final id in all)
          id: const WordProgress(level: 1, due: '2026-12-10'),
      };
      final cards = buildSession(
        orderedIds: all,
        progressOf: (id) => map[id] ?? const WordProgress(),
        today: today,
        rng: Random(1),
      );
      expect(cards.length, 150);
      expect(cards.every((c) => c.kind == CardKind.review), isTrue);
      // Ngẫu nhiên giữa các bài, không phải toàn bài 1.
      final lessons = {for (final c in cards) c.id.split(':').first};
      expect(lessons.length, greaterThan(3));
    });

    test(
      'quá tải: (ngày trễ ÷ khoảng cách) nhỏ trước, bằng nhau ngẫu nhiên',
      () {
        // Bài 1: mức 1 trễ 5 ngày (5/1). Bài 2: mức 7 trễ 5 ngày (5/120).
        // Bài 3: đúng hạn (0). Bài 4: mức 2 trễ 3 ngày (3/3).
        final map = <String, WordProgress>{
          for (final id in ids(1, 60))
            id: const WordProgress(level: 1, due: '2026-12-27'),
          for (final id in ids(2, 60))
            id: const WordProgress(level: 7, due: '2026-12-27'),
          for (final id in ids(3, 60))
            id: const WordProgress(level: 5, due: today),
          for (final id in ids(4, 60))
            id: const WordProgress(level: 2, due: '2026-12-29'),
        };
        final all = [for (var l = 1; l <= 4; l++) ...ids(l, 60)];
        final cards = buildSession(
          orderedIds: all,
          progressOf: (id) => map[id]!,
          today: today,
          rng: Random(2),
        );
        final picked = {for (final c in cards) c.id};
        expect(picked.length, 150);
        expect(picked.containsAll(ids(3, 60)), isTrue); // đúng hạn
        expect(
          picked.containsAll(ids(2, 60)),
          isTrue,
        ); // trễ ít so với 120 ngày
        expect(picked.intersection(ids(4, 60).toSet()).length, 30);
        expect(
          picked.intersection(ids(1, 60).toSet()),
          isEmpty,
        ); // trễ nặng nhất
      },
    );

    test(
      'từ mới: luôn 15 từ dù ngập ôn; bài nhỏ nhất, trong bài ngẫu nhiên',
      () {
        final all = [
          ...ids(1, 10),
          ...ids(7, 48),
          ...ids(8, 40),
          ...ids(9, 110),
        ];
        final map = {
          for (final id in ids(1, 10))
            id: const WordProgress(level: 2, due: today),
        };
        WordProgress of(String id) => map[id] ?? const WordProgress();
        final cards = buildSession(
          orderedIds: all,
          progressOf: of,
          today: today,
          rng: Random(3),
        );
        final learn = [
          for (final c in cards)
            if (c.kind == CardKind.learn) c.id,
        ];
        expect(learn.length, 15);
        expect(learn.every((id) => id.startsWith('7:')), isTrue);
        expect(learn, isNot(ids(7, 15))); // không phải 15 từ đầu bài
        // Mỗi cụm 5 từ: xem trước rồi kiểm tra.
        expect(cards[10].kind, CardKind.learn);
        expect(
          cards.sublist(15, 20).every((c) => c.kind == CardKind.test),
          true,
        );

        // Ngập ôn (quá 150 tới hạn) vẫn có đủ 15 từ mới, ôn 135.
        final heavy = {
          for (final id in [...ids(1, 10), ...ids(8, 40), ...ids(9, 110)])
            id: const WordProgress(level: 3, due: today),
        };
        final c2 = buildSession(
          orderedIds: all,
          progressOf: (id) => heavy[id] ?? const WordProgress(),
          today: today,
        );
        expect(c2.where((c) => c.kind == CardKind.learn).length, 15);
        expect(c2.where((c) => c.kind == CardKind.review).length, 135);
      },
    );

    test('Cần học lại vào buổi, có chỗ riêng dù ôn nhiều', () {
      final all = [...ids(1, 200), ...ids(2, 5)];
      final map = {
        for (final id in ids(1, 200))
          id: const WordProgress(level: 1, due: today),
        for (final id in ids(2, 5))
          id: const WordProgress(starred: true, recallNeed: 3, level: 1),
      };
      final cards = buildSession(
        orderedIds: all,
        progressOf: (id) => map[id]!,
        today: today,
      );
      expect(cards.where((c) => c.kind == CardKind.relearn).length, 5);
      expect(cards.length, 150);
    });
  });

  group('SrsSession', () {
    test('quên thì hiện lại sau 5 thẻ tới khi nhớ đúng 2 lần', () {
      final s = SrsSession(
        day: today,
        cards: [for (var i = 0; i < 8; i++) SrsCard('w$i', CardKind.review)],
      );
      s.answer(remembered: false); // w0
      expect(s.cards[6].id, 'w0');
      expect(s.cards[6].repeat, 2);
      for (var i = 0; i < 5; i++) {
        s.answer(remembered: true);
      }
      expect(s.current!.id, 'w0');
      s.answer(remembered: true); // còn 1 lần
      expect(s.cards.skip(s.pos).where((c) => c.id == 'w0').single.repeat, 1);
      expect(s.remembered, 5);
      expect(s.forgot, 1);
      while (!s.done) {
        s.answer(remembered: true);
      }
      expect(s.cards.where((c) => c.id == 'w0').length, 3);
    });

    test('còn ít thẻ thì xếp cuối', () {
      final s = SrsSession(
        day: today,
        cards: [
          const SrsCard('a', CardKind.review),
          const SrsCard('b', CardKind.review),
        ],
      );
      s.answer(remembered: false);
      expect(s.cards.last.id, 'a');
    });

    test('lưu giữa chừng rồi mở lại học tiếp đúng chỗ', () {
      final s = SrsSession(
        day: today,
        cards: [
          const SrsCard('a', CardKind.review, jpFront: false),
          const SrsCard('b', CardKind.learn),
          const SrsCard('b', CardKind.test),
        ],
      );
      s.answer(remembered: true);
      final back = SrsSession.fromJson(s.toJson())!;
      expect(back.pos, 1);
      expect(back.current!.kind, CardKind.learn);
      expect(back.cards.first.jpFront, isFalse);
      expect(back.left, (review: 0, relearn: 0, fresh: 1));
      expect(SrsSession.fromJson({'day': 1}), isNull);
    });
  });

  test('gieo bài 1–6: mức 1 trừ từ chưa nhớ, 25 từ/ngày, xáo giữa các bài', () {
    final all = [
      for (var l = 1; l <= 6; l++)
        for (var i = 0; i < 50; i++) '$l:w$i',
    ];
    final map = {'1:w0': const WordProgress(starred: true)};
    final seeded = seedLevels(
      ids: all,
      progressOf: (id) => map[id] ?? const WordProgress(),
      today: today,
      rng: Random(4),
    );
    expect(seeded.length, 299);
    expect(seeded.containsKey('1:w0'), isFalse);
    expect(seeded.values.every((p) => p.level == 1), isTrue);
    final perDay = <String, int>{};
    for (final p in seeded.values) {
      perDay[p.due!] = (perDay[p.due!] ?? 0) + 1;
    }
    expect(perDay[today], 25);
    expect(perDay.length, 12);
    final firstDay = {
      for (final e in seeded.entries)
        if (e.value.due == today) e.key.split(':').first,
    };
    expect(firstDay.length, greaterThan(2));
  });

  test('tiến độ bài: đã học / thuộc, thuộc 90% là thuộc bài', () {
    final map = {
      'a': const WordProgress(level: 4),
      'b': const WordProgress(level: 7),
      'c': const WordProgress(starred: true, level: 5),
      'd': const WordProgress(level: 1),
    };
    final p = lessonProgress(
      ['a', 'b', 'c', 'd', 'e'],
      (id) => map[id] ?? const WordProgress(),
    );
    expect(p, (learned: 4, known: 2, total: 5));
    expect(lessonMastered(p), isFalse);
    expect(lessonMastered((learned: 10, known: 9, total: 10)), isTrue);
  });

  test('addDays qua tháng, qua năm', () {
    expect(addDays('2026-12-31', 1), '2027-01-01');
    expect(addDays('2027-01-30', 3), '2027-02-02');
  });
}
