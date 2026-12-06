/// Thành tích của một từ. Tách riêng khỏi kho lưu để đọc và test độc lập.
class WordProgress {
  const WordProgress({
    this.correct = 0,
    this.wrong = 0,
    this.starred = false,
    this.recallNeed = 0,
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

  bool get isEmpty =>
      correct == 0 && wrong == 0 && !starred && recallNeed == 0;

  WordProgress copyWith({
    int? correct,
    int? wrong,
    bool? starred,
    int? recallNeed,
  }) => WordProgress(
    correct: correct ?? this.correct,
    wrong: wrong ?? this.wrong,
    starred: starred ?? this.starred,
    recallNeed: recallNeed ?? this.recallNeed,
  );

  Map<String, dynamic> toJson() => {
    if (correct != 0) 'c': correct,
    if (wrong != 0) 'w': wrong,
    if (starred) 's': 1,
    if (recallNeed != 0) 'n': recallNeed,
  };

  factory WordProgress.fromJson(Map<String, dynamic> j) => WordProgress(
    correct: (j['c'] ?? 0) as int,
    wrong: (j['w'] ?? 0) as int,
    starred: (j['s'] ?? 0) == 1,
    recallNeed: (j['n'] ?? 0) as int,
  );
}
