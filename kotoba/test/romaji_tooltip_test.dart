import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mnn_flashcard/data/vocabulary.dart';
import 'package:mnn_flashcard/theme.dart';
import 'package:mnn_flashcard/ui/word_row.dart';

void main() {
  const knife = Word(
    id: '12:ナイフ',
    lesson: 12,
    word: 'ナイフ',
    reading: 'ナイフ',
    romaji: 'naifu',
    meaning: 'con dao',
    posVi: 'danh từ',
  );

  testWidgets('ấn giữ nút loa hiện romaji, chạm nhẹ vẫn đọc', (tester) async {
    var spoke = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.only(top: 200),
            child: WordRow(
              word: knife,
              revealAll: ValueNotifier(true),
              starred: ValueNotifier(false),
              onSpeak: () => spoke++,
            ),
          ),
        ),
      ),
    );
    final speaker = find.byIcon(Icons.volume_up_rounded);
    await tester.tap(speaker);
    await tester.pump();
    expect(spoke, 1);
    expect(find.text('naifu'), findsNothing);

    await tester.longPress(speaker);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('naifu'), findsOneWidget);
    // Popup nằm phía trên nút loa.
    expect(
      tester.getCenter(find.text('naifu')).dy,
      lessThan(tester.getCenter(speaker).dy),
    );
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('naifu'), findsNothing);
  });
}
