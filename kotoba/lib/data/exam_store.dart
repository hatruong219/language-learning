import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'exam.dart';
import 'kv_store.dart';
import 'kv_store_factory.dart';

/// Một lần nộp bài.
class ExamAttempt {
  const ExamAttempt({
    required this.at,
    required this.total,
    required this.part1,
    required this.part2,
    required this.pass,
    required this.usedSec,
  });

  /// `2026-12-06 21:30`, giờ máy.
  final String at;
  final int total, part1, part2, usedSec;
  final bool pass;

  Map<String, dynamic> toJson() => {
    'at': at,
    'total': total,
    'p1': part1,
    'p2': part2,
    'pass': pass,
    'used': usedSec,
  };

  factory ExamAttempt.fromJson(Map<String, dynamic> j) => ExamAttempt(
    at: '${j['at'] ?? ''}',
    total: (j['total'] as num?)?.toInt() ?? 0,
    part1: (j['p1'] as num?)?.toInt() ?? 0,
    part2: (j['p2'] as num?)?.toInt() ?? 0,
    pass: j['pass'] == true,
    usedSec: (j['used'] as num?)?.toInt() ?? 0,
  );
}

/// Bài làm của một đề: lần đang làm dở (nếu có), lần vừa nộp, và lịch sử.
class ExamRecord {
  ExamRecord();

  /// Câu trả lời của lần đang làm hoặc lần vừa nộp.
  final Map<String, String> answers = {};

  /// Mốc bắt đầu lần đang làm (ms). Null là chưa bắt đầu.
  int? startedAt;

  /// Lần gần nhất đã nộp — xem lại đáp án ngay sau khi nộp.
  bool submitted = false;
  int usedSec = 0;

  final List<ExamAttempt> attempts = [];

  /// Anh tự đánh dấu "Mastered": đề đã thuộc, cất khỏi danh sách mặc định.
  bool mastered = false;

  /// Lần nộp gần nhất, null nếu chưa nộp lần nào.
  ExamAttempt? get last => attempts.isEmpty ? null : attempts.last;

  bool get inProgress => startedAt != null && !submitted;

  Map<String, dynamic> toJson() => {
    'answers': answers,
    if (startedAt != null) 'startedAt': startedAt,
    if (submitted) 'submitted': true,
    if (usedSec != 0) 'used': usedSec,
    'attempts': [for (final a in attempts) a.toJson()],
    if (mastered) 'mastered': true,
  };

  factory ExamRecord.fromJson(Map<String, dynamic> j) {
    final r = ExamRecord();
    final a = j['answers'];
    if (a is Map) {
      a.forEach((k, v) => r.answers['$k'] = '$v');
    }
    r.startedAt = (j['startedAt'] as num?)?.toInt();
    r.submitted = j['submitted'] == true;
    r.usedSec = (j['used'] as num?)?.toInt() ?? 0;
    r.mastered = j['mastered'] == true;
    for (final x in (j['attempts'] as List? ?? const [])) {
      if (x is Map) r.attempts.add(ExamAttempt.fromJson(x.cast()));
    }
    return r;
  }
}

/// Bài làm thi thử, cất trong máy như tiến độ và cài đặt.
class ExamStore extends ChangeNotifier {
  ExamStore._(this._kv, this._records, {bool unsafe = false})
    : _unsafe = unsafe;

  @visibleForTesting
  ExamStore.inMemory() : _kv = null, _records = {}, _unsafe = false;

  static const key = 'exams.json';

  final KvStore? _kv;
  final Map<String, ExamRecord> _records;
  final bool _unsafe;
  Timer? _pending;

  static Future<ExamStore>? _shared;

  /// Kho dùng chung cả app, mở một lần.
  static Future<ExamStore> shared() => _shared ??= open();

  /// Ghi ngay kho dùng chung nếu đã mở (gọi khi app sắp bị đóng).
  static void flushShared() => _shared?.then((s) => s.flush(), onError: (_) {});

  static Future<ExamStore> open({KvStore? kv}) async {
    final store = kv ?? await openDefaultKvStore();
    final records = <String, ExamRecord>{};
    var unsafe = false;
    try {
      final text = await store.get(key);
      if (text != null) {
        final raw = jsonDecode(text) as Map;
        raw.forEach((k, v) {
          if (v is Map) records['$k'] = ExamRecord.fromJson(v.cast());
        });
      }
    } on Object catch (e) {
      // Đọc hay giải mã lỗi: chạy với kho trống nhưng KHÔNG ghi đè bản cũ.
      debugPrint('$key đọc lỗi ($e) — chạy không lưu trong phiên này');
      unsafe = true;
    }
    return ExamStore._(store, records, unsafe: unsafe);
  }

  ExamRecord recordOf(String examId) =>
      _records.putIfAbsent(examId, ExamRecord.new);

  ExamRecord? peek(String examId) => _records[examId];

  void start(String examId, DateTime now) {
    final r = recordOf(examId);
    r.answers.clear();
    r.submitted = false;
    r.usedSec = 0;
    r.startedAt = now.millisecondsSinceEpoch;
    _changed();
  }

  void answer(String examId, String questionId, String option) {
    final r = recordOf(examId);
    if (!r.inProgress) return;
    r.answers[questionId] = option;
    _changed();
  }

  ExamAttempt submit(Exam exam, DateTime now) {
    final r = recordOf(exam.id);
    final score = ExamScore.of(exam, r.answers);
    final used = r.startedAt == null
        ? 0
        : ((now.millisecondsSinceEpoch - r.startedAt!) / 1000).round();
    final attempt = ExamAttempt(
      at: '${now.year}-${_two(now.month)}-${_two(now.day)} '
          '${_two(now.hour)}:${_two(now.minute)}',
      total: score.total,
      part1: score.part1,
      part2: score.part2,
      pass: score.pass,
      usedSec: used,
    );
    r.submitted = true;
    r.usedSec = used;
    r.attempts.add(attempt);
    if (r.attempts.length > 30) r.attempts.removeAt(0);
    _changed();
    return attempt;
  }

  /// Về màn bắt đầu để thi lại; lịch sử giữ nguyên.
  void reset(String examId) {
    final r = recordOf(examId);
    r.answers.clear();
    r.submitted = false;
    r.usedSec = 0;
    r.startedAt = null;
    _changed();
  }

  void setMastered(String examId, bool value) {
    final r = recordOf(examId);
    if (r.mastered == value) return;
    r.mastered = value;
    _changed();
  }

  bool isMastered(String examId) => _records[examId]?.mastered ?? false;

  static String _two(int n) => n.toString().padLeft(2, '0');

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
          for (final e in _records.entries) e.key: e.value.toJson(),
        }),
      });
    } on Object catch (e) {
      debugPrint('không ghi được bài thi: $e');
    }
  }

  @override
  void dispose() {
    _pending?.cancel();
    super.dispose();
  }
}
