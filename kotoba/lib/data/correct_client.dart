import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'sync_service.dart' show apiBase;

/// Một câu trong bài dịch: đề tiếng Việt + gợi ý từ + đáp án tham khảo (câu
/// giáo trình) + bài anh làm.
class WorkItem {
  const WorkItem({
    required this.vi,
    this.hints = const [],
    this.ref = '',
    this.user = '',
  });

  final String vi;
  final List<String> hints;

  /// Đáp án tham khảo. Câu AI ra đề thì để trống.
  final String ref;
  final String user;

  WorkItem withUser(String v) =>
      WorkItem(vi: vi, hints: hints, ref: ref, user: v);

  /// Dòng đề như anh viết trong sổ: "Cái ô kia là của ai? (かさ)".
  String get prompt => hints.isEmpty ? vi : '$vi (${hints.join(', ')})';

  Map<String, dynamic> toJson() => {
    'vi': vi,
    if (hints.isNotEmpty) 'hints': hints,
    if (ref.isNotEmpty) 'ref': ref,
    'user': user,
  };

  factory WorkItem.fromJson(Map<String, dynamic> j) => WorkItem(
    vi: _s(j['vi']),
    hints: _list(j['hints']),
    ref: _s(j['ref']),
    user: _s(j['user']),
  );
}

enum Verdict { correct, wrong, blank }

class CorrectionError {
  const CorrectionError(this.wrote, this.fix, this.why, this.kind);
  final String wrote, fix, why, kind;
}

class CorrectionGrammar {
  const CorrectionGrammar({
    this.lesson,
    this.pattern = '',
    this.meaning = '',
    this.notes = const [],
  });
  final int? lesson;
  final String pattern, meaning;
  final List<String> notes;
}

/// Lời chữa một câu. Chuỗi có thể chứa `**...**` để in đậm.
class CorrectionItem {
  const CorrectionItem({
    required this.verdict,
    required this.user,
    required this.answer,
    this.errors = const [],
    this.grammar = const CorrectionGrammar(),
  });

  final Verdict verdict;
  final String user, answer;
  final List<CorrectionError> errors;
  final CorrectionGrammar grammar;

  factory CorrectionItem.fromJson(Map<String, dynamic> j) {
    final g = (j['grammar'] as Map?)?.cast<String, dynamic>() ?? const {};
    return CorrectionItem(
      verdict: switch (j['verdict']) {
        'correct' => Verdict.correct,
        'blank' => Verdict.blank,
        _ => Verdict.wrong,
      },
      user: _s(j['user']),
      answer: _s(j['answer']),
      errors: [
        for (final e in (j['errors'] as List? ?? const []))
          if (e is Map)
            CorrectionError(
              _s(e['wrote']),
              _s(e['fix']),
              _s(e['why']),
              _s(e['kind']),
            ),
      ],
      grammar: CorrectionGrammar(
        lesson: (g['lesson'] as num?)?.toInt(),
        pattern: _s(g['pattern']),
        meaning: _s(g['meaning']),
        notes: _list(g['notes']),
      ),
    );
  }
}

/// Kết quả chữa cả bài.
class Correction {
  const Correction({
    required this.items,
    this.summary = const [],
    this.next = const [],
  });

  final List<CorrectionItem> items;
  final List<String> summary;

  /// Ba câu mới AI ra, đánh vào lỗi vừa mắc. Chưa có đáp án.
  final List<WorkItem> next;

  int get correctCount =>
      items.where((i) => i.verdict == Verdict.correct).length;

  factory Correction.fromJson(Map<String, dynamic> j) => Correction(
    items: [
      for (final it in (j['items'] as List? ?? const []))
        if (it is Map) CorrectionItem.fromJson(it.cast()),
    ],
    summary: _list(j['summary']),
    next: [
      for (final n in (j['next'] as List? ?? const []))
        if (n is Map) WorkItem.fromJson(n.cast()),
    ],
  );
}

class CorrectException implements Exception {
  const CorrectException(this.message);
  final String message;
  @override
  String toString() => message;
}

String _s(Object? v) => v is String ? v : '';
List<String> _list(Object? v) =>
    v is List ? v.whereType<String>().toList() : const [];

/// Gửi bài lên `/kotoba-app/api/correct` (Groq chữa). Không nhớ đệm: mỗi lần
/// anh làm là một bài khác.
class CorrectClient {
  CorrectClient({http.Client? client, String? url})
    : _client = client ?? http.Client(),
      _url = Uri.parse(url ?? '$apiBase/api/correct');

  final http.Client _client;
  final Uri _url;

  /// Model suy luận chữa cả bài mất tới vài chục giây.
  static const _timeout = Duration(seconds: 75);

  Future<({Correction correction, Map<String, dynamic> raw})> correct(
    List<WorkItem> items, {
    required Set<int> lessons,
  }) async {
    final http.Response res;
    try {
      res = await _client
          .post(
            _url,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'lessons': (lessons.toList()..sort()),
              'items': [for (final it in items) it.toJson()],
            }),
          )
          .timeout(_timeout);
    } on TimeoutException {
      throw const CorrectException('AI chữa lâu quá. Thử nộp lại.');
    } on http.ClientException catch (e) {
      debugPrint('correct mạng lỗi: $e');
      throw const CorrectException('Cần kết nối mạng để AI chữa bài.');
    }

    Map<String, dynamic>? body;
    try {
      final b = jsonDecode(utf8.decode(res.bodyBytes));
      if (b is Map) body = b.cast<String, dynamic>();
    } on FormatException {
      body = null;
    }
    if (res.statusCode != 200 || body == null) {
      final msg = body?['error'];
      throw CorrectException(
        msg is String && msg.isNotEmpty
            ? msg
            : 'Không chữa được (mã ${res.statusCode}). Thử lại.',
      );
    }
    final c = Correction.fromJson(body);
    if (c.items.length != items.length) {
      throw const CorrectException('AI chữa thiếu câu. Thử nộp lại.');
    }
    return (correction: c, raw: body);
  }
}
