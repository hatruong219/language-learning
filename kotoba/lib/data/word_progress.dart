/// Thành tích của một từ. Tách riêng khỏi kho lưu để đọc và test độc lập.
class WordProgress {
  const WordProgress({
    this.correct = 0,
    this.wrong = 0,
    this.starred = false,
    this.recallNeed = 0,
    this.level = 0,
    this.due,
    this.lapses = 0,
  });

  final int correct;
  final int wrong;

  /// Anh tự bấm sao, hoặc buổi lật thẻ giữ lại. App chỉ tự gỡ khi lật thẻ
  /// "Đã nhớ" đủ số lần ([recallNeed] về 0).
  final bool starred;

  /// Còn phải bấm "Đã nhớ" bao nhiêu lần nữa mới gỡ khỏi "Cần học lại".
  /// 0: một lần "Đã nhớ" là gỡ. Bấm "Chưa nhớ" thì đặt lại [recallTarget].
  final int recallNeed;

  /// Từ đã một lần "Chưa nhớ" phải nhớ được ngần này lần (mỗi ngày tối đa
  /// một lần, nên là ngần này ngày) mới được gỡ.
  static const recallTarget = 3;

  /// Mức nhớ lặp lại ngắt quãng: 0 = chưa học, 1–7 = ôn lại sau
  /// [intervals] ngày. Mức 7 vẫn ôn lại (mỗi 120 ngày), không bao giờ bỏ.
  final int level;

  /// Ngày đến hạn ôn, dạng `2027-01-01`. Null khi chưa học.
  final String? due;

  /// Số lần quên một từ đã học (để lọc "từ hay quên").
  final int lapses;

  static const maxLevel = 7;

  /// Khoảng cách ôn theo mức (ngày); chỉ số 0 không dùng.
  static const intervals = [0, 1, 3, 7, 14, 30, 60, 120];

  bool get isEmpty =>
      correct == 0 &&
      wrong == 0 &&
      !starred &&
      recallNeed == 0 &&
      level == 0 &&
      due == null &&
      lapses == 0;

  WordProgress copyWith({
    int? correct,
    int? wrong,
    bool? starred,
    int? recallNeed,
    int? level,
    String? due,
    int? lapses,
  }) => WordProgress(
    correct: correct ?? this.correct,
    wrong: wrong ?? this.wrong,
    starred: starred ?? this.starred,
    recallNeed: recallNeed ?? this.recallNeed,
    level: level ?? this.level,
    due: due ?? this.due,
    lapses: lapses ?? this.lapses,
  );

  Map<String, dynamic> toJson() => {
    if (correct != 0) 'c': correct,
    if (wrong != 0) 'w': wrong,
    if (starred) 's': 1,
    if (recallNeed != 0) 'n': recallNeed,
    if (level != 0) 'l': level,
    if (due != null) 'd': due,
    if (lapses != 0) 'x': lapses,
  };

  factory WordProgress.fromJson(Map<String, dynamic> j) => WordProgress(
    correct: (j['c'] ?? 0) as int,
    wrong: (j['w'] ?? 0) as int,
    starred: (j['s'] ?? 0) == 1,
    recallNeed: (j['n'] ?? 0) as int,
    level: ((j['l'] ?? 0) as int).clamp(0, maxLevel),
    due: j['d'] as String?,
    lapses: (j['x'] ?? 0) as int,
  );
}
