/// Lịch ôn bắt buộc danh sách "Cần học lại".
///
/// Mỗi ngày, từ giờ đã hẹn trở đi, mở app là phải lật hết thẻ trong danh sách
/// rồi mới vào được app. Mỗi thẻ lật đúng MỘT lượt mỗi ngày: "Đã nhớ" thì gỡ
/// khỏi danh sách, "Chưa nhớ" thì giữ lại cho hôm sau.
///
/// Thuần logic, không đụng giờ hệ thống — bên ngoài truyền `now` vào để test.
library;

/// Khoá ngày theo giờ máy, dạng `2026-12-06`.
String dayKey(DateTime t) =>
    '${t.year.toString().padLeft(4, '0')}-'
    '${t.month.toString().padLeft(2, '0')}-'
    '${t.day.toString().padLeft(2, '0')}';

/// `21:00` từ số phút tính từ nửa đêm.
String formatMinutes(int minutes) =>
    '${(minutes ~/ 60).toString().padLeft(2, '0')}:'
    '${(minutes % 60).toString().padLeft(2, '0')}';

/// Từ còn phải lật hôm nay: đang đánh dấu, trừ những thẻ hôm nay đã lật.
///
/// [orderedStarred] giữ thứ tự sẵn có (thứ tự giáo trình) để buổi ôn không
/// nhảy lung tung khi mở lại giữa chừng.
List<String> pendingToday({
  required List<String> orderedStarred,
  required Set<String> seenToday,
}) => [
  for (final id in orderedStarred)
    if (!seenToday.contains(id)) id,
];

/// Đã tới giờ ôn mà hôm nay chưa ôn xong.
bool reviewDue({
  required DateTime now,
  required bool enabled,
  required int minutes,
  required String? doneDay,
  required int pendingCount,
}) {
  if (!enabled || pendingCount == 0) return false;
  if (doneDay == dayKey(now)) return false;
  return now.hour * 60 + now.minute >= minutes;
}
