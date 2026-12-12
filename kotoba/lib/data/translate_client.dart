import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'kv_store.dart';
import 'sync_service.dart' show apiBase;

class TranslateException implements Exception {
  const TranslateException(this.message);
  final String message;

  @override
  String toString() => 'TranslateException: $message';
}

class TranslatedWord {
  const TranslatedWord(this.jp, this.reading, this.vi);
  final String jp, reading, vi;
}

class TranslatedGrammar {
  const TranslatedGrammar(this.pattern, this.vi, [this.match = '']);

  /// Công thức, vd "N + まで". [match] là phần khớp trong đoạn, vd "駅まで".
  final String pattern, vi, match;
}

/// Kết quả dịch một đoạn bôi đen (Groq, qua `/kotoba-app/api/translate`).
class Translation {
  const Translation({
    required this.vi,
    required this.reading,
    this.words = const [],
    this.grammar = const [],
  });

  final String vi;
  final String reading;
  final List<TranslatedWord> words;
  final List<TranslatedGrammar> grammar;

  static String _s(Object? v) => v is String ? v : '';

  factory Translation.fromJson(Map<String, dynamic> j) => Translation(
    vi: _s(j['vi']),
    reading: _s(j['reading']),
    words: [
      for (final w in (j['words'] as List? ?? const []))
        if (w is Map) TranslatedWord(_s(w['jp']), _s(w['reading']), _s(w['vi'])),
    ],
    grammar: [
      for (final g in (j['grammar'] as List? ?? const []))
        if (g is Map) TranslatedGrammar(_s(g['pattern']), _s(g['vi']), _s(g['match'])),
    ],
  );

  Map<String, dynamic> toJson() => {
    'vi': vi,
    'reading': reading,
    'words': [
      for (final w in words) {'jp': w.jp, 'reading': w.reading, 'vi': w.vi},
    ],
    'grammar': [
      for (final g in grammar) {'pattern': g.pattern, 'match': g.match, 'vi': g.vi},
    ],
  };
}

/// Gọi máy chủ dịch, nhớ kết quả: đề cố định nên một đoạn tra một lần là đủ,
/// lần sau bôi lại hiện ngay, không tốn lượt Groq.
class TranslateClient {
  TranslateClient({http.Client? client, String? url, KvStore? kv})
    : _client = client ?? http.Client(),
      _url = Uri.parse(url ?? '$apiBase/api/translate'),
      _kv = kv;

  // v2: ngữ pháp dạng công thức; bản dịch kiểu cũ bỏ đi.
  static const cacheKey = 'translate-cache-v2.json';
  static const maxCached = 400;
  static const _timeout = Duration(seconds: 25);

  final http.Client _client;
  final Uri _url;
  final KvStore? _kv;

  /// Giữ thứ tự chèn: đầy thì bỏ mục cũ nhất.
  final Map<String, Translation> _cache = {};
  Future<void>? _loaded;

  Future<void> _load() => _loaded ??= () async {
    final kv = _kv;
    if (kv == null) return;
    try {
      final text = await kv.get(cacheKey);
      if (text == null) return;
      (jsonDecode(text) as Map).forEach((k, v) {
        if (v is Map) _cache['$k'] = Translation.fromJson(v.cast());
      });
    } on Object catch (e) {
      debugPrint('$cacheKey đọc lỗi: $e');
    }
  }();

  Future<Translation?> cached(String text) async {
    await _load();
    return _cache[text.trim()];
  }

  Future<Translation> translate(String text, {String context = ''}) async {
    final key = text.trim();
    final hit = await cached(key);
    if (hit != null) return hit;

    final http.Response res;
    try {
      res = await _client
          .post(
            _url,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'text': key, 'context': context}),
          )
          .timeout(_timeout);
    } on TimeoutException {
      throw const TranslateException('Mạng phản hồi quá chậm. Thử lại.');
    } on http.ClientException catch (e) {
      debugPrint('translate mạng lỗi: $e');
      throw const TranslateException('Cần kết nối mạng để dịch cả đoạn.');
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
      throw TranslateException(
        msg is String && msg.isNotEmpty ? msg : 'Không dịch được, thử lại.',
      );
    }
    final t = Translation.fromJson(body);
    if (t.vi.isEmpty) throw const TranslateException('Không dịch được, thử lại.');

    _cache.remove(key);
    _cache[key] = t;
    while (_cache.length > maxCached) {
      _cache.remove(_cache.keys.first);
    }
    unawaited(_save());
    return t;
  }

  Future<void> _save() async {
    final kv = _kv;
    if (kv == null) return;
    try {
      await kv.putAll({
        cacheKey: jsonEncode({
          for (final e in _cache.entries) e.key: e.value.toJson(),
        }),
      });
    } on Object catch (e) {
      debugPrint('không ghi được bộ nhớ dịch: $e');
    }
  }
}
