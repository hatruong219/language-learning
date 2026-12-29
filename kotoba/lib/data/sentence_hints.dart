import 'grammar.dart';
import 'vocabulary.dart';

/// Gợi ý từ cho một câu dịch, kiểu anh vẫn ghi trong sổ:
/// "Cái đồng hồ này bao nhiêu tiền? (とけい)".
///
/// Lấy những từ vựng (danh từ, động từ, tính từ) đã học tới [maxLesson] có mặt
/// trong bản kana của câu. Động từ đuôi ます so theo gốc, nên かえりました vẫn
/// gợi ý かえります. Ưu tiên từ dài, không chồng lên nhau, tối đa [limit] từ,
/// theo thứ tự xuất hiện trong câu.
List<String> sentenceHints(
  Sentence s,
  Vocabulary vocab, {
  required int maxLesson,
  int limit = 4,
}) {
  final text = s.jaKana;
  final cands = <({String show, String stem})>[];
  final seen = <String>{};
  for (final w in vocab.words) {
    if (w.lesson > maxLesson) continue;
    final pos = w.posVi;
    final isVerb = pos == 'động từ';
    final content = pos == 'danh từ' || isVerb || pos.startsWith('tính từ');
    if (!content) continue;
    final r = w.reading.trim();
    if (r.length < 2 || r.contains('～') || r.contains(' ') || !seen.add(r)) {
      continue;
    }
    final stem = isVerb && r.endsWith('ます') ? r.substring(0, r.length - 2) : r;
    if (stem.length < 2) continue;
    cands.add((show: r, stem: stem));
  }
  // Dài trước: かいしゃいん phải thắng かいしゃ.
  cands.sort((a, b) => b.stem.length.compareTo(a.stem.length));

  final taken = List<bool>.filled(text.length, false);
  final hits = <({int at, String show})>[];
  for (final c in cands) {
    var from = 0;
    while (true) {
      final at = text.indexOf(c.stem, from);
      if (at < 0) break;
      final end = at + c.stem.length;
      if (!taken.sublist(at, end).contains(true)) {
        for (var i = at; i < end; i++) {
          taken[i] = true;
        }
        hits.add((at: at, show: c.show));
        break;
      }
      from = at + 1;
    }
  }
  hits.sort((a, b) => a.at.compareTo(b.at));
  return [for (final h in hits.take(limit)) h.show];
}
