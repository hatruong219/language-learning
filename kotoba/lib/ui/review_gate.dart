import 'dart:async';

import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../data/review_schedule.dart';
import 'review_flashcard_screen.dart';

/// Tới giờ ôn thì đẩy màn lật thẻ bắt buộc lên trên mọi thứ.
///
/// Xét lại khi: dựng lần đầu, cài đặt hoặc danh sách sao đổi, app quay lại từ
/// nền, và mỗi 30 giây — để app đang mở sẵn lúc tới giờ cũng bật lên.
class ReviewGate extends StatefulWidget {
  const ReviewGate({super.key, required this.child, this.now});

  final Widget child;

  /// Giờ hiện tại, chỉ để test. Null thì lấy giờ máy.
  final DateTime Function()? now;

  /// Bấm "Để sau" thì hoãn ngần này.
  static const snooze = Duration(hours: 1);

  @override
  State<ReviewGate> createState() => _ReviewGateState();
}

class _ReviewGateState extends State<ReviewGate> with WidgetsBindingObserver {
  Timer? _tick;
  AppScope? _scope;

  /// Đang hiện màn bắt buộc — chặn đẩy lần hai. Danh sách co lại khi bấm
  /// "Đã nhớ" nhưng màn đã mở thì phải ở đó tới khi bấm "Vào app".
  bool _showing = false;

  /// Bấm "Để sau" thoát giữa chừng thì không bật lại trước giờ này. Lưu vào
  /// cài đặt (không giữ trong RAM): iPhone hay tự tắt app web, mở lại mà quên
  /// hạn hoãn thì màn ôn hiện ngay lập tức.

  DateTime _now() => (widget.now ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tick = Timer.periodic(const Duration(seconds: 30), (_) => _check());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = AppScope.of(context);
    if (identical(next, _scope)) return;
    _scope?.settings.removeListener(_check);
    _scope?.progress.removeListener(_check);
    _scope = next;
    next.settings.addListener(_check);
    next.progress.addListener(_check);
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  @override
  void dispose() {
    _tick?.cancel();
    _scope?.settings.removeListener(_check);
    _scope?.progress.removeListener(_check);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _check() {
    final scope = _scope;
    if (!mounted || _showing || scope == null) return;
    final now = _now();
    final s = scope.settings;
    final until = s.reviewSnoozedUntil;
    if (until != null && now.isBefore(until)) return;
    final starred = scope.vocabulary.byIds(scope.progress.starredIds);
    final pending = pendingToday(
      orderedStarred: [for (final w in starred) w.id],
      seenToday: s.reviewSeenOn(dayKey(now)),
    );
    final due = reviewDue(
      now: now,
      enabled: s.reviewEnabled,
      minutes: s.reviewMinutes,
      doneDay: s.reviewDoneDay,
      pendingCount: pending.length,
    );
    if (!due) return;
    _showing = true;
    Navigator.of(context, rootNavigator: true)
        .push(
          MaterialPageRoute<bool>(
            fullscreenDialog: true,
            builder: (_) =>
                ReviewFlashcardScreen(forced: true, now: widget.now),
          ),
        )
        .then((done) {
          if (done != true) {
            scope.settings.reviewSnoozedUntil = _now().add(ReviewGate.snooze);
          }
        })
        .whenComplete(() => _showing = false);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
