import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'exam.dart';
import 'exam_words.dart';
import 'kv_store.dart';
import 'kv_store_factory.dart';

/// Tình trạng một từ, theo những lần gặp nó trong đề thi thử.
class ExamWordState {
  ExamWordState();

  /// Số lần nộp bài có gặp từ này.
  int seen = 0;

  /// Số lần nộp bài LIÊN TIẾP gặp từ này trong câu làm đúng, không sai, không
  /// phải tra. Đủ [ExamVocabStore.masteredAfter] là coi như đã nắm.
  int streak = 0;

  /// Đang yếu: làm sai câu từ vựng có từ này, hoặc đã bôi đen tra nó.
  bool weak = false;

  Map<String, dynamic> toJson() => {
    'n': seen,
    if (streak != 0) 's': streak,
    if (weak) 'k': true,
  };

  factory ExamWordState.fromJson(Map<String, dynamic> j) => ExamWordState()
    ..seen = (j['n'] as num?)?.toInt() ?? 0
    ..streak = (j['s'] as num?)?.toInt() ?? 0
    ..weak = j['k'] == true;
}

/// Số liệu từ vựng trong một phạm vi bài.
class ExamWordStats {
  const ExamWordStats({
    required this.total,
    required this.seen,
    required this.mastered,
    required this.weak,
  });

  final int total, seen, mastered, weak;
}

/// Từ vựng học qua luyện đề: mỗi lần nộp bài, từ trong câu đúng được cộng một
/// lượt, từ của câu từ vựng làm sai thành "yếu". Bôi đen tra từ lúc chữa bài
/// cũng làm từ thành yếu — đã phải tra là chưa chắc.
class ExamVocabStore extends ChangeNotifier {
  ExamVocabStore._(this._kv, this._words, {bool unsafe = false})
    : _unsafe = unsafe;

  @visibleForTesting
  ExamVocabStore.inMemory() : _kv = null, _words = {}, _unsafe = false;

  static const key = 'exam-vocab.json';

  /// Gặp đúng 3 lần nộp bài liên tiếp thì coi như đã nắm.
  static const masteredAfter = 3;

  final KvStore? _kv;
  final Map<String, ExamWordState> _words;
  final bool _unsafe;
  Timer? _pending;

  static Future<ExamVocabStore>? _shared;

  static Future<ExamVocabStore> shared() => _shared ??= open();

  static void flushShared() =>
      _shared?.then((s) => s.flush(), onError: (_) {});

  static Future<ExamVocabStore> open({KvStore? kv}) async {
    final store = kv ?? await openDefaultKvStore();
    final words = <String, ExamWordState>{};
    var unsafe = false;
    try {
      final text = await store.get(key);
      if (text != null) {
        (jsonDecode(text) as Map).forEach((k, v) {
          if (v is Map) words['$k'] = ExamWordState.fromJson(v.cast());
        });
      }
    } on Object catch (e) {
      debugPrint('$key đọc lỗi ($e) — chạy không lưu trong phiên này');
      unsafe = true;
    }
    return ExamVocabStore._(store, words, unsafe: unsafe);
  }

  ExamWordState? peek(String wordId) => _words[wordId];

  bool isWeak(String wordId) => _words[wordId]?.weak ?? false;

  bool isMastered(String wordId) =>
      (_words[wordId]?.streak ?? 0) >= masteredAfter;

  Iterable<String> get weakIds =>
      _words.entries.where((e) => e.value.weak).map((e) => e.key);

  /// Số từ đang yếu trong đề.
  int weakCountIn(ExamWordIndex index) =>
      index.allWords.where(isWeak).length;

  /// Ghi nhận một lần nộp bài.
  void recordSubmit(Exam exam, Map<String, String> answers, ExamWordIndex index) {
    final credit = <String>{};
    final weak = <String>{};
    final seen = <String>{};
    for (final q in exam.questions) {
      final w = index.questions[q.id];
      if (w == null) continue;
      seen.addAll(w.all);
      if (answers[q.id] == q.answer) {
        credit.addAll(w.all);
      } else if (q.section == ExamSection.vocab) {
        weak.addAll(w.blame);
      }
    }
    if (seen.isEmpty) return;
    credit.removeAll(weak);
    for (final id in seen) {
      final s = _words.putIfAbsent(id, ExamWordState.new)..seen += 1;
      if (weak.contains(id)) {
        s
          ..streak = 0
          ..weak = true;
      } else if (credit.contains(id)) {
        s.streak += 1;
        if (s.streak >= masteredAfter) s.weak = false;
      }
    }
    _changed();
  }

  /// Bôi đen tra những từ này lúc chữa bài.
  void markLookedUp(Iterable<String> ids) {
    var changed = false;
    for (final id in ids) {
      final s = _words.putIfAbsent(id, ExamWordState.new);
      if (!s.weak || s.streak != 0) changed = true;
      s
        ..streak = 0
        ..weak = true;
    }
    if (changed) _changed();
  }

  /// Số liệu cho các từ có trong [wordIds] (thường là từ của bài 1–N).
  ExamWordStats statsFor(Iterable<String> wordIds) {
    var total = 0, seen = 0, mastered = 0, weak = 0;
    for (final id in wordIds) {
      total++;
      final s = _words[id];
      if (s == null || s.seen == 0) continue;
      seen++;
      if (s.streak >= masteredAfter) mastered++;
      if (s.weak) weak++;
    }
    return ExamWordStats(total: total, seen: seen, mastered: mastered, weak: weak);
  }

  void _changed() {
    _pending?.cancel();
    if (_kv != null && !_unsafe) {
      _pending = Timer(const Duration(milliseconds: 400), flush);
    }
    notifyListeners();
  }

  Future<void> flush() async {
    _pending?.cancel();
    _pending = null;
    final kv = _kv;
    if (kv == null || _unsafe) return;
    try {
      await kv.putAll({
        key: jsonEncode({
          for (final e in _words.entries) e.key: e.value.toJson(),
        }),
      });
    } on Object catch (e) {
      debugPrint('không ghi được tiến độ từ: $e');
    }
  }

  @override
  void dispose() {
    _pending?.cancel();
    super.dispose();
  }
}
