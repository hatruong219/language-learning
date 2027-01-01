import 'dart:math';

import 'progress_store.dart';
import 'review_schedule.dart' show dayKey;
import 'settings_store.dart';
import 'srs.dart';
import 'vocabulary.dart';

/// Các bài coi như đã học lúc bật flashcard lặp lại ngắt quãng lần đầu.
const seededLessons = {1, 2, 3, 4, 5, 6};

/// Nối [SrsSession] với kho lưu: gieo mức nhớ lần đầu, lấy/xếp buổi hôm nay,
/// chấm thẻ và lưu lại sau mỗi lượt.
class DailyFlashcard {
  DailyFlashcard({
    required this.settings,
    required this.progress,
    required this.vocabulary,
    Random? rng,
  }) : _rng = rng ?? Random();

  final SettingsStore settings;
  final ProgressStore progress;
  final Vocabulary vocabulary;
  final Random _rng;

  SrsLimits get limits => SrsLimits(
    dailyCards: settings.srsDailyCards,
    newPerDay: settings.srsNewPerDay,
  );

  /// Lần đầu: bài 1–6 lên mức 1 (trừ từ đang "Cần học lại"), nạp dần 25 từ/ngày.
  void ensureSeeded(DateTime now) {
    if (settings.srsSeeded) return;
    progress.putAll(
      seedLevels(
        ids: [for (final w in vocabulary.byLessons(seededLessons)) w.id],
        progressOf: progress.of,
        today: dayKey(now),
        rng: _rng,
      ),
    );
    settings.srsSeeded = true;
  }

  /// Buổi của hôm nay: lấy buổi đang lưu nếu cùng ngày, không thì xếp mới.
  SrsSession today(DateTime now) {
    ensureSeeded(now);
    final day = dayKey(now);
    final saved = SrsSession.fromJson(settings.srsSession);
    if (saved != null && saved.day == day) return saved;
    final s = SrsSession(
      day: day,
      cards: buildSession(
        orderedIds: [for (final w in vocabulary.words) w.id],
        progressOf: progress.of,
        today: day,
        limits: limits,
        rng: _rng,
      ),
    );
    save(s);
    return s;
  }

  /// Hôm nay còn thẻ chưa lật (không xếp buổi mới nếu chưa có — chỉ đọc).
  bool pendingToday(DateTime now) => !today(now).done;

  void save(SrsSession s) => settings.srsSession = s.toJson();

  /// Chấm thẻ hiện tại, ghi tiến độ (lượt đầu) và lưu buổi.
  SrsCard answer(SrsSession s, {required bool remembered}) {
    final c = s.answer(remembered: remembered);
    if (c.kind != CardKind.learn && c.repeat == 0) {
      progress.applySrs(
        c.id,
        c.kind,
        remembered: remembered,
        today: s.day,
        rng: _rng,
      );
    }
    save(s);
    return c;
  }

  /// Học thêm [count] từ mới vào cuối buổi hôm nay. Trả số từ thêm được.
  int addNew(SrsSession s, {int count = clusterSize}) {
    final ids = newWords(
      orderedIds: [for (final w in vocabulary.words) w.id],
      progressOf: progress.of,
      count: count,
      exclude: {for (final c in s.cards) c.id},
      rng: _rng,
    );
    s.cards.addAll(newCards(ids, _rng));
    save(s);
    return ids.length;
  }
}
