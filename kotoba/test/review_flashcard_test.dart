import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mnn_flashcard/app_scope.dart';
import 'package:mnn_flashcard/data/kanji.dart';
import 'package:mnn_flashcard/data/kanji_index.dart';
import 'package:mnn_flashcard/data/progress_store.dart';
import 'package:mnn_flashcard/data/review_schedule.dart';
import 'package:mnn_flashcard/data/settings_store.dart';
import 'package:mnn_flashcard/data/vocabulary.dart';
import 'package:mnn_flashcard/speech/speech_service.dart';
import 'package:mnn_flashcard/theme.dart';
import 'package:mnn_flashcard/ui/home_screen.dart';
import 'package:mnn_flashcard/ui/review_flashcard_screen.dart';
import 'package:mnn_flashcard/ui/review_gate.dart';

import 'support/asset_fixtures.dart';

/// Ôn bắt buộc danh sách "Cần học lại" theo giờ hẹn.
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
      settings = SettingsStore.inMemory()..autoSpeakAnswer = false;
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

    testWidgets('tới giờ: bật màn bắt buộc, Đã nhớ gỡ sao, Chưa nhớ giữ lại', (
      tester,
    ) async {
      useIPhoneFrame(tester);
      final three = vocab.words.take(3).toList();
      progress.starAll(three.map((w) => w.id));

      await tester.pumpWidget(
        wrap(
          ReviewGate(
            now: fixedNow,
            child: const Scaffold(body: Text('APP')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Giờ ôn bài'), findsOneWidget);
      expect(find.byTooltip('Back'), findsNothing);
      expect(find.text(three[0].meaning), findsOneWidget);

      await flipAndAnswer(tester, 'Đã nhớ');
      await flipAndAnswer(tester, 'Chưa nhớ');
      await flipAndAnswer(tester, 'Đã nhớ');

      expect(find.text('Xong 3 thẻ!'), findsOneWidget);
      expect(progress.starredIds.toSet(), {three[1].id});

      await tester.tap(find.text('Vào app'));
      await tester.pumpAndSettle();
      expect(find.text('APP'), findsOneWidget);
      expect(settings.reviewDoneDay, '2026-12-06');

      // Đã ôn xong hôm nay: không bật lại dù vẫn còn một thẻ.
      settings.reviewMinutes = 21 * 60 + 1;
      await tester.pumpAndSettle();
      expect(find.text('Giờ ôn bài'), findsNothing);
    });

    testWidgets('mở lại giữa chừng thì làm tiếp, không lật lại từ đầu', (
      tester,
    ) async {
      useIPhoneFrame(tester);
      final three = vocab.words.take(3).toList();
      progress.starAll(three.map((w) => w.id));
      settings.markReviewSeen('2026-12-06', three[0].id);

      await tester.pumpWidget(
        wrap(ReviewFlashcardScreen(forced: true, now: fixedNow)),
      );
      await tester.pumpAndSettle();
      expect(find.text('1/2'), findsOneWidget);
      expect(find.text(three[1].meaning), findsOneWidget);

      // Thẻ phải rộng gần hết màn (390 trừ lề 2×16), không co thành dải hẹp.
      final card = tester.getSize(find.byKey(const ValueKey('review-card')));
      expect(card.width, greaterThan(340));
      expect(card.height, inInclusiveRange(300, 560));

      // Lật rồi vẫn giữ nguyên khổ thẻ.
      await tester.tap(find.text('Lật thẻ'));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byKey(const ValueKey('review-card'))), card);
    });

    testWidgets('giờ ôn bắt buộc vẫn thoát được bằng Để sau, hoãn 1 tiếng', (
      tester,
    ) async {
      useIPhoneFrame(tester);
      progress.starAll(vocab.words.take(2).map((w) => w.id));
      var now = DateTime(2026, 12, 6, 22);
      await tester.pumpWidget(
        wrap(
          ReviewGate(
            now: () => now,
            child: const Scaffold(body: Text('APP')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Giờ ôn bài'), findsOneWidget);
      await tester.tap(find.byTooltip('Để sau'));
      await tester.pumpAndSettle();
      expect(find.text('Giờ ôn bài'), findsNothing);
      expect(find.text('APP'), findsOneWidget);

      // Trong giờ hoãn không bật lại.
      await tester.pump(const Duration(seconds: 31));
      await tester.pumpAndSettle();
      expect(find.text('Giờ ôn bài'), findsNothing);

      // Hết giờ hoãn thì bật lại.
      now = now.add(const Duration(hours: 1, minutes: 1));
      await tester.pump(const Duration(seconds: 31));
      await tester.pumpAndSettle();
      expect(find.text('Giờ ôn bài'), findsOneWidget);
    });

    testWidgets('mở lại app trong giờ hoãn thì KHÔNG hiện lại màn ôn', (
      tester,
    ) async {
      useIPhoneFrame(tester);
      progress.starAll(vocab.words.take(2).map((w) => w.id));
      final now = DateTime(2026, 12, 6, 22);
      await tester.pumpWidget(
        wrap(
          ReviewGate(
            now: () => now,
            child: const Scaffold(body: Text('APP')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Để sau'));
      await tester.pumpAndSettle();
      expect(settings.reviewSnoozedUntil, now.add(ReviewGate.snooze));

      // Tắt app mở lại: dựng ReviewGate mới tinh, cài đặt vẫn còn hạn hoãn.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        wrap(
          ReviewGate(
            now: () => now.add(const Duration(minutes: 10)),
            child: const Scaffold(body: Text('APP')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Giờ ôn bài'), findsNothing);
      expect(find.text('APP'), findsOneWidget);
    });

    testWidgets('chưa tới giờ thì không chặn', (tester) async {
      useIPhoneFrame(tester);
      progress.starAll(vocab.words.take(2).map((w) => w.id));
      await tester.pumpWidget(
        wrap(
          ReviewGate(
            now: () => DateTime(2026, 12, 6, 8),
            child: const Scaffold(body: Text('APP')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('APP'), findsOneWidget);
      expect(find.text('Giờ ôn bài'), findsNothing);
    });

    testWidgets('Trang chủ có nút Lật thẻ mở buổi ôn tay, đóng được', (
      tester,
    ) async {
      useIPhoneFrame(tester);
      progress.starAll(vocab.words.take(2).map((w) => w.id));
      await tester.pumpWidget(wrap(const HomeScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lật thẻ ôn 2 từ'));
      await tester.pumpAndSettle();
      expect(find.text('Lật thẻ cần học lại'), findsOneWidget);
      expect(find.byTooltip('Đóng'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('vuốt phải là Đã nhớ, chưa lật thì vuốt không chấm', (
      tester,
    ) async {
      useIPhoneFrame(tester);
      final two = vocab.words.take(2).toList();
      progress.starAll(two.map((w) => w.id));
      await tester.pumpWidget(
        wrap(ReviewFlashcardScreen(forced: true, now: fixedNow)),
      );
      await tester.pumpAndSettle();
      final card = find.byKey(const ValueKey('review-card'));

      // Chưa lật: kéo ngang chậm không chấm gì.
      await tester.drag(card, const Offset(250, 0));
      await tester.pumpAndSettle();
      expect(find.text('1/2'), findsOneWidget);

      await tester.tap(card);
      await tester.pumpAndSettle();
      await tester.drag(card, const Offset(250, 0));
      await tester.pumpAndSettle();
      expect(find.text('2/2'), findsOneWidget);
      expect(progress.isStarred(two[0].id), isFalse);
    });
  });
}
