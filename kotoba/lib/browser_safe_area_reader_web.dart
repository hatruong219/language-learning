import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:web/web.dart' as web;

import 'home_indicator_floor.dart';

/// Đọc `env(safe-area-inset-*)` qua thẻ dò `#kotoba-safe-area` trong
/// `web/index.html` (thẻ đó lấy padding = inset). Không thấy thẻ thì trả 0.
///
/// Có sàn dự phòng cho iPhone có thanh vuốt Home khi app mở từ màn hình chính:
/// thực tế trên máy thật thẻ dò vẫn trả 0 ở mép dưới (thanh tab chạm đáy), nên
/// không thể chỉ tin vào env().
EdgeInsets readBrowserSafeArea() {
  final probe = web.document.getElementById('kotoba-safe-area');
  var read = EdgeInsets.zero;
  if (probe != null) {
    final s = web.window.getComputedStyle(probe);
    double px(String v) => double.tryParse(v.replaceAll('px', '').trim()) ?? 0;
    read = EdgeInsets.fromLTRB(
      px(s.paddingLeft),
      px(s.paddingTop),
      px(s.paddingRight),
      px(s.paddingBottom),
    );
  }
  final floor = homeIndicatorFloor(
    standalone: _isIosStandalone(),
    screenWidth: web.window.screen.width.toDouble(),
    screenHeight: web.window.screen.height.toDouble(),
    portrait: web.window.innerHeight >= web.window.innerWidth,
  );
  return EdgeInsets.fromLTRB(
    read.left,
    read.top,
    read.right,
    math.max(read.bottom, floor),
  );
}

/// iOS đặt `navigator.standalone = true` khi web chạy như app từ màn hình chính.
bool _isIosStandalone() {
  final v = (web.window.navigator as JSObject).getProperty('standalone'.toJS);
  return v.isA<JSBoolean>() && (v as JSBoolean).toDart;
}
