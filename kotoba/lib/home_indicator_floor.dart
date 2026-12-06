import 'dart:math' as math;

/// Chiều cao thanh vuốt Home (pt) mà iOS chừa ở mép dưới.
///
/// Chỉ áp cho app chạy từ màn hình chính trên iPhone dạng Face ID (cạnh dài
/// màn hình ≥ 812pt; SE/8/8 Plus là 667/736 và không có thanh vuốt). Dọc 34,
/// ngang 21: số Apple dùng cho mọi đời iPhone X trở đi.
double homeIndicatorFloor({
  required bool standalone,
  required double screenWidth,
  required double screenHeight,
  required bool portrait,
}) {
  if (!standalone) return 0;
  final longSide = math.max(screenWidth, screenHeight);
  final shortSide = math.min(screenWidth, screenHeight);
  // iPad cũng có standalone nhưng cạnh ngắn ≥ 744 — bỏ qua.
  if (longSide < 812 || shortSide >= 600) return 0;
  return portrait ? 34 : 21;
}
