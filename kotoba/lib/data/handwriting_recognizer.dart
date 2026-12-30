import 'dart:async';
import 'dart:convert';
import 'dart:ui' show Offset;

import 'package:http/http.dart' as http;

import 'answer_matcher.dart';
import 'vocabulary.dart';

/// Nhận dạng chữ viết tay tiếng Nhật bằng dịch vụ handwriting của Google Input
/// Tools (cùng dịch vụ bàn phím viết tay của Google Dịch dùng). Dịch vụ cho gọi
/// thẳng từ trình duyệt (CORS *), không cần khoá, chỉ gửi toạ độ nét.
class HandwritingRecognizer {
  HandwritingRecognizer({http.Client? client})
    : _client = client ?? http.Client();

  final http.Client _client;

  static final _url = Uri.parse(
    'https://inputtools.google.com/request'
    '?ime=handwriting&app=translate&dbg=0&cs=1&oe=UTF-8',
  );
  static const _timeout = Duration(seconds: 12);

  /// Trả về các ứng viên, tốt nhất trước. Lỗi mạng/dịch vụ → ném
  /// [RecognizeException] để màn viết lùi về tự chấm.
  ///
  /// [strokes] tính theo đơn vị chiều cao khung (y 0..1, x 0..rộng/cao).
  Future<List<String>> recognize(List<List<Offset>> strokes) async {
    const h = 500.0;
    var maxX = 1.6;
    for (final s in strokes) {
      for (final p in s) {
        if (p.dx > maxX) maxX = p.dx;
      }
    }
    final w = h * (maxX + 0.05);
    final ink = [
      for (final s in strokes)
        if (s.isNotEmpty)
          [
            [for (final p in s) (p.dx * h).round()],
            [for (final p in s) (p.dy * h).round()],
          ],
    ];
    if (ink.isEmpty) return const [];
    final body = jsonEncode({
      'options': 'enable_pre_space',
      'requests': [
        {
          'writing_guide': {
            'writing_area_width': w.round(),
            'writing_area_height': h.round(),
          },
          'ink': ink,
          'language': 'ja',
        },
      ],
    });
    final http.Response res;
    try {
      res = await _client
          .post(_url, headers: {'Content-Type': 'application/json'}, body: body)
          .timeout(_timeout);
    } on TimeoutException {
      throw const RecognizeException('Máy chấm phản hồi quá lâu.');
    } catch (_) {
      throw const RecognizeException('Không kết nối được máy chấm.');
    }
    if (res.statusCode != 200) {
      throw RecognizeException('Máy chấm lỗi (${res.statusCode}).');
    }
    return parseCandidates(utf8.decode(res.bodyBytes));
  }
}

class RecognizeException implements Exception {
  const RecognizeException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// `["SUCCESS",[["id",["一","ー",…],[],{…}]]]` → `["一","ー",…]`.
List<String> parseCandidates(String body) {
  final Object? j;
  try {
    j = jsonDecode(body);
  } catch (_) {
    throw const RecognizeException('Máy chấm trả về dữ liệu lạ.');
  }
  if (j is! List || j.length < 2 || j[0] != 'SUCCESS') {
    throw const RecognizeException('Máy chấm không đọc được nét.');
  }
  final first = (j[1] as List?)?.firstOrNull;
  if (first is! List || first.length < 2 || first[1] is! List) return const [];
  return [for (final c in first[1] as List) c.toString()];
}

/// Số ứng viên đầu được xét: nét tay xấu thì chữ đúng hay rơi xuống hạng 2–3,
/// nhưng xét cả 10 thì viết bừa cũng dễ "trúng" với từ một chữ cái.
const recognizeTopN = 5;

/// Hạng càng sau càng kém chắc: khớp hẳn ở hạng 1 = 100%, hạng 3 = 85%.
const _rankWeight = [1.0, 0.9, 0.85, 0.8, 0.75];

/// Từ mức này trở lên thì tự tính "Nhớ rồi".
const autoPassPercent = 80;

/// Độ khớp giữa chữ máy đọc và đáp án, 0–100, kèm ứng viên được dùng.
///
/// Dịch vụ không trả điểm tin cậy, nên điểm = trọng số theo hạng khi khớp đủ
/// từng chữ; thiếu/sai chữ thì (độ giống chữ)² × trọng số, tối đa 79%, lấy cao nhất trong 5 ứng viên đầu và
/// mọi dạng đáp án (kana, chữ gốc, kanji).
({int percent, String? read}) scoreCandidates(
  Word word,
  List<String> candidates,
) {
  final answers = {
    for (final a in [word.word, word.reading, word.kanji])
      if (normalize(a).isNotEmpty) normalize(a),
  };
  var best = 0.0;
  String? read;
  final top = candidates.take(recognizeTopN).toList();
  for (var i = 0; i < top.length; i++) {
    final t = normalize(top[i]);
    if (t.isEmpty) continue;
    for (final a in answers) {
      final sim =
          1 - _editDistance(t, a) / (t.length > a.length ? t.length : a.length);
      // Thiếu/sai dù một chữ thì không bao giờ tới mức tự tính nhớ rồi:
      // phạt bình phương và chặn dưới [autoPassPercent].
      final v = sim >= 1
          ? _rankWeight[i]
          : (sim * sim * _rankWeight[i]).clamp(
              0.0,
              (autoPassPercent - 1) / 100,
            );
      if (v > best) {
        best = v;
        read = top[i];
      }
    }
  }
  return (percent: (best * 100).round(), read: read ?? top.firstOrNull);
}

int _editDistance(String a, String b) {
  final x = a.runes.toList(), y = b.runes.toList();
  var prev = List<int>.generate(y.length + 1, (j) => j);
  for (var i = 1; i <= x.length; i++) {
    final cur = List<int>.filled(y.length + 1, 0)..[0] = i;
    for (var j = 1; j <= y.length; j++) {
      final cost = x[i - 1] == y[j - 1] ? 0 : 1;
      cur[j] = [
        prev[j] + 1,
        cur[j - 1] + 1,
        prev[j - 1] + cost,
      ].reduce((m, n) => m < n ? m : n);
    }
    prev = cur;
  }
  return prev[y.length];
}
