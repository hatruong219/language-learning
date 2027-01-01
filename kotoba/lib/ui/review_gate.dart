import 'dart:async';

import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../data/daily_flashcard.dart';
import '../data/review_schedule.dart';
import 'review_flashcard_screen.dart';

/// Hôm nay chưa học xong flashcard thì mở app là bật lên.
///
/// Một ngày tính từ 0h tới 24h. Bấm X (chưa xong) thì thôi trong lần mở app
/// này; lần vào app sau bật lại và học tiếp đúng chỗ đã dừng (buổi lưu trong
/// cài đặt). Học hết một vòng thì không tự bật nữa tới hôm sau.
///
/// "Vào app lần sau" = mở lại app, hoặc quay lại sau khi để app dưới nền từ
/// [resumeGap] trở lên (iPhone hay giữ app web dưới nền thay vì tắt hẳn).
class ReviewGate extends StatefulWidget {
  const ReviewGate({super.key, required this.child, this.now});

  final Widget child;

  /// Giờ hiện tại, chỉ để test. Null thì lấy giờ máy.
  final DateTime Function()? now;

  /// Để app dưới nền từ ngần này trở lên rồi quay lại thì tính là vào app mới.
  static const resumeGap = Duration(minutes: 10);

  @override
  State<ReviewGate> createState() => _ReviewGateState();
}

class _ReviewGateState extends State<ReviewGate> with WidgetsBindingObserver {
  Timer? _tick;
  AppScope? _scope;

  /// Đang hiện flashcard — chặn đẩy lần hai.
  bool _showing = false;

  /// Ngày đã bấm X trong lần vào app này (không bật lại tới lần vào sau).
  String? _dismissedDay;

  DateTime? _backgroundSince;

  DateTime _now() => (widget.now ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Để app mở qua nửa đêm thì buổi mới vẫn bật lên.
    _tick = Timer.periodic(const Duration(seconds: 30), (_) => _check());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = AppScope.of(context);
    if (identical(next, _scope)) return;
    _scope = next;
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        final since = _backgroundSince;
        _backgroundSince = null;
        if (since != null && _now().difference(since) >= ReviewGate.resumeGap) {
          _dismissedDay = null;
        }
        _check();
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        _backgroundSince ??= _now();
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _check() {
    final scope = _scope;
    if (!mounted || _showing || scope == null) return;
    if (!scope.settings.reviewEnabled) return;
    final now = _now();
    final day = dayKey(now);
    if (_dismissedDay == day) return;
    final fc = DailyFlashcard(
      settings: scope.settings,
      progress: scope.progress,
      vocabulary: scope.vocabulary,
    );
    if (!fc.pendingToday(now)) return;
    _showing = true;
    Navigator.of(context, rootNavigator: true)
        .push(
          MaterialPageRoute<bool>(
            fullscreenDialog: true,
            builder: (_) => ReviewFlashcardScreen(now: widget.now),
          ),
        )
        .then((done) {
          if (done != true) _dismissedDay = day;
        })
        .whenComplete(() => _showing = false);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
