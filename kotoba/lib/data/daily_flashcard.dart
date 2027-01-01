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

  /// Lần đầu: bài 1–6 lên mức 1 (trừ từ đang "Cần học lại"), đến hạn hết
  /// ngay hôm nay — ôn mức 1 chính là bước lọc; trần thẻ mỗi ngày tự dời
  /// phần dư sang hôm sau. Chưa lướt xong mọi từ bài 1–6 ([SettingsStore.srsUnswept]) thì
  /// chưa phát từ mới.
  ///
  /// Bản trước nạp dần 25 từ/ngày: máy đã gieo theo kiểu đó thì kéo các từ
  /// bài 1–6 còn ở mức 1 và chưa tới hạn về hạn hôm nay. Trả các từ vừa kéo.
  List<String> ensureSeeded(DateTime now) {
    final today = dayKey(now);
    final ids = [for (final w in vocabulary.byLessons(seededLessons)) w.id];
    if (!settings.srsSeeded) {
      progress.putAll(
        seedLevels(
          ids: ids,
          progressOf: progress.of,
          today: today,
          perDay: 1 << 30,
        ),
      );
      settings
        ..srsSeeded = true
        ..srsSeedAll = true
        ..srsUnswept = ids;
      return const [];
    }
    if (settings.srsSeedAll) return const [];
    final pulled = <String, WordProgress>{};
    for (final id in ids) {
      final p = progress.of(id);
      if (!p.starred &&
          p.level == 1 &&
          p.due != null &&
          p.due!.compareTo(today) > 0) {
        pulled[id] = p.copyWith(due: today);
      }
    }
    progress.putAll(pulled);
    settings
      ..srsSeedAll = true
      ..srsUnswept = pulled.keys.toList();
    return pulled.keys.toList()..shuffle(_rng);
  }

  /// Buổi của hôm nay: lấy buổi đang lưu nếu cùng ngày, không thì xếp mới.
  SrsSession today(DateTime now) {
    final pulled = ensureSeeded(now);
    final day = dayKey(now);
    final saved = SrsSession.fromJson(settings.srsSession);
    if (saved != null && saved.day == day) {
      if (pulled.isNotEmpty) _topUp(saved, pulled);
      return saved;
    }
    final s = SrsSession(
      day: day,
      cards: buildSession(
        orderedIds: [for (final w in vocabulary.words) w.id],
        progressOf: progress.of,
        today: day,
        limits: limits,
        allowNew: settings.srsUnswept.isEmpty,
        rng: _rng,
      ),
    );
    save(s);
    return s;
  }

  /// Bù thẻ ôn [ids] vào buổi đã xếp cho đủ trần số từ mỗi ngày.
  void _topUp(SrsSession s, List<String> ids) {
    final have = {for (final c in s.cards) c.id};
    final room = limits.dailyCards - have.length;
    if (room <= 0) return;
    s.cards.addAll([
      for (final id in ids.where((id) => !have.contains(id)).take(room))
        SrsCard(id, CardKind.review),
    ]);
    save(s);
  }

  /// Hôm nay còn thẻ chưa lật (không xếp buổi mới nếu chưa có — chỉ đọc).
  bool pendingToday(DateTime now) => !today(now).done;

  void save(SrsSession s) => settings.srsSession = s.toJson();

  /// Chấm thẻ hiện tại, ghi tiến độ (lượt đầu) và lưu buổi.
  SrsCard answer(SrsSession s, {required bool remembered}) {
    final c = s.answer(remembered: remembered);
    if (c.kind != CardKind.learn && c.repeat == 0) {
      final unswept = settings.srsUnswept;
      if (unswept.contains(c.id)) {
        settings.srsUnswept = [
          for (final id in unswept)
            if (id != c.id) id,
        ];
      }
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
