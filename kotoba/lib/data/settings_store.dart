import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'daily_plan.dart';
import 'kv_store.dart';
import 'kv_store_factory.dart';

/// Cài đặt của app. Cùng cách cất như tiến độ: một chuỗi JSON trong kho khoá–giá trị.
class SettingsStore extends ChangeNotifier {
  SettingsStore._(this._kv, Map<String, dynamic> raw, {bool unsafe = false})
    : _raw = raw,
      _unsafe = unsafe;

  /// Bản không ghi vào đâu cả, dùng cho test dựng giao diện.
  @visibleForTesting
  SettingsStore.inMemory() : _kv = null, _raw = {}, _unsafe = false;

  /// Khoá trong kho (giữ tên file cũ).
  static const key = 'settings.json';

  final KvStore? _kv;
  final Map<String, dynamic> _raw;
  Timer? _pending;

  /// Đọc kho lỗi đầu phiên: không ghi đè bản trong kho.
  final bool _unsafe;

  static Future<SettingsStore> open({KvStore? kv}) async {
    final store = kv ?? await openDefaultKvStore();
    var raw = <String, dynamic>{};
    var unsafe = false;
    String? text;
    try {
      text = await store.get(key);
    } on Object catch (e) {
      // Đọc lỗi tạm thời: dùng mặc định nhưng không ghi đè bản trong kho.
      debugPrint('$key đọc lỗi ($e) — chạy không lưu trong phiên này');
      unsafe = true;
      store.markUnsafe();
    }
    if (text != null) {
      try {
        raw = (jsonDecode(text) as Map).cast<String, dynamic>();
      } on FormatException catch (e) {
        unsafe = await _quarantine(store, e);
      } on TypeError catch (e) {
        unsafe = await _quarantine(store, e);
      }
    }
    return SettingsStore._(store, raw, unsafe: unsafe);
  }

  /// Bản hỏng thật: đổi khoá để còn cứu tay. Trả true nếu đổi khoá cũng hỏng.
  static Future<bool> _quarantine(KvStore store, Object e) async {
    debugPrint('$key giải mã không được ($e) — đổi sang $key.broken');
    try {
      await store.rename(key, '$key.broken');
      return false;
    } on Object catch (_) {
      store.markUnsafe();
      return true;
    }
  }

  T _get<T>(String key, T fallback) {
    final v = _raw[key];
    return v is T ? v : fallback;
  }

  void _set(String key, Object value) {
    final old = _raw[key];
    if (old == value) return;
    // List so sánh bằng == là so identity, không so nội dung — chọn lại đúng
    // bộ bài cũ sẽ bị coi là "đổi" và ghi đĩa vô ích.
    if (old is List && value is List && old.length == value.length) {
      var same = true;
      for (var i = 0; i < old.length; i++) {
        if (old[i] != value[i]) {
          same = false;
          break;
        }
      }
      if (same) return;
    }
    _raw[key] = value;
    _pending?.cancel();
    if (_kv != null && !_unsafe) {
      _pending = Timer(const Duration(milliseconds: 400), flush);
    }
    notifyListeners();
  }

  // ── Chấm điểm ────────────────────────────────────────────────
  /// Coi びょういん và びよういん là một. Tắt sẵn — chấm nghiêm thì học chắc hơn.
  bool get ignoreLongVowel => _get('ignoreLongVowel', false);
  set ignoreLongVowel(bool v) => _set('ignoreLongVowel', v);

  /// Cho gõ hiragana thay katakana và ngược lại. Tắt sẵn: テープ ≠ てーぷ,
  /// đúng theo quy ước dữ liệu và theo app quiz trên desktop.
  bool get mixKana => _get('mixKana', false);
  set mixKana(bool v) => _set('mixKana', v);

  // ── Cách nhập ────────────────────────────────────────────────
  /// Tắt sẵn: bàn phím tiếng Nhật của iOS lo việc đổi chữ, app không đụng vào.
  /// Bật lên thì app tự đổi romaji sang kana, gõ bằng bàn phím nào cũng được.
  bool get autoRomaji => _get('autoRomaji', false);
  set autoRomaji(bool v) => _set('autoRomaji', v);

  // ── Giọng đọc ────────────────────────────────────────────────
  double get speechRate => _get('speechRate', 0.45);
  set speechRate(double v) => _set('speechRate', v);

  bool get autoSpeakAnswer => _get('autoSpeakAnswer', true);
  set autoSpeakAnswer(bool v) => _set('autoSpeakAnswer', v);

  // ── Nhớ lựa chọn lần trước ───────────────────────────────────
  /// Những bài đã chọn ở lần học gần nhất. Mở app lên là vào học ngay, khỏi
  /// phải bấm lại từ đầu mỗi lần — thao tác đó lặp lại mỗi ngày.
  Set<int> get lastLessons {
    final raw = _raw['lastLessons'];
    if (raw is! List) return const {};
    return raw.whereType<num>().map((n) => n.toInt()).toSet();
  }

  set lastLessons(Set<int> v) => _set('lastLessons', (v.toList()..sort()));

  /// Chế độ gõ hay đọc của lần trước.
  bool get lastModeIsSpeak => _get('lastModeIsSpeak', false);
  set lastModeIsSpeak(bool v) => _set('lastModeIsSpeak', v);

  // ── Phiên học ────────────────────────────────────────────────
  /// Bật sẵn để tránh nhớ vẹt theo vị trí. Tắt thì chạy đúng thứ tự giáo trình.
  bool get shuffle => _get('shuffle', true);
  set shuffle(bool v) => _set('shuffle', v);

  // ── Ôn bắt buộc ─────────────────────────────────────────────
  /// Bật sẵn: tới giờ hẹn là phải lật hết thẻ "Cần học lại" mới vào được app.
  bool get reviewEnabled => _get('reviewEnabled', true);
  set reviewEnabled(bool v) => _set('reviewEnabled', v);

  /// Giờ ôn, tính bằng phút từ nửa đêm. Mặc định 21:00.
  int get reviewMinutes {
    final v = _raw['reviewMinutes'];
    return v is num ? v.toInt().clamp(0, 24 * 60 - 1) : 21 * 60;
  }

  set reviewMinutes(int v) => _set('reviewMinutes', v.clamp(0, 24 * 60 - 1));

  /// Ngày (dayKey) đã ôn xong gần nhất.
  String? get reviewDoneDay => _get<String?>('reviewDoneDay', null);
  set reviewDoneDay(String? v) =>
      v == null ? _remove('reviewDoneDay') : _set('reviewDoneDay', v);

  /// Bấm "Để sau" ở màn ôn bắt buộc: không bật lại trước giờ này.
  DateTime? get reviewSnoozedUntil {
    final v = _raw['reviewSnoozedUntil'];
    return v is num ? DateTime.fromMillisecondsSinceEpoch(v.toInt()) : null;
  }

  set reviewSnoozedUntil(DateTime? v) => v == null
      ? _remove('reviewSnoozedUntil')
      : _set('reviewSnoozedUntil', v.millisecondsSinceEpoch);

  /// Thẻ đã lật trong ngày [day] — để mở lại giữa chừng thì làm tiếp, không
  /// lật lại từ đầu. Sang ngày khác thì coi như trống.
  Set<String> reviewSeenOn(String day) {
    if (_raw['reviewSeenDay'] != day) return const {};
    final raw = _raw['reviewSeen'];
    return raw is List ? raw.whereType<String>().toSet() : const {};
  }

  void markReviewSeen(String day, String wordId) {
    final seen = {...reviewSeenOn(day), wordId};
    _raw['reviewSeenDay'] = day;
    _set('reviewSeen', seen.toList());
  }

  // ── Từ vựng mỗi ngày ────────────────────────────────────────
  /// Lịch tuần: dayKey → nội dung ngày đó. Ngày không có thì coi như trống.
  Map<String, DayPlan> get dailyPlans {
    final raw = _raw['dailyPlan'];
    if (raw is! Map) return const {};
    return {
      for (final e in raw.entries)
        if (e.key is String && e.value is List)
          e.key as String: DayPlan.decode(
            (e.value as List).whereType<String>().toList(),
          ),
    };
  }

  DayPlan dailyPlanOn(String day) => dailyPlans[day] ?? const DayPlan();

  /// Ghi kế hoạch cho nhiều ngày cùng lúc. Ngày cũ hơn [today] 30 ngày bị dọn
  /// đi để chuỗi cài đặt không phình mãi.
  void setDailyPlans(Map<String, DayPlan> changes, {required String today}) {
    final cutoff = DateTime.parse(today).subtract(const Duration(days: 30));
    final next = <String, List<String>>{};
    for (final e in {...dailyPlans, ...changes}.entries) {
      final d = DateTime.tryParse(e.key);
      if (d == null || d.isBefore(cutoff) || e.value.isEmpty) continue;
      next[e.key] = e.value.encode();
    }
    _set('dailyPlan', next);
  }

  /// Chế độ của tab Học ngay: true = viết tay, false = gõ. Mặc định viết.
  bool get dailyWrite => _get('dailyWrite', true);
  set dailyWrite(bool v) => _set('dailyWrite', v);

  // ── Luyện dịch (AI chữa) ─────────────────────────────────────
  /// Bài đang làm / vừa chữa: {lessons, items, correction?}. Giữ lại để iPhone
  /// tắt app giữa chừng thì mở lên vẫn còn bài và lời chữa.
  Map<String, dynamic>? get translateWork {
    final v = _raw['translateWork'];
    return v is Map ? v.cast<String, dynamic>() : null;
  }

  set translateWork(Map<String, dynamic>? v) =>
      v == null ? _remove('translateWork') : _set('translateWork', v);

  /// Buổi flashcard hôm nay đang học dở (xem [SrsSession]).
  Map<String, dynamic>? get srsSession {
    final v = _raw['srsSession'];
    return v is Map ? v.cast<String, dynamic>() : null;
  }

  set srsSession(Map<String, dynamic>? v) =>
      v == null ? _remove('srsSession') : _set('srsSession', v);

  /// Đã gieo mức nhớ lần đầu cho bài 1–6 chưa.
  bool get srsSeeded => _get('srsSeeded', false);
  set srsSeeded(bool v) => _set('srsSeeded', v);

  /// Từ bài 1–6 chưa được lướt lần nào kể từ khi gieo mức. Còn từ thì chưa
  /// phát từ mới.
  List<String> get srsUnswept {
    final v = _raw['srsUnswept'];
    return v is List ? v.whereType<String>().toList() : const [];
  }

  set srsUnswept(List<String> v) =>
      v.isEmpty ? _remove('srsUnswept') : _set('srsUnswept', v);

  /// Bài 1–6 đã cho đến hạn hết một lượt (bản đầu nạp dần 25 từ/ngày).
  bool get srsSeedAll => _get('srsSeedAll', false);
  set srsSeedAll(bool v) => _set('srsSeedAll', v);

  /// Từ mới mỗi ngày trong buổi flashcard.
  int get srsNewPerDay {
    final v = _raw['srsNewPerDay'];
    return v is num ? v.toInt().clamp(0, 50) : 15;
  }

  set srsNewPerDay(int v) => _set('srsNewPerDay', v.clamp(0, 50));

  /// Tổng số từ mỗi buổi flashcard (ôn + học lại + mới).
  int get srsDailyCards {
    final v = _raw['srsDailyCards'];
    return v is num ? v.toInt().clamp(10, 300) : 150;
  }

  set srsDailyCards(int v) => _set('srsDailyCards', v.clamp(10, 300));

  /// Số câu mỗi bài dịch.
  int get translateCount {
    final v = _raw['translateCount'];
    return v is num ? v.toInt().clamp(3, 12) : 8;
  }

  set translateCount(int v) => _set('translateCount', v.clamp(3, 12));

  /// Hiện gợi ý từ trong ngoặc sau đề.
  bool get translateHints => _get('translateHints', true);
  set translateHints(bool v) => _set('translateHints', v);

  /// Tab Học ngay xáo trộn thứ tự từ (mặc định theo thứ tự bài).
  bool get dailyShuffle => _get('dailyShuffle', false);
  set dailyShuffle(bool v) => _set('dailyShuffle', v);

  /// Kết quả trong ngày [day]: wordId → đúng/sai. Sang ngày khác là trống.
  Map<String, bool> dailyResultsOn(String day) {
    if (_raw['dailyResultsDay'] != day) return const {};
    final raw = _raw['dailyResults'];
    if (raw is! Map) return const {};
    return {
      for (final e in raw.entries)
        if (e.key is String && e.value is bool)
          e.key as String: e.value as bool,
    };
  }

  void setDailyResult(String day, String wordId, bool? correct) {
    final next = {...dailyResultsOn(day)};
    if (correct == null) {
      next.remove(wordId);
    } else {
      next[wordId] = correct;
    }
    _raw['dailyResultsDay'] = day;
    _set('dailyResults', next);
  }

  void clearDailyResults(String day) {
    _raw['dailyResultsDay'] = day;
    _set('dailyResults', <String, bool>{});
  }

  void _remove(String key) {
    if (!_raw.containsKey(key)) return;
    _raw.remove(key);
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
      await kv.putAll({key: jsonEncode(_raw)});
    } on Object catch (e) {
      debugPrint('không ghi được cài đặt: $e');
    }
  }

  @override
  void dispose() {
    _pending?.cancel();
    super.dispose();
  }
}
