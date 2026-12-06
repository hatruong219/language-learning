import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'browser_safe_area_reader.dart';

/// Bù vùng an toàn (thanh Home, tai thỏ) mà Flutter web không tự báo.
///
/// Trên iPhone, app mở từ màn hình chính chiếm cả mép dưới màn hình
/// (`viewport-fit=cover`), nhưng Flutter web luôn đặt `MediaQuery.padding`
/// = 0, nên thanh tab nằm đè lên thanh vuốt Home. Widget này đọc
/// `env(safe-area-inset-*)` từ trình duyệt và đưa vào `MediaQuery` để mọi
/// `SafeArea`/`BottomNavigationBar` bên dưới tự chừa chỗ.
///
/// Lấy giá trị lớn hơn ở mỗi cạnh, nên khi Flutter tự báo được inset thì
/// cũng không bị cộng hai lần.
class BrowserSafeArea extends StatefulWidget {
  const BrowserSafeArea({
    super.key,
    required this.child,
    this.read = readBrowserSafeArea,
    this.rereadAfter = const [
      Duration(milliseconds: 300),
      Duration(seconds: 1),
      Duration(seconds: 3),
    ],
  });

  final Widget child;

  /// Đọc inset hiện tại của trình duyệt. Tách ra để test được trên VM.
  final EdgeInsets Function() read;

  /// Đọc lại sau các mốc này kể từ lúc dựng. iOS có thể báo inset = 0 lúc app
  /// vừa mở rồi mới cập nhật, mà không bắn sự kiện đổi kích thước nào — đọc
  /// đúng một lần lúc khởi tạo thì kẹt ở 0 mãi.
  final List<Duration> rereadAfter;

  @override
  State<BrowserSafeArea> createState() => _BrowserSafeAreaState();
}

class _BrowserSafeAreaState extends State<BrowserSafeArea>
    with WidgetsBindingObserver {
  late EdgeInsets _insets = widget.read();
  final List<Timer> _timers = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    for (final d in widget.rereadAfter) {
      _timers.add(Timer(d, _reread));
    }
  }

  @override
  void dispose() {
    for (final t in _timers) {
      t.cancel();
    }
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _reread() {
    if (!mounted) return;
    final next = widget.read();
    if (next != _insets) setState(() => _insets = next);
  }

  // Xoay máy / đổi cỡ cửa sổ thì inset đổi theo.
  @override
  void didChangeMetrics() => _reread();

  // Quay lại app từ nền: iOS có thể đã đổi inset trong lúc app ngủ.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _reread();
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    return MediaQuery(
      data: mq.copyWith(
        padding: _max(mq.padding, _insets),
        viewPadding: _max(mq.viewPadding, _insets),
      ),
      child: widget.child,
    );
  }

  static EdgeInsets _max(EdgeInsets a, EdgeInsets b) => EdgeInsets.fromLTRB(
    math.max(a.left, b.left),
    math.max(a.top, b.top),
    math.max(a.right, b.right),
    math.max(a.bottom, b.bottom),
  );
}
