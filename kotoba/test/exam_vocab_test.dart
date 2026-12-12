import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mnn_flashcard/app_scope.dart';
import 'package:mnn_flashcard/data/exam.dart';
import 'package:mnn_flashcard/data/exam_store.dart';
import 'package:mnn_flashcard/data/exam_vocab.dart';
import 'package:mnn_flashcard/data/exam_words.dart';
import 'package:mnn_flashcard/data/kanji.dart';
import 'package:mnn_flashcard/data/kanji_index.dart';
import 'package:mnn_flashcard/data/progress_store.dart';
import 'package:mnn_flashcard/data/settings_store.dart';
import 'package:mnn_flashcard/data/translate_client.dart';
import 'package:mnn_flashcard/data/vocabulary.dart';
import 'package:mnn_flashcard/speech/speech_service.dart';
import 'package:mnn_flashcard/theme.dart';
import 'package:mnn_flashcard/ui/exam_list.dart';
import 'package:mnn_flashcard/ui/exam_screen.dart';
import 'package:mnn_flashcard/ui/lookup_sheet.dart';

import 'support/asset_fixtures.dart';
import 'support/memory_kv.dart';

/// Học từ qua luyện đề: chỉ mục từ của đề, từ đã nắm / đang yếu, đề Mastered,
/// tra đoạn bôi đen.
void main() {
  late ExamSet set;
  late ExamWords words;
  late Vocabulary vocab;

  setUpAll(() {
    set = ExamSet.fromJson(
      jsonDecode(File(ExamSet.assetPath).readAsStringSync()) as Map<String, dynamic>,
    );
    words = ExamWords.fromJson(
      jsonDecode(File(ExamWords.assetPath).readAsStringSync()) as Map<String, dynamic>,
    );
    vocab = Vocabulary.fromJson(
      jsonDecode(File('assets/vocabulary.json').readAsStringSync()) as Map<String, dynamic>,
    );
  });

  test('chỉ mục từ khớp bộ đề (chạy lại tools/index-exam-words.py khi thêm đề)', () {
    for (final e in set.exams) {
      expect(words.has(e.id), isTrue, reason: '${e.id} chưa có chỉ mục từ');
      final idx = words.of(e.id);
      expect(idx.questions.keys.toSet(), {for (final q in e.questions) q.id},
          reason: '${e.id}: chỉ mục từ cũ so với đề');
      expect(idx.allWords, isNotEmpty);
      for (final id in idx.allWords) {
        final w = vocab.byId(id);
        expect(w, isNotNull, reason: '${e.id}: từ $id không có trong vocabulary.json');
        expect(w!.lesson <= e.to, isTrue, reason: '${e.id}: $id ngoài phạm vi bài');
      }
    }
  });

  group('từ đã nắm / đang yếu', () {
    final exam = Exam(
      id: 'x',
      title: 'x',
      level: 'N5',
      from: 1,
      to: 5,
      minutes: 30,
      questions: const [
        ExamQuestion(id: 'v1', section: ExamSection.vocab, mondai: 1, prompt: 'p', options: ['a', 'b', 'c', 'd'], answer: 'a', explain: 'e'),
        ExamQuestion(id: 'g1', section: ExamSection.grammar, mondai: 1, prompt: 'p', options: ['a', 'b', 'c', 'd'], answer: 'a', explain: 'e'),
      ],
    );
    const idx = ExamWordIndex({
      'v1': QuestionWords(['1:a', '1:b'], ['1:a']),
      'g1': QuestionWords(['1:b', '1:c'], []),
    }, {});

    test('đúng 3 lần nộp liên tiếp thì nắm; sai câu từ vựng thì yếu', () {
      final s = ExamVocabStore.inMemory();
      for (var i = 0; i < 2; i++) {
        s.recordSubmit(exam, {'v1': 'a', 'g1': 'a'}, idx);
      }
      expect(s.isMastered('1:a'), isFalse);
      s.recordSubmit(exam, {'v1': 'a', 'g1': 'a'}, idx);
      expect(s.isMastered('1:a'), isTrue);
      expect(s.statsFor(['1:a', '1:b', '1:c', '1:z']).mastered, 3);

      // Sai câu từ vựng: chỉ từ "chịu trách nhiệm" thành yếu.
      s.recordSubmit(exam, {'v1': 'b', 'g1': 'a'}, idx);
      expect(s.isWeak('1:a'), isTrue);
      expect(s.isMastered('1:a'), isFalse);
      expect(s.isWeak('1:b'), isFalse);
      expect(s.isMastered('1:b'), isTrue);

      // Sai câu ngữ pháp: không làm từ nào yếu, chỉ không được cộng.
      s.recordSubmit(exam, {'v1': 'a', 'g1': 'b'}, idx);
      expect(s.isWeak('1:c'), isFalse);
      expect(s.peek('1:c')!.streak, 4); // lần 4 được cộng, lần 5 giữ nguyên

      final st = s.statsFor(['1:a', '1:b', '1:c', '1:z']);
      expect(st.total, 4);
      expect(st.seen, 3);
      expect(st.weak, 1);
      expect(s.weakCountIn(idx), 1);
    });

    test('tra từ lúc chữa bài làm từ thành yếu, đủ lượt đúng thì gỡ', () {
      final s = ExamVocabStore.inMemory()..markLookedUp(['1:c']);
      expect(s.isWeak('1:c'), isTrue);
      for (var i = 0; i < ExamVocabStore.masteredAfter; i++) {
        s.recordSubmit(exam, {'v1': 'a', 'g1': 'a'}, idx);
      }
      expect(s.isWeak('1:c'), isFalse);
      expect(s.isMastered('1:c'), isTrue);
    });

    test('lưu qua lần mở sau', () async {
      final kv = await newMemoryKv();
      final a = await ExamVocabStore.open(kv: kv);
      a.recordSubmit(exam, {'v1': 'b'}, idx);
      await a.flush();
      final b = await ExamVocabStore.open(kv: kv);
      expect(b.isWeak('1:a'), isTrue);
      expect(b.peek('1:c')!.seen, 1);
    });
  });

  test('đánh dấu Mastered được lưu', () async {
    final kv = await newMemoryKv();
    final a = await ExamStore.open(kv: kv);
    a.setMastered('n5-x', true);
    await a.flush();
    final b = await ExamStore.open(kv: kv);
    expect(b.isMastered('n5-x'), isTrue);
    b.setMastered('n5-x', false);
    expect(b.isMastered('n5-x'), isFalse);
  });

  test('tra offline: chữ trong đề (kể cả đã chia) ra đúng từ Minna', () {
    final e = set.exams.first;
    final idx = words.of(e.id);
    final entry = idx.lexicon.entries.firstWhere((x) => x.key.length >= 2);
    final hit = offlineMatch(entry.key, idx, vocab);
    expect(hit.map((w) => w.id), containsAll(entry.value));
    expect(offlineMatch('これはぜんぜんちがうぶんです', idx, vocab), isEmpty);
  });

  group('dịch bằng máy chủ', () {
    test('đọc kết quả, lần sau lấy từ bộ nhớ, không gọi lại', () async {
      var calls = 0;
      final kv = await newMemoryKv();
      final client = TranslateClient(
        kv: kv,
        url: 'https://x/api/translate',
        client: MockClient((req) async {
          calls++;
          expect(jsonDecode(req.body)['text'], 'いきました');
          return http.Response(
            jsonEncode({
              'vi': 'đã đi',
              'reading': 'いきました',
              'words': [
                {'jp': 'いきました', 'reading': 'いきました', 'vi': 'đi (quá khứ)'},
              ],
              'grammar': [
                {'pattern': 'V-ます → V-ました', 'match': 'いきました', 'vi': 'quá khứ lịch sự'},
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      final t = await client.translate(' いきました ');
      expect(t.vi, 'đã đi');
      expect(t.words.single.vi, 'đi (quá khứ)');
      await client.translate('いきました');
      expect(calls, 1);
      await Future<void>.delayed(Duration.zero);

      // Mở lại (app khởi động lại): vẫn nhớ.
      final again = TranslateClient(
        kv: kv,
        url: 'https://x/api/translate',
        client: MockClient((_) async => throw StateError('không được gọi mạng')),
      );
      final back = await again.translate('いきました');
      expect(back.vi, 'đã đi');
      expect(back.grammar.single.pattern, 'V-ます → V-ました');
      expect(back.grammar.single.match, 'いきました');
    });

    test('lỗi máy chủ thành câu hiển thị được', () async {
      final client = TranslateClient(
        url: 'https://x/api/translate',
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({'error': 'Tra quá nhiều, thử lại sau ít phút.'}),
            429,
            headers: {'content-type': 'application/json; charset=utf-8'},
          ),
        ),
      );
      await expectLater(
        client.translate('あした'),
        throwsA(isA<TranslateException>().having((e) => e.message, 'message', contains('Tra quá nhiều'))),
      );
    });
  });

  group('màn hình', () {
    late KanjiIndex kanji;

    setUpAll(() {
      kanji = KanjiIndex.build(
        KanjiSet.fromJson(
          jsonDecode(File('assets/kanji.json').readAsStringSync()) as Map<String, dynamic>,
        ),
        vocab,
      );
    });

    Widget wrap(Widget child) => AppScope(
      vocabulary: vocab,
      kanji: kanji,
      kanjiWords: loadKanjiWordsFixture(),
      grammar: loadGrammarFixture(),
      progress: ProgressStore.inMemory(),
      settings: SettingsStore.inMemory(),
      speech: SpeechService(),
      child: MaterialApp(theme: buildTheme(Brightness.light), home: Scaffold(body: child)),
    );

    void phone(WidgetTester tester) {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
    }

    testWidgets('đề Mastered ẩn mặc định, hiện khi chọn Mastered/All', (tester) async {
      phone(tester);
      final store = ExamStore.inMemory();
      final first = set.filter().first;
      store.setMastered(first.id, true);
      await tester.pumpWidget(wrap(ExamList(
        exams: set,
        store: store,
        words: words,
        vocab: ExamVocabStore.inMemory(),
      )));
      await tester.pumpAndSettle();
      expect(find.text(first.title), findsNothing);
      expect(find.textContaining('từ N5 đã nắm'), findsOneWidget);

      await tester.tap(find.text('Mastered (1)'));
      await tester.pumpAndSettle();
      expect(find.text(first.title), findsOneWidget);
      expect(find.text('Mastered'), findsOneWidget); // nhãn trên thẻ đề

      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      expect(find.text(first.title), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('nộp bài ghi tiến độ từ; chữa bài có nút Mastered', (tester) async {
      phone(tester);
      final store = ExamStore.inMemory();
      final wp = ExamVocabStore.inMemory();
      final exam = set.exams.first;
      final idx = words.of(exam.id);
      // Làm đúng hết.
      store.start(exam.id, DateTime(2026, 12, 11, 20));
      for (final q in exam.questions) {
        store.answer(exam.id, q.id, q.answer);
      }
      await tester.pumpWidget(wrap(ExamScreen(exam: exam, store: store, words: idx, vocab: wp)));
      await tester.pump();
      await tester.scrollUntilVisible(find.text('Nộp bài'), 800);
      await tester.tap(find.text('Nộp bài'));
      await tester.pumpAndSettle();

      expect(wp.statsFor(idx.allWords).seen, idx.allWords.length);
      expect(wp.statsFor(idx.allWords).weak, 0);

      await tester.scrollUntilVisible(find.text('Mark as Mastered'), -600);
      await tester.tap(find.text('Mark as Mastered'));
      await tester.pumpAndSettle();
      expect(store.isMastered(exam.id), isTrue);
      expect(find.text('Mastered · Unmark'), findsOneWidget);
      expect(find.byType(SelectionArea), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('đang thi thì không có bôi đen tra từ', (tester) async {
      phone(tester);
      final store = ExamStore.inMemory();
      final exam = set.exams.first;
      store.start(exam.id, DateTime.now());
      await tester.pumpWidget(wrap(ExamScreen(
        exam: exam,
        store: store,
        words: words.of(exam.id),
        vocab: ExamVocabStore.inMemory(),
      )));
      await tester.pump();
      expect(find.byType(SelectionArea), findsNothing);
      await tester.pumpWidget(const SizedBox()); // huỷ đồng hồ
    });
  });
}
