import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mnn_flashcard/app_scope.dart';
import 'package:mnn_flashcard/data/correct_client.dart';
import 'package:mnn_flashcard/data/grammar.dart';
import 'package:mnn_flashcard/data/kanji.dart';
import 'package:mnn_flashcard/data/kanji_index.dart';
import 'package:mnn_flashcard/data/progress_store.dart';
import 'package:mnn_flashcard/data/sentence_hints.dart';
import 'package:mnn_flashcard/data/settings_store.dart';
import 'package:mnn_flashcard/data/vocabulary.dart';
import 'package:mnn_flashcard/speech/speech_service.dart';
import 'package:mnn_flashcard/theme.dart';
import 'package:mnn_flashcard/ui/correction_view.dart';
import 'package:mnn_flashcard/ui/translation_screen.dart';

import 'support/asset_fixtures.dart';

/// Máy chủ giả: câu 1 sai, còn lại đúng, kèm 3 câu mới.
Map<String, dynamic> fakeCorrection(List items) => {
  'items': [
    for (var i = 0; i < items.length; i++)
      i == 0
          ? {
              'verdict': 'wrong',
              'user': 'サントスさん**は**かいしゃいんですか。',
              'answer': 'サントスさん**も**かいしゃいんですか。',
              'errors': [
                {
                  'wrote': 'は',
                  'fix': 'も',
                  'why': '"cũng" → **も** thay cho は (bài 1)',
                  'kind': 'ngữ pháp',
                },
              ],
              'grammar': {
                'lesson': 1,
                'pattern': 'N1 も N2 です',
                'meaning': 'N1 cũng là N2',
                'notes': ['**も** = cũng'],
              },
            }
          : {
              'verdict': 'correct',
              'user': (items[i] as Map)['user'] ?? '',
              'answer': (items[i] as Map)['user'] ?? '',
              'errors': [],
              'grammar': {
                'lesson': 2,
                'pattern': 'これは N です',
                'meaning': '',
                'notes': [],
              },
            },
  ],
  'summary': [
    'Đúng ${items.length - 1}/${items.length} câu. Hay nhầm **は**/**も**.',
  ],
  'next': [
    {
      'vi': 'Anh Miller cũng là kỹ sư phải không?',
      'hints': ['エンジニア'],
      'ref': 'ミラーさんもエンジニアですか。',
    },
    {'vi': 'Tôi cũng là sinh viên.', 'hints': []},
    {'vi': 'Chị Lan cũng 20 tuổi.', 'hints': []},
  ],
};

void main() {
  late Vocabulary vocab;
  late KanjiIndex kanji;
  late GrammarSet grammar;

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
    grammar = loadGrammarFixture();
  });

  Widget wrap(Widget child, SettingsStore s, {double scale = 1.0}) => AppScope(
    vocabulary: vocab,
    kanji: kanji,
    kanjiWords: loadKanjiWordsFixture(),
    grammar: grammar,
    progress: ProgressStore.inMemory(),
    settings: s,
    speech: SpeechService(),
    child: MaterialApp(
      theme: buildTheme(Brightness.light),
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: Scaffold(body: child),
      ),
    ),
  );

  test('gợi ý từ: lấy danh từ/động từ trong câu, động từ so theo gốc', () {
    final s = grammar.sentences.firstWhere((x) => x.jaKana.contains('かいしゃいん'));
    final h = sentenceHints(s, vocab, maxLesson: 1);
    expect(h, contains('かいしゃいん'));
    expect(h, isNot(contains('かいしゃ')), reason: 'từ dài thắng từ ngắn');

    const past = Sentence(
      lesson: 5,
      grammarKey: null,
      jaKanji: 'うちへかえりました。',
      jaKana: 'うちへかえりました。',
      vi: 'Tôi đã về nhà.',
      hasFurigana: false,
    );
    expect(sentenceHints(past, vocab, maxLesson: 5), contains('かえります'));
  });

  test('đọc lời chữa từ JSON', () {
    final c = Correction.fromJson(
      fakeCorrection([
        {'user': 'a'},
        {'user': 'b'},
      ]),
    );
    expect(c.items.length, 2);
    expect(c.items.first.verdict, Verdict.wrong);
    expect(c.items.first.errors.single.fix, 'も');
    expect(c.correctCount, 1);
    expect(c.next.length, 3);
    // Đáp án ẩn của câu mới: gửi lại khi chữa, không hiện trong đề.
    expect(c.next.first.ref, 'ミラーさんもエンジニアですか。');
    expect(c.next.first.prompt, isNot(contains('ミラー')));
  });

  testWidgets('làm bài → nộp → thấy bảng chữa → làm 3 câu mới', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    Map<String, dynamic>? sent;
    final client = CorrectClient(
      url: 'http://x/api/correct',
      client: MockClient((req) async {
        sent = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response.bytes(
          utf8.encode(jsonEncode(fakeCorrection(sent!['items'] as List))),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    final s = SettingsStore.inMemory()..translateCount = 5;
    await tester.pumpWidget(wrap(TranslationScreen(client: client), s));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Bắt đầu · 5 câu'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNWidgets(5));

    await tester.enterText(find.byType(TextField).first, 'サントスさんはかいしゃいんですか。');
    await tester.enterText(find.byType(TextField).at(1), 'これはほんです。');
    await tester.pump();
    await tester.ensureVisible(find.text('Nộp cho AI chữa'));
    await tester.tap(find.text('Nộp cho AI chữa'));
    await tester.pumpAndSettle();

    // Gửi đủ 5 câu, có đáp án tham khảo, câu trống gửi rỗng.
    final items = sent!['items'] as List;
    expect(items.length, 5);
    expect((items.first as Map)['ref'], isNotEmpty);
    expect((items[2] as Map)['user'], '');

    expect(find.text('4/5'), findsOneWidget);
    expect(find.text('Đã viết'), findsOneWidget);
    expect(find.text('Vì sao'), findsOneWidget);
    expect(find.text('ngữ pháp'), findsOneWidget);
    expect(
      find.textContaining('Ngữ pháp (bài 1)', findRichText: true),
      findsOneWidget,
    );
    expect(find.byType(CorrectionCard), findsWidgets);

    // Lời chữa được cất lại: mở lại màn vẫn còn.
    expect(s.translateWork?['correction'], isNotNull);

    await tester.scrollUntilVisible(
      find.text('Làm 3 câu này'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Làm 3 câu này'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Làm 3 câu này'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNWidgets(3));
    expect(find.textContaining('Anh Miller cũng là kỹ sư'), findsOneWidget);
  });

  testWidgets('máy chủ lỗi thì báo lỗi, bài vẫn còn', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    final client = CorrectClient(
      url: 'http://x/api/correct',
      client: MockClient(
        (_) async => http.Response.bytes(
          utf8.encode(
            jsonEncode({'error': 'AI đang quá tải, thử lại sau ít phút.'}),
          ),
          429,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      ),
    );
    final s = SettingsStore.inMemory()..translateCount = 5;
    await tester.pumpWidget(wrap(TranslationScreen(client: client), s));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bắt đầu · 5 câu'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'これはほんです。');
    await tester.pump();
    await tester.tap(find.text('Nộp cho AI chữa'));
    await tester.pumpAndSettle();
    expect(find.text('AI đang quá tải, thử lại sau ít phút.'), findsOneWidget);
    expect(find.text('これはほんです。'), findsOneWidget);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('iPhone SE chữ ×$scale: tờ bài và lời chữa không tràn', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1125, 2001);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      final s = SettingsStore.inMemory();
      final work = [
        for (var i = 0; i < 3; i++)
          WorkItem(
            vi: 'Cái ô kia là của ai?',
            hints: const ['かさ'],
            user: 'あのかさはだれのですか。',
          ),
      ];
      s.translateWork = {
        'lessons': [1, 2],
        'items': [for (final w in work) w.toJson()],
        'correction': fakeCorrection([for (final w in work) w.toJson()]),
      };
      await tester.pumpWidget(wrap(const TranslationScreen(), s, scale: scale));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(CorrectionCard), findsWidgets);
      await tester.scrollUntilVisible(
        find.text('Sửa bài, nộp lại'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Sửa bài, nộp lại'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sửa bài, nộp lại'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('3 câu · đã dịch 3'), findsOneWidget);
    });
  }
}
