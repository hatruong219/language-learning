import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

/// Từ vựng Minna gắn vào từng câu của đề thi thử (`assets/exam-words.json`,
/// sinh bởi `tools/index-exam-words.py` lúc soạn đề — tiếng Nhật viết liền nên
/// phải tách từ bằng bộ phân tích hình thái, không làm được gọn trong app).
class QuestionWords {
  const QuestionWords(this.all, this.blame);

  /// Mọi từ xuất hiện trong câu (đề, lựa chọn, đoạn đọc, hội thoại).
  final List<String> all;

  /// Từ bị coi là "yếu" khi làm sai câu này. Chỉ câu từ vựng mới có: sai câu
  /// ngữ pháp hay câu nghe không có nghĩa là không biết từ.
  final List<String> blame;
}

class ExamWordIndex {
  const ExamWordIndex(this.questions, this.lexicon);

  static const empty = ExamWordIndex({}, {});

  /// question id → từ.
  final Map<String, QuestionWords> questions;

  /// Chữ đúng như trong đề (kể cả dạng đã chia, `行きました`) → word id.
  final Map<String, List<String>> lexicon;

  /// Mọi từ của đề, không lặp.
  Set<String> get allWords => {
    for (final q in questions.values) ...q.all,
  };

  /// Từ của đề có mặt trong [text] (đoạn được bôi đen). Đoạn dài thì chữ ngắn
  /// dễ khớp nhầm, nên chỉ xét chữ dài từ 2 ký tự hoặc chữ Hán.
  Set<String> wordsIn(String text) {
    final out = <String>{};
    for (final e in lexicon.entries) {
      final k = e.key;
      if (k.length < 2 && !_isKanji(k)) continue;
      if (text.contains(k)) out.addAll(e.value);
    }
    return out;
  }

  static bool _isKanji(String s) =>
      s.runes.every((r) => r >= 0x4E00 && r <= 0x9FFF);
}

class ExamWords {
  const ExamWords(this._byExam);

  static const assetPath = 'assets/exam-words.json';
  static const none = ExamWords({});

  final Map<String, ExamWordIndex> _byExam;

  ExamWordIndex of(String examId) => _byExam[examId] ?? ExamWordIndex.empty;

  bool has(String examId) => _byExam.containsKey(examId);

  factory ExamWords.fromJson(Map<String, dynamic> j) {
    List<String> strs(Object? v) =>
        v is List ? [for (final x in v) '$x'] : const [];
    final out = <String, ExamWordIndex>{};
    final exams = j['exams'];
    if (exams is Map) {
      exams.forEach((id, raw) {
        if (raw is! Map) return;
        final qs = <String, QuestionWords>{};
        final q = raw['q'];
        if (q is Map) {
          q.forEach((qid, v) {
            if (v is Map) qs['$qid'] = QuestionWords(strs(v['w']), strs(v['k']));
          });
        }
        final lex = <String, List<String>>{};
        final l = raw['lex'];
        if (l is Map) l.forEach((k, v) => lex['$k'] = strs(v));
        out['$id'] = ExamWordIndex(qs, lex);
      });
    }
    return ExamWords(out);
  }

  static Future<ExamWords>? _loading;

  /// Nạp một lần. Hỏng thì chạy tiếp không có chỉ mục (đề vẫn làm được).
  static Future<ExamWords> load() => _loading ??= rootBundle
      .loadString(assetPath)
      .then((s) => ExamWords.fromJson(jsonDecode(s) as Map<String, dynamic>))
      .catchError((Object _) => none);
}
