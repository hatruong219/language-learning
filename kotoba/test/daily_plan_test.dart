import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mnn_flashcard/app_scope.dart';
import 'package:mnn_flashcard/data/daily_plan.dart';
import 'package:mnn_flashcard/data/kanji.dart';
import 'package:mnn_flashcard/data/kanji_index.dart';
import 'package:mnn_flashcard/data/progress_store.dart';
import 'package:mnn_flashcard/data/settings_store.dart';
import 'package:mnn_flashcard/data/vocabulary.dart';
import 'package:mnn_flashcard/speech/speech_service.dart';
import 'package:mnn_flashcard/theme.dart';
import 'package:mnn_flashcard/ui/daily_plan_screen.dart';
import 'package:mnn_flashcard/ui/daily_tabs.dart';
import 'package:mnn_flashcard/ui/daily_study_screen.dart';
import 'package:mnn_flashcard/ui/handwriting_pad.dart';

import 'support/asset_fixtures.dart';

void main() {
  late Vocabulary vocab;
  late KanjiIndex kanji;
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

  final today = DateTime(2026, 12, 29);

  group('DayPlan', () {
    test('mã hoá / giải mã và nhãn', () {
      const p = DayPlan(lessons: {2, 1}, starred: true);
      expect(p.encode(), ['1', '2', 'starred']);
      expect(DayPlan.decode(p.encode()), p);
      expect(p.label, 'Bài 1, Bài 2, Từ chưa nhớ');
      expect(const DayPlan().label, 'Chưa chọn');
    });

    test('tuần bắt đầu từ hôm nay, qua năm mới', () {
      final w = weekFrom(today);
      expect(w.length, 7);
      expect(dayLabel(w.first), 'T3 29/12');
      expect(dayLabel(w.last), 'T2 04/01');
    });

    test('tự điền nối tiếp bài, giữ ngày đã chọn', () {
      final filled = autofillWeek(
        today: today,
        plans: {
          '2026-12-29': const DayPlan(lessons: {1, 2}),
        },
        lessonNumbers: [for (var i = 1; i <= 50; i++) i],
      );
      expect(filled.containsKey('2026-12-29'), isFalse);
      expect(
        filled['2026-12-30'],
        const DayPlan(lessons: {3, 4}, starred: true),
      );
      expect(filled['2027-01-04']!.lessons, {13, 14});
    });

    test('nhóm từ chưa nhớ bỏ từ đã có trong bài', () {
      final l1 = vocab.byLessons({1});
      final other = vocab.byLessons({5}).first;
      final secs = sectionsFor(
        const DayPlan(lessons: {1}, starred: true),
        vocab,
        [l1.first.id, other.id],
      );
      expect(secs.map((s) => s.title), ['Bài 1', 'Từ chưa nhớ']);
      expect(secs.last.words.map((w) => w.id), [other.id]);
    });
  });

  group('SettingsStore', () {
    test('lưu lịch, dọn ngày quá cũ, kết quả theo ngày', () {
      final s = SettingsStore.inMemory();
      s.setDailyPlans({
        '2026-12-29': const DayPlan(lessons: {1}),
        '2026-10-01': const DayPlan(lessons: {9}),
      }, today: '2026-12-29');
      expect(s.dailyPlanOn('2026-12-29').lessons, {1});
      expect(s.dailyPlans.containsKey('2026-10-01'), isFalse);

      s.setDailyResult('2026-12-29', '1:a', true);
      expect(s.dailyResultsOn('2026-12-29'), {'1:a': true});
      expect(s.dailyResultsOn('2026-12-30'), isEmpty);
    });
  });

  Widget wrap(Widget child, SettingsStore s, ProgressStore p) => AppScope(
    vocabulary: vocab,
    kanji: kanji,
    kanjiWords: loadKanjiWordsFixture(),
    grammar: loadGrammarFixture(),
    progress: p,
    settings: s,
    speech: SpeechService(),
    child: MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(body: child),
    ),
  );

  testWidgets('Lịch tuần: chọn nhiều bài cho một ngày', (tester) async {
    final s = SettingsStore.inMemory();
    await tester.pumpWidget(
      wrap(DailyPlanScreen(now: () => today), s, ProgressStore.inMemory()),
    );
    expect(find.text('T3 29/12'), findsOneWidget);
    await tester.tap(find.text('T3 29/12'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Từ chưa nhớ'));
    await tester.tap(find.text('Bài 2'));
    await tester.pump();
    await tester.tap(find.text('Lưu'));
    await tester.pumpAndSettle();
    expect(find.text('Bài 2, Từ chưa nhớ'), findsOneWidget);
    expect(
      s.dailyPlanOn('2026-12-29'),
      const DayPlan(lessons: {2}, starred: true),
    );
  });

  testWidgets('Học ngay · Gõ: sai thì hiện đáp án, có nút thêm vào chưa nhớ', (
    tester,
  ) async {
    final s = SettingsStore.inMemory()..dailyWrite = false;
    final p = ProgressStore.inMemory();
    s.setDailyPlans({
      '2026-12-29': const DayPlan(lessons: {1}),
    }, today: '2026-12-29');
    await tester.pumpWidget(wrap(DailyStudyScreen(now: () => today), s, p));
    await tester.pumpAndSettle();
    final first = vocab.byLessons({1}).first;
    expect(find.text(first.meaning), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'zzz');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(s.dailyResultsOn('2026-12-29')[first.id], isFalse);
    expect(find.byIcon(Icons.cancel_rounded), findsOneWidget);
    // Sai không tự thêm — anh tự bấm nút.
    expect(p.isStarred(first.id), isFalse);
    await tester.tap(find.text('Thêm vào chưa nhớ'));
    await tester.pumpAndSettle();
    expect(p.isStarred(first.id), isTrue);
    expect(find.text('Đã vào chưa nhớ'), findsOneWidget);

    await tester.tap(find.text('Làm lại').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, first.reading);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(s.dailyResultsOn('2026-12-29')[first.id], isTrue);
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
  });

  testWidgets('Học ngay · Viết: vẽ, xem đáp án, tự chấm', (tester) async {
    tester.view.physicalSize = const Size(1125, 2001); // iPhone SE
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    final s = SettingsStore.inMemory();
    final p = ProgressStore.inMemory();
    s.setDailyPlans({
      '2026-12-29': const DayPlan(lessons: {1}),
    }, today: '2026-12-29');
    await tester.pumpWidget(wrap(DailyStudyScreen(now: () => today), s, p));
    await tester.pumpAndSettle();
    final first = vocab.byLessons({1}).first;

    await tester.tap(find.text('Chạm để viết').first);
    await tester.pumpAndSettle();
    final pad = tester.getCenter(find.byType(DrawingPad));
    await tester.dragFrom(pad, const Offset(60, 20));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xem đáp án'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Nhớ rồi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nhớ rồi'));
    await tester.pumpAndSettle();
    expect(s.dailyResultsOn('2026-12-29')[first.id], isTrue);
    expect(find.text('Chạm để viết'), findsWidgets);
  });

  for (final write in [true, false]) {
    testWidgets('iPhone SE chữ ×2.0 dựng được · ${write ? 'Viết' : 'Gõ'}', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1125, 2001);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      final s = SettingsStore.inMemory()
        ..dailyWrite = write
        ..dailyShuffle = !write;
      final p = ProgressStore.inMemory();
      for (final w in vocab.byLessons({1}).take(3)) {
        s.setDailyResult('2026-12-29', w.id, w.id.hashCode.isEven);
      }
      s.setDailyPlans({
        '2026-12-29': const DayPlan(lessons: {1, 2}, starred: true),
      }, today: '2026-12-29');
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
          child: wrap(DailyStudyScreen(now: () => today), s, p),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
          child: wrap(DailyPlanScreen(now: () => today), s, p),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Học ngay · xáo trộn: bỏ tiêu đề bài, tắt thì về thứ tự', (
    tester,
  ) async {
    final s = SettingsStore.inMemory()..dailyWrite = false;
    final p = ProgressStore.inMemory();
    s.setDailyPlans({
      '2026-12-29': const DayPlan(lessons: {1}),
    }, today: '2026-12-29');
    await tester.pumpWidget(wrap(DailyStudyScreen(now: () => today), s, p));
    await tester.pumpAndSettle();
    expect(find.text('BÀI 1'), findsOneWidget);
    await tester.tap(find.byTooltip('Xáo trộn thứ tự'));
    await tester.pumpAndSettle();
    expect(s.dailyShuffle, isTrue);
    expect(find.text('BÀI 1'), findsNothing);
    await tester.tap(find.byTooltip('Theo thứ tự bài'));
    await tester.pumpAndSettle();
    expect(s.dailyShuffle, isFalse);
    expect(find.text('BÀI 1'), findsOneWidget);
  });

  testWidgets(
    'Từ chưa nhớ lấy theo lúc học: gỡ hôm trước thì hôm sau không còn',
    (tester) async {
      final s = SettingsStore.inMemory()..dailyWrite = false;
      final p = ProgressStore.inMemory();
      final a = vocab.byLessons({5}).first;
      final b = vocab.byLessons({6}).first;
      p.starAll([a.id, b.id]);
      s.setDailyPlans({
        '2026-12-29': const DayPlan(starred: true),
        '2026-12-30': const DayPlan(starred: true),
      }, today: '2026-12-29');

      await tester.pumpWidget(wrap(DailyStudyScreen(now: () => today), s, p));
      await tester.pumpAndSettle();
      expect(find.text(a.meaning), findsOneWidget);
      expect(find.text(b.meaning), findsOneWidget);

      // Hôm nay gỡ từ a khỏi chưa nhớ (nút ☆ dưới đáp án).
      await tester.enterText(find.byType(TextField).first, a.reading);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Đã vào chưa nhớ'));
      await tester.pumpAndSettle();
      expect(p.isStarred(a.id), isFalse);

      // Hôm sau mở app: a không còn, b vẫn còn.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        wrap(
          DailyStudyScreen(now: () => today.add(const Duration(days: 1))),
          s,
          p,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(a.meaning), findsNothing);
      expect(find.text(b.meaning), findsOneWidget);
    },
  );

  testWidgets('tab Từ vựng: đủ 4 tab con, mở được Luyện tập', (tester) async {
    tester.view.physicalSize = const Size(1125, 2001);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      wrap(
        const DailyTabs(),
        SettingsStore.inMemory(),
        ProgressStore.inMemory(),
      ),
    );
    await tester.pumpAndSettle();
    // Font test là ô vuông nên không đo bề rộng thật được; chỉ kiểm có đủ
    // bốn tab và bấm được (cuộn tới nếu cần).
    for (final t in ['Học ngay', 'Lịch tuần', 'Luyện tập', 'Thi thử']) {
      expect(find.text(t), findsOneWidget);
    }
    await tester.ensureVisible(find.text('Luyện tập'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Luyện tập'));
    await tester.pumpAndSettle();
    expect(find.text('Chọn bài để bắt đầu'), findsOneWidget);
  });
}
