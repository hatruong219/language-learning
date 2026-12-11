import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mnn_flashcard/app_scope.dart';
import 'package:mnn_flashcard/data/exam.dart';
import 'package:mnn_flashcard/data/exam_store.dart';
import 'package:mnn_flashcard/data/exam_vocab.dart';
import 'package:mnn_flashcard/data/exam_words.dart';
import 'package:mnn_flashcard/data/kanji.dart';
import 'package:mnn_flashcard/data/kanji_index.dart';
import 'package:mnn_flashcard/data/progress_store.dart';
import 'package:mnn_flashcard/data/settings_store.dart';
import 'package:mnn_flashcard/data/vocabulary.dart';
import 'package:mnn_flashcard/speech/speech_service.dart';
import 'package:mnn_flashcard/theme.dart';
import 'package:mnn_flashcard/ui/exam_list.dart';
import 'package:mnn_flashcard/ui/exam_screen.dart';
import 'package:mnn_flashcard/ui/quiz_screen.dart';

import 'support/asset_fixtures.dart';
import 'support/memory_kv.dart';

/// Thi thử: bộ đề đóng gói, bộ lọc theo bài, chấm điểm, lưu bài làm.
void main() {
  late ExamSet set;

  setUpAll(() {
    set = ExamSet.fromJson(
      jsonDecode(File(ExamSet.assetPath).readAsStringSync())
          as Map<String, dynamic>,
    );
  });

  group('bộ đề đóng gói', () {
    test('có đề và mọi câu hợp lệ', () {
      expect(set.exams, isNotEmpty);
      final ids = <String>{};
      for (final e in set.exams) {
        expect(ids.add(e.id), isTrue, reason: 'id ${e.id} trùng');
        expect(e.from <= e.to, isTrue);
        final qids = <String>{};
        for (final q in e.questions) {
          final where = '${e.id}/${q.id}';
          expect(qids.add(q.id), isTrue, reason: '$where trùng id');
          expect(q.options.toSet().length, 4, reason: '$where cần 4 lựa chọn khác nhau');
          expect(q.options, contains(q.answer), reason: '$where đáp án không nằm trong lựa chọn');
          expect(q.explain, isNotEmpty, reason: '$where thiếu lời giải');
          if (q.section == ExamSection.listening) {
            expect(q.script, isNotEmpty, reason: '$where thiếu hội thoại');
          } else {
            expect(q.prompt, isNotEmpty, reason: '$where thiếu đề');
          }
        }
        for (final s in ExamSection.values) {
          expect(e.inSection(s), isNotEmpty, reason: '${e.id} thiếu phần ${s.vi}');
        }
      }
    });

    test('xáo lựa chọn cố định và không mất lựa chọn nào', () {
      final q = set.exams.first.questions.first;
      expect(q.shuffledOptions, q.shuffledOptions);
      expect(q.shuffledOptions.toSet(), q.options.toSet());
    });
  });

  group('lọc đề', () {
    Exam exam(String id, int from, int to, {String level = 'N5'}) => Exam(
      id: id,
      title: id,
      level: level,
      from: from,
      to: to,
      minutes: 30,
      questions: const [],
    );
    final s = ExamSet([
      exam('c', 9, 13),
      exam('b', 1, 8),
      exam('a', 1, 4),
      exam('n4', 26, 30, level: 'N4'),
    ]);

    test('bài 2 ra mọi đề có phạm vi chứa bài 2', () {
      expect(s.filter(lesson: 2).map((e) => e.id), ['a', 'b']);
      expect(s.filter(lesson: 8).map((e) => e.id), ['b']);
      expect(s.filter(lesson: 20), isEmpty);
    });

    test('lọc theo cấp và xếp theo phạm vi', () {
      expect(s.filter(level: 'N4').map((e) => e.id), ['n4']);
      expect(s.filter().map((e) => e.id), ['a', 'b', 'c', 'n4']);
      expect(s.levels, ['N4', 'N5']);
      expect(s.maxLesson, 30);
    });
  });

  group('chấm điểm', () {
    test('đúng hết 180 và đỗ, bỏ trắng 0 và trượt', () {
      final e = set.exams.first;
      final all = {for (final q in e.questions) q.id: q.answer};
      final full = ExamScore.of(e, all);
      expect(full.total, 180);
      expect(full.pass, isTrue);
      final none = ExamScore.of(e, const {});
      expect(none.total, 0);
      expect(none.pass, isFalse);
    });

    test('nghe dưới 19/60 thì trượt dù tổng cao', () {
      final e = set.exams.first;
      final noListening = {
        for (final q in e.questions)
          if (q.section != ExamSection.listening) q.id: q.answer,
      };
      final s = ExamScore.of(e, noListening);
      expect(s.part1, 120);
      expect(s.part2, 0);
      expect(s.pass, isFalse);
    });
  });

  test('bài làm và lịch sử được lưu qua lần mở sau', () async {
    final kv = await newMemoryKv();
    final e = set.exams.first;
    final a = await ExamStore.open(kv: kv);
    a.start(e.id, DateTime(2026, 12, 6, 20));
    a.answer(e.id, e.questions.first.id, e.questions.first.answer);
    a.submit(e, DateTime(2026, 12, 6, 20, 25));
    await a.flush();

    final b = await ExamStore.open(kv: kv);
    final r = b.peek(e.id)!;
    expect(r.submitted, isTrue);
    expect(r.attempts.single.usedSec, 25 * 60);
    expect(r.attempts.single.at, '2026-12-06 20:25');
    b.reset(e.id);
    expect(b.peek(e.id)!.attempts, hasLength(1));
    expect(b.peek(e.id)!.answers, isEmpty);
  });

  group('màn hình', () {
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
      progress: ProgressStore.inMemory(),
      settings: SettingsStore.inMemory(),
      speech: SpeechService(),
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(body: child),
      ),
    );

    testWidgets('tab Luyện tập có mục Thi thử', (tester) async {
      useIPhoneFrame(tester);
      await tester.pumpWidget(wrap(const QuizScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Thi thử'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('danh sách, lọc theo bài, làm và nộp bài', (tester) async {
      useIPhoneFrame(tester);
      final store = ExamStore.inMemory();
      await tester.pumpWidget(wrap(ExamList(
        exams: set,
        store: store,
        words: ExamWords.none,
        vocab: ExamVocabStore.inMemory(),
      )));
      await tester.pumpAndSettle();
      // Danh sách dựng lười: kéo về đầu rồi cuộn tới đề cần xem.
      Future<void> seek(String title) async {
        await tester.drag(find.byType(ListView), const Offset(0, 5000));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text(title),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
      }

      for (final e in set.exams) {
        await seek(e.title);
        expect(find.text(e.title), findsOneWidget);
      }
      await tester.drag(find.byType(ListView), const Offset(0, 5000));
      await tester.pumpAndSettle();

      // Lọc "Có bài 9": đề bài 1–4 phải biến mất.
      await tester.tap(find.text('Mọi bài'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Có bài 9').last);
      await tester.pumpAndSettle();
      final shown = set.filter(lesson: 9);
      for (final e in set.exams.where((e) => !shown.contains(e))) {
        expect(find.text(e.title), findsNothing);
      }
      for (final e in shown) {
        await seek(e.title);
        expect(find.text(e.title), findsOneWidget);
      }

      final exam = shown.first;
      await seek(exam.title);
      await tester.tap(find.text(exam.title));
      await tester.pumpAndSettle();
      expect(find.byType(ExamScreen), findsOneWidget);
      await tester.tap(find.text('Bắt đầu làm bài'));
      await tester.pump();

      final q = exam.questions.first;
      final i = q.shuffledOptions.indexOf(q.answer);
      await tester.tap(find.text('${i + 1}. ${q.answer}').first);
      await tester.pump();
      expect(store.peek(exam.id)!.answers[q.id], q.answer);

      await tester.scrollUntilVisible(find.text('Nộp bài'), 600);
      await tester.ensureVisible(find.text('Nộp bài'));
      await tester.pump();
      await tester.tap(find.text('Nộp bài'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Vẫn nộp'));
      await tester.pumpAndSettle();
      expect(store.peek(exam.id)!.attempts, hasLength(1));
      await tester.scrollUntilVisible(find.text('Làm lại đề này'), -600);
      expect(find.textContaining('/180'), findsWidgets);
      expect(tester.takeException(), isNull);

      // Rời màn để huỷ đồng hồ.
      await tester.pageBack();
      await tester.pumpAndSettle();
    });
  });
}
