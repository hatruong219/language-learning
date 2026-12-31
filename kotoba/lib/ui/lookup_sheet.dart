import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../data/exam_words.dart';
import '../data/kv_store_factory.dart';
import '../data/translate_client.dart';
import '../data/vocabulary.dart';
import '../theme.dart';
import 'word_row_parts.dart';

TranslateClient? _client;

/// Dùng chung một client (có bộ nhớ dịch) cho cả app.
Future<TranslateClient> _sharedClient() async =>
    _client ??= TranslateClient(kv: await openDefaultKvStore());

@visibleForTesting
set lookupClientForTest(TranslateClient c) => _client = c;

/// Từ Minna khớp đúng đoạn bôi đen: chữ trong đề (kể cả dạng đã chia) hoặc
/// một dạng viết của từ trong giáo trình. Không khớp thì rỗng → gọi dịch.
List<Word> offlineMatch(String text, ExamWordIndex index, Vocabulary vocab) {
  final t = text.trim();
  final ids = index.lexicon[t];
  if (ids != null && ids.isNotEmpty) return vocab.byIds(ids);
  final w = vocab.bySpokenForm(t);
  return w == null ? const [] : [w];
}

/// Tấm tra đoạn bôi đen lúc chữa đề: một từ Minna → hiện ngay, không cần mạng;
/// cụm/đoạn → dịch bằng Groq (có nhớ kết quả).
Future<void> showLookupSheet(
  BuildContext context, {
  required String text,
  required ExamWordIndex index,
  String sentence = '',
}) {
  final vocab = AppScope.of(context).vocabulary;
  final words = offlineMatch(text, index, vocab);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _LookupSheet(text: text.trim(), words: words, sentence: sentence),
  );
}

class _LookupSheet extends StatefulWidget {
  const _LookupSheet({required this.text, required this.words, required this.sentence});

  final String text;
  final List<Word> words;
  final String sentence;

  @override
  State<_LookupSheet> createState() => _LookupSheetState();
}

class _LookupSheetState extends State<_LookupSheet> {
  Future<Translation>? _ai;

  @override
  void initState() {
    super.initState();
    if (widget.words.isEmpty) _ai = _translate();
  }

  Future<Translation> _translate() async {
    final client = await _sharedClient();
    return client.translate(widget.text, context: widget.sentence);
  }

  void _speak(String s) {
    final scope = AppScope.of(context);
    scope.speech.speak(s, rate: scope.settings.speechRate);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 20),
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    widget.text,
                    style: TextStyle(fontSize: 22, height: 1.4, fontWeight: FontWeight.w600, color: c.ink),
                  ),
                ),
                IconButton.filledTonal(
                  tooltip: 'Đọc',
                  onPressed: () => _speak(widget.text),
                  icon: const Icon(Icons.volume_up_rounded),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final w in widget.words) _WordCard(word: w, onSpeak: _speak),
            if (_ai == null && widget.words.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => setState(() => _ai = _translate()),
                  icon: const Icon(Icons.translate_rounded, size: 18),
                  label: const Text('Dịch theo ngữ cảnh (AI)'),
                ),
              ),
            if (_ai != null) _AiResult(future: _ai!, onRetry: () => setState(() => _ai = _translate()), onSpeak: _speak),
          ],
        ),
      ),
    );
  }
}

class _WordCard extends StatelessWidget {
  const _WordCard({required this.word, required this.onSpeak});

  final Word word;
  final void Function(String) onSpeak;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final w = word;
    final head = [
      if (w.kanji != null && w.kanji!.isNotEmpty) w.kanji!,
      w.word,
    ].join('  ');
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      decoration: c.cardBox(radius: Radii.control),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(head, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: c.ink)),
                if (w.reading != w.word)
                  Text(w.reading, style: TextStyle(fontSize: 14, color: c.inkSoft)),
                const SizedBox(height: 2),
                Text(w.meaning, style: TextStyle(fontSize: 15, color: c.ink)),
                Text(
                  'Bài ${w.lesson}${w.posVi.isEmpty ? '' : ' · ${w.posVi}'}',
                  style: TextStyle(fontSize: 12.5, color: c.inkFaint),
                ),
              ],
            ),
          ),
          RomajiTooltip(
            romaji: w.romaji,
            fallback: 'Đọc',
            child: IconButton(
              onPressed: () => onSpeak(w.reading.isEmpty ? w.word : w.reading),
              icon: Icon(Icons.volume_up_rounded, color: c.ai),
            ),
          ),
        ],
      ),
    );
  }
}

class _AiResult extends StatelessWidget {
  const _AiResult({required this.future, required this.onRetry, required this.onSpeak});

  final Future<Translation> future;
  final VoidCallback onRetry;
  final void Function(String) onSpeak;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return FutureBuilder<Translation>(
      future: future,
      builder: (context, snap) {
        if (snap.hasError) {
          final e = snap.error;
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    e is TranslateException ? e.message : 'Không dịch được, thử lại.',
                    style: TextStyle(color: c.shu),
                  ),
                ),
                TextButton(onPressed: onRetry, child: const Text('Thử lại')),
              ],
            ),
          );
        }
        final t = snap.data;
        if (t == null) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        TextStyle label() => TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.inkFaint);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (t.reading.isNotEmpty) ...[
              Text('Cách đọc', style: label()),
              Text(t.reading, style: TextStyle(fontSize: 16, height: 1.5, color: c.inkSoft)),
              const SizedBox(height: 10),
            ],
            Text('Nghĩa', style: label()),
            Text(t.vi, style: TextStyle(fontSize: 17, height: 1.45, color: c.ink)),
            if (t.words.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('Từng từ', style: label()),
              const SizedBox(height: 4),
              for (final w in t.words)
                InkWell(
                  onTap: () => onSpeak(w.jp),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: w.jp,
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: c.ink),
                          ),
                          if (w.reading.isNotEmpty && w.reading != w.jp)
                            TextSpan(text: '  ${w.reading}', style: TextStyle(color: c.inkSoft)),
                          TextSpan(text: '  —  ${w.vi}', style: TextStyle(color: c.ink)),
                        ],
                      ),
                      style: const TextStyle(fontSize: 15, height: 1.4),
                    ),
                  ),
                ),
            ],
            if (t.grammar.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('Ngữ pháp', style: label()),
              const SizedBox(height: 4),
              for (final g in t.grammar)
                Container(
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                  decoration: BoxDecoration(
                    color: c.aiWash,
                    borderRadius: BorderRadius.circular(Radii.control),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        g.pattern,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: c.ai,
                        ),
                      ),
                      if (g.match.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            'Trong câu: ${g.match}',
                            style: TextStyle(fontSize: 14, color: c.inkSoft),
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          g.vi,
                          style: TextStyle(fontSize: 15, height: 1.4, color: c.ink),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            const SizedBox(height: 8),
            Text(
              'Dịch bằng AI, có thể sai sót nhỏ.',
              style: TextStyle(fontSize: 12, color: c.inkFaint),
            ),
          ],
        );
      },
    );
  }
}
