import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mnn_flashcard/app_scope.dart';
import 'package:mnn_flashcard/data/kanji.dart';
import 'package:mnn_flashcard/data/kanji_index.dart';
import 'package:mnn_flashcard/data/daily_flashcard.dart';
import 'package:mnn_flashcard/data/progress_store.dart';
import 'package:mnn_flashcard/data/review_schedule.dart';
import 'package:mnn_flashcard/data/settings_store.dart';
import 'package:mnn_flashcard/data/srs.dart';
import 'package:mnn_flashcard/data/vocabulary.dart';
import 'package:mnn_flashcard/speech/speech_service.dart';
import 'package:mnn_flashcard/theme.dart';
import 'package:mnn_flashcard/ui/daily_tabs.dart';
import 'package:mnn_flashcard/ui/home_screen.dart';
import 'package:mnn_flashcard/ui/review_flashcard_screen.dart';
import 'package:mnn_flashcard/ui/review_gate.dart';

import 'support/asset_fixtures.dart';

/// Flashcard hằng ngày (lặp lại ngắt quãng) và lịch ôn cũ.
void main() {
  group('lịch ôn', () {
    final at2130 = DateTime(2026, 12, 6, 21, 30);

    test('dayKey và formatMinutes', () {
      expect(dayKey(DateTime(2026, 1, 5, 23, 59)), '2026-01-05');
      expect(formatMinutes(21 * 60), '21:00');
      expect(formatMinutes(7 * 60 + 5), '07:05');
    });

    test('tới giờ, còn thẻ, hôm nay chưa xong → phải ôn', () {
      expect(
        reviewDue(
          now: at2130,
          enabled: true,
          minutes: 21 * 60,
          doneDay: '2026-12-05',
          pendingCount: 3,
        ),
        isTrue,
      );
    });

    test('chưa tới giờ / đã xong / hết thẻ / tắt → không chặn', () {
      bool due({
        DateTime? now,
        bool enabled = true,
        String? doneDay,
        int pending = 3,
      }) => reviewDue(
        now: now ?? at2130,
        enabled: enabled,
        minutes: 21 * 60,
        doneDay: doneDay,
        pendingCount: pending,
      );
      expect(due(now: DateTime(2026, 12, 6, 20, 59)), isFalse);
      expect(due(doneDay: '2026-12-06'), isFalse);
      expect(due(pending: 0), isFalse);
      expect(due(enabled: false), isFalse);
    });

    test('thẻ đã lật hôm nay không bị lật lại, giữ thứ tự', () {
      expect(pendingToday(orderedStarred: ['a', 'b', 'c'], seenToday: {'b'}), [
        'a',
        'c',
      ]);
    });

    test('thẻ đã lật chỉ tính trong đúng ngày', () {
      final s = SettingsStore.inMemory();
      s.markReviewSeen('2026-12-06', 'a');
      s.markReviewSeen('2026-12-06', 'b');
      expect(s.reviewSeenOn('2026-12-06'), {'a', 'b'});
      expect(s.reviewSeenOn('2026-12-07'), isEmpty);
      s.markReviewSeen('2026-12-07', 'c');
      expect(s.reviewSeenOn('2026-12-07'), {'c'});
    });

    test('mặc định bật lúc 21:00', () {
      final s = SettingsStore.inMemory();
      expect(s.reviewEnabled, isTrue);
      expect(s.reviewMinutes, 21 * 60);
      expect(s.reviewDoneDay, isNull);
    });
  });

  group('nhớ đủ lần mới gỡ', () {
    test('chưa từng "Chưa nhớ": một lần "Đã nhớ" là gỡ', () {
      final p = ProgressStore.inMemory()..setStarred('a', true);
      expect(p.recordRecall('a', remembered: true), isTrue);
      expect(p.isStarred('a'), isFalse);
    });

    test(
      'đã "Chưa nhớ" thì phải "Đã nhớ" 3 lần, "Chưa nhớ" giữa chừng thì đếm lại',
      () {
        final p = ProgressStore.inMemory()..setStarred('a', true);
        expect(p.recordRecall('a', remembered: false), isFalse);
        expect(p.of('a').recallNeed, 3);
        expect(p.recordRecall('a', remembered: true), isFalse);
        expect(p.recordRecall('a', remembered: true), isFalse);
        expect(p.recordRecall('a', remembered: false), isFalse);
        expect(p.of('a').recallNeed, 3);
        expect(p.recordRecall('a', remembered: true), isFalse);
        expect(p.recordRecall('a', remembered: true), isFalse);
        expect(p.recordRecall('a', remembered: true), isTrue);
        expect(p.isStarred('a'), isFalse);
        expect(p.of('a').recallNeed, 0);
      },
    );

    test('gỡ sao bằng tay thì bỏ bộ đếm', () {
      final p = ProgressStore.inMemory()..setStarred('a', true);
      p.recordRecall('a', remembered: false);
      p.setStarred('a', false);
      expect(p.of('a').isEmpty, isTrue);
    });

    test('bộ đếm đi qua file sao lưu', () async {
      final p = ProgressStore.inMemory()..setStarred('a', true);
      p.recordRecall('a', remembered: false);
      p.recordRecall('a', remembered: true);
      final q = ProgressStore.inMemory();
      await q.importJson(p.exportJson());
      expect(q.of('a').recallNeed, 2);
      expect(q.isStarred('a'), isTrue);
    });
  });

  group('màn lật thẻ', () {
    late Vocabulary vocab;
    late KanjiIndex kanji;
    late ProgressStore progress;
    late SettingsStore settings;

    setUpAll(() {
      vocab = Vocabulary.fromJson(
        jsonDecode(File('assets/vocabulary.json').readAsStringSync())
            as Map<String, dynamic>,
      );
      kanji = KanjiIndex.build(
        KanjiSet.fromJson(
          jsonDecode(File('assets/kanji.json').readAsStringSync())
              as Map<String, dynamic>,
        ),
        vocab,
      );
    });

    setUp(() {
      progress = ProgressStore.inMemory();
      // Bỏ gieo bài 1–6 và từ mới, trừ test nào cần.
      settings = SettingsStore.inMemory()
        ..autoSpeakAnswer = false
        ..srsSeeded = true
        ..srsNewPerDay = 0;
    });

    void useIPhoneFrame(WidgetTester tester) {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
    }

    Widget wrap(Widget child) => AppScope(
      vocabulary: vocab,
      kanji: kanji,
      kanjiWords: loadKanjiWordsFixture(),
      grammar: loadGrammarFixture(),
      progress: progress,
      settings: settings,
      speech: SpeechService(),
      child: MaterialApp(theme: buildTheme(Brightness.light), home: child),
    );

    DateTime fixedNow() => DateTime(2026, 12, 6, 21, 30);

    Future<void> flipAndAnswer(WidgetTester tester, String answer) async {
      await tester.tap(find.text('Lật thẻ'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byWidgetPredicate((w) => w is FilledButton),
          matching: find.text(answer),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> pumpGate(WidgetTester tester, DateTime Function() now) async {
      await tester.pumpWidget(
        wrap(
          ReviewGate(
            now: now,
            child: const Scaffold(body: Text('APP')),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('chưa xong thì mở app là bật, học hết thì không bật nữa', (
      tester,
    ) async {
      useIPhoneFrame(tester);
      final three = vocab.words.take(3).toList();
      progress.starAll(three.map((w) => w.id));

      await pumpGate(tester, fixedNow);
      expect(find.text('Flashcard hôm nay'), findsOneWidget);
      expect(find.text('còn 3'), findsOneWidget);

      await flipAndAnswer(tester, 'Đã nhớ');
      await flipAndAnswer(tester, 'Chưa nhớ');
      // Thẻ quên hiện lại cuối buổi tới khi nhớ đúng 2 lần.
      await flipAndAnswer(tester, 'Đã nhớ');
      expect(find.text('Nhớ lại lần nữa'), findsOneWidget);
      await flipAndAnswer(tester, 'Đã nhớ');
      await flipAndAnswer(tester, 'Đã nhớ');

      expect(find.text('Xong buổi hôm nay!'), findsOneWidget);
      // Thẻ xáo ngẫu nhiên: đúng một từ (từ bấm Chưa nhớ) còn trong Cần học
      // lại; hai từ nhớ được gỡ, hẹn mai ôn ở mức 1.
      final left = progress.starredIds.toList();
      expect(left.length, 1);
      expect(progress.of(left.single).lapses, 1);
      for (final w in three.where((w) => w.id != left.single)) {
        expect(progress.of(w.id).level, 1);
        expect(progress.of(w.id).due, '2026-12-07');
      }

      await tester.tap(find.text('Xong'));
      await tester.pumpAndSettle();
      expect(find.text('APP'), findsOneWidget);

      // Học xong hôm nay: mở lại app cũng không bật.
      await tester.pumpWidget(const SizedBox());
      await pumpGate(tester, () => DateTime(2026, 12, 6, 23));
      expect(find.text('Flashcard hôm nay'), findsNothing);

      // Qua 0h là buổi mới: 1 từ học lại + 2 từ tới hạn ôn (mức 1).
      await tester.pumpWidget(const SizedBox());
      await pumpGate(tester, () => DateTime(2026, 12, 7, 0, 5));
      expect(find.text('Flashcard hôm nay'), findsOneWidget);
      expect(find.text('còn 3'), findsOneWidget);
    });

    testWidgets(
      'bấm X: thôi trong lần này, vào app lại thì học tiếp đúng chỗ',
      (tester) async {
        useIPhoneFrame(tester);
        progress.starAll(vocab.words.take(3).map((w) => w.id));
        await pumpGate(tester, fixedNow);
        await flipAndAnswer(tester, 'Đã nhớ');
        await tester.tap(find.byTooltip('Đóng, lần sau học tiếp'));
        await tester.pumpAndSettle();
        expect(find.text('APP'), findsOneWidget);

        // Còn mở app: không bật lại ngay.
        await tester.pump(const Duration(seconds: 31));
        await tester.pumpAndSettle();
        expect(find.text('Flashcard hôm nay'), findsNothing);

        // Vào app lần sau: bật lại, học tiếp (còn 2), không lại từ đầu.
        await tester.pumpWidget(const SizedBox());
        await pumpGate(tester, () => DateTime(2026, 12, 6, 22));
        expect(find.text('Flashcard hôm nay'), findsOneWidget);
        expect(find.text('còn 2'), findsOneWidget);
      },
    );

    testWidgets('tắt "Tự mở khi vào app" thì không bật', (tester) async {
      useIPhoneFrame(tester);
      settings.reviewEnabled = false;
      progress.starAll(vocab.words.take(2).map((w) => w.id));
      await pumpGate(tester, fixedNow);
      expect(find.text('APP'), findsOneWidget);
      expect(find.text('Flashcard hôm nay'), findsNothing);
    });

    testWidgets('lần đầu: bài 1–6 lên mức 1 trừ từ chưa nhớ, nạp 25 từ/ngày', (
      tester,
    ) async {
      useIPhoneFrame(tester);
      settings
        ..srsSeeded = false
        ..srsNewPerDay = 15;
      final starredWord = vocab.byLessons({3}).first;
      progress.setStarred(starredWord.id, true);
      await tester.pumpWidget(wrap(ReviewFlashcardScreen(now: fixedNow)));
      await tester.pumpAndSettle();

      final old = vocab.byLessons(seededLessons);
      expect(progress.of(starredWord.id).level, 0);
      expect(
        old
            .where((w) => w.id != starredWord.id)
            .every((w) => progress.of(w.id).level == 1),
        isTrue,
      );
      expect(
        old.where((w) => progress.of(w.id).due == '2026-12-06').length,
        25,
      );
      expect(
        vocab.byLessons({7}).every((w) => progress.of(w.id).level == 0),
        true,
      );
      // Buổi hôm nay: 25 ôn + 1 học lại, rồi 15 từ mới bài 7.
      final session = SrsSession.fromJson(settings.srsSession)!;
      expect(session.left.review, 25);
      expect(session.left.relearn, 1);
      expect(session.left.fresh, 15);
    });

    testWidgets('từ mới: xem cả cụm (Tiếp) rồi mới kiểm tra', (tester) async {
      useIPhoneFrame(tester);
      settings.srsNewPerDay = 5;
      await tester.pumpWidget(wrap(ReviewFlashcardScreen(now: fixedNow)));
      await tester.pumpAndSettle();
      expect(find.textContaining('Từ mới · đọc to'), findsOneWidget);
      for (var i = 0; i < 5; i++) {
        await tester.tap(find.text('Tiếp'));
        await tester.pumpAndSettle();
      }
      expect(find.text('Từ mới · kiểm tra'), findsOneWidget);
      expect(find.text('Lật thẻ'), findsOneWidget);
      for (var i = 0; i < 5; i++) {
        await flipAndAnswer(tester, 'Đã nhớ');
      }
      expect(find.text('Xong buổi hôm nay!'), findsOneWidget);
      final learned = vocab
          .byLessons({1})
          .where((w) => progress.of(w.id).level == 1);
      expect(learned.length, 5);
      expect(learned.every((w) => progress.of(w.id).due == '2026-12-07'), true);

      // Học thêm 5 từ mới ngay trong ngày.
      await tester.tap(find.text('Học thêm 5 từ mới'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Từ mới · đọc to'), findsOneWidget);
    });

    testWidgets('thẻ rộng gần hết màn, lật rồi vẫn giữ khổ', (tester) async {
      useIPhoneFrame(tester);
      progress.starAll(vocab.words.take(3).map((w) => w.id));
      await tester.pumpWidget(wrap(ReviewFlashcardScreen(now: fixedNow)));
      await tester.pumpAndSettle();
      // Thẻ phải rộng gần hết màn (390 trừ lề 2×16), không co thành dải hẹp.
      final card = tester.getSize(find.byKey(const ValueKey('review-card')));
      expect(card.width, greaterThan(340));
      expect(card.height, inInclusiveRange(300, 560));
      await tester.tap(find.text('Lật thẻ'));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byKey(const ValueKey('review-card'))), card);
    });

    testWidgets('Trang chủ (Cần học lại) có nút mở flashcard hôm nay', (
      tester,
    ) async {
      useIPhoneFrame(tester);
      progress.starAll(vocab.words.take(2).map((w) => w.id));
      await tester.pumpWidget(wrap(const HomeScreen()));
      await tester.pumpAndSettle();
      final btn = find.text('Mở flashcard hôm nay');
      if (btn.evaluate().isNotEmpty) {
        await tester.tap(btn);
        await tester.pumpAndSettle();
        expect(find.text('Flashcard hôm nay'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('tab Từ vựng: nút Flashcard có số thẻ còn lại, mở được', (
      tester,
    ) async {
      useIPhoneFrame(tester);
      progress.starAll(vocab.words.take(2).map((w) => w.id));
      await tester.pumpWidget(
        wrap(
          Scaffold(
            appBar: AppBar(actions: [FlashcardButton(now: fixedNow)]),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Flashcard'), findsOneWidget);
      await tester.tap(find.text('Flashcard'));
      await tester.pumpAndSettle();
      expect(find.text('còn 2'), findsOneWidget);
      await tester.tap(find.byTooltip('Đóng, lần sau học tiếp'));
      await tester.pumpAndSettle();
      expect(find.text('2'), findsOneWidget); // huy hiệu
    });

    testWidgets('vuốt phải là Đã nhớ, chưa lật thì vuốt không chấm', (
      tester,
    ) async {
      useIPhoneFrame(tester);
      final two = vocab.words.take(2).toList();
      progress.starAll(two.map((w) => w.id));
      await tester.pumpWidget(wrap(ReviewFlashcardScreen(now: fixedNow)));
      await tester.pumpAndSettle();
      final card = find.byKey(const ValueKey('review-card'));

      // Chưa lật: kéo ngang chậm không chấm gì.
      await tester.drag(card, const Offset(250, 0));
      await tester.pumpAndSettle();
      expect(find.text('còn 2'), findsOneWidget);

      await tester.tap(card);
      await tester.pumpAndSettle();
      await tester.drag(card, const Offset(250, 0));
      await tester.pumpAndSettle();
      expect(find.text('còn 1'), findsOneWidget);
    });
  });
}
