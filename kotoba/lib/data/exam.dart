import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

/// Đề thi thử dạng JLPT, soạn sẵn và đóng gói ở `assets/exams.json`.
///
/// Thêm đề mới: thêm một mục vào mảng `exams` (định dạng ở `kotoba/README.md`,
/// mục "Đề thi thử"). App không sinh đề lúc chạy — đề nào cũng đã được kiểm
/// đáp án trước khi đóng gói.

/// Bốn phần của đề, đúng thứ tự trên đề thật.
enum ExamSection {
  vocab('もじ・ごい', 'Từ vựng'),
  grammar('ぶんぽう', 'Ngữ pháp'),
  reading('どっかい', 'Đọc hiểu'),
  listening('ちょうかい', 'Nghe hiểu');

  const ExamSection(this.jp, this.vi);
  final String jp;
  final String vi;
}

class ScriptLine {
  const ScriptLine(this.who, this.text);

  /// `M` nam, `F` nữ.
  final String who;
  final String text;
}

class ExamQuestion {
  const ExamQuestion({
    required this.id,
    required this.section,
    required this.mondai,
    required this.prompt,
    required this.options,
    required this.answer,
    required this.explain,
    this.passage,
    this.passageIndex,
    this.intro = '',
    this.script = const [],
    this.question = '',
  });

  /// Duy nhất trong một đề, dùng làm khoá lưu câu trả lời.
  final String id;
  final ExamSection section;
  final int mondai;
  final String prompt;
  final List<String> options;
  final String answer;
  final String explain;

  /// Đọc hiểu: đoạn văn và số thứ tự đoạn (nhiều câu chung một đoạn).
  final String? passage;
  final int? passageIndex;

  /// Nghe hiểu.
  final String intro;
  final List<ScriptLine> script;
  final String question;

  /// Toàn bộ lời đọc của câu nghe, theo thứ tự: câu dẫn, hội thoại, câu hỏi.
  String get listeningText => [
    if (intro.isNotEmpty) intro,
    for (final l in script) l.text,
    if (question.isNotEmpty) question,
  ].join('　');

  /// Thứ tự hiện lựa chọn: xáo cố định theo id, để đáp án không luôn nằm
  /// một chỗ mà mở lại vẫn y như cũ.
  List<String> get shuffledOptions {
    final idx = List<int>.generate(options.length, (i) => i);
    var s = 7;
    for (final c in '$id|$prompt'.codeUnits) {
      s = (s * 31 + c) & 0x7fffffff;
    }
    for (var i = idx.length - 1; i > 0; i--) {
      s = (s * 1103515245 + 12345) & 0x7fffffff;
      final j = (s >> 8) % (i + 1);
      final t = idx[i];
      idx[i] = idx[j];
      idx[j] = t;
    }
    return [for (final i in idx) options[i]];
  }
}

class Exam {
  const Exam({
    required this.id,
    required this.title,
    required this.level,
    required this.from,
    required this.to,
    required this.minutes,
    required this.questions,
  });

  final String id;
  final String title;

  /// `N5`, `N4`…
  final String level;

  /// Phạm vi bài Minna no Nihongo, tính cả hai đầu.
  final int from;
  final int to;
  final int minutes;
  final List<ExamQuestion> questions;

  bool covers(int lesson) => from <= lesson && lesson <= to;

  Iterable<ExamQuestion> inSection(ExamSection s) =>
      questions.where((q) => q.section == s);

  factory Exam.fromJson(Map<String, dynamic> j) {
    final qs = <ExamQuestion>[];
    List<String> opts(Map<String, dynamic> q) =>
        (q['options'] as List).map((o) => '$o'.trim()).toList();

    void simple(ExamSection s, String prefix) {
      final list = (j[s.name] as List?) ?? const [];
      for (var i = 0; i < list.length; i++) {
        final q = (list[i] as Map).cast<String, dynamic>();
        qs.add(
          ExamQuestion(
            id: '$prefix${i + 1}',
            section: s,
            mondai: (q['mondai'] as num?)?.toInt() ?? 1,
            prompt: '${q['prompt'] ?? ''}'.trim(),
            options: opts(q),
            answer: '${q['answer']}'.trim(),
            explain: '${q['explain'] ?? ''}'.trim(),
          ),
        );
      }
    }

    simple(ExamSection.vocab, 'v');
    simple(ExamSection.grammar, 'g');

    final passages = (j['reading'] as List?) ?? const [];
    var r = 0;
    for (var p = 0; p < passages.length; p++) {
      final ps = (passages[p] as Map).cast<String, dynamic>();
      for (final raw in (ps['questions'] as List? ?? const [])) {
        final q = (raw as Map).cast<String, dynamic>();
        qs.add(
          ExamQuestion(
            id: 'r${++r}',
            section: ExamSection.reading,
            mondai: 1,
            prompt: '${q['prompt'] ?? ''}'.trim(),
            options: opts(q),
            answer: '${q['answer']}'.trim(),
            explain: '${q['explain'] ?? ''}'.trim(),
            passage: '${ps['passage'] ?? ''}',
            passageIndex: p,
          ),
        );
      }
    }

    final listening = (j['listening'] as List?) ?? const [];
    for (var i = 0; i < listening.length; i++) {
      final q = (listening[i] as Map).cast<String, dynamic>();
      qs.add(
        ExamQuestion(
          id: 'l${i + 1}',
          section: ExamSection.listening,
          mondai: 1,
          prompt: '',
          options: opts(q),
          answer: '${q['answer']}'.trim(),
          explain: '${q['explain'] ?? ''}'.trim(),
          intro: '${q['intro'] ?? ''}'.trim(),
          script: [
            for (final s in (q['script'] as List? ?? const []))
              ScriptLine(
                (s as Map)['who'] == 'M' ? 'M' : 'F',
                '${s['text']}'.trim(),
              ),
          ],
          question: '${q['question'] ?? ''}'.trim(),
        ),
      );
    }

    return Exam(
      id: j['id'] as String,
      title: j['title'] as String,
      level: (j['level'] ?? 'N5') as String,
      from: (j['from'] as num).toInt(),
      to: (j['to'] as num).toInt(),
      minutes: (j['minutes'] as num?)?.toInt() ?? 30,
      questions: qs,
    );
  }
}

class ExamSet {
  const ExamSet(this.exams);

  final List<Exam> exams;

  static const assetPath = 'assets/exams.json';

  factory ExamSet.fromJson(Map<String, dynamic> j) => ExamSet([
    for (final e in (j['exams'] as List? ?? const []))
      Exam.fromJson((e as Map).cast<String, dynamic>()),
  ]);

  static Future<ExamSet>? _loading;

  /// Nạp một lần, lần sau dùng lại.
  static Future<ExamSet> load() => _loading ??= rootBundle
      .loadString(assetPath)
      .then((s) => ExamSet.fromJson(jsonDecode(s) as Map<String, dynamic>));

  List<String> get levels => {for (final e in exams) e.level}.toList()..sort();

  int get maxLesson =>
      exams.fold(0, (m, e) => e.to > m ? e.to : m);

  /// Lọc theo cấp và theo bài. Bài 2 thì ra mọi đề có phạm vi chứa bài 2.
  /// Xếp theo phạm vi: bài đầu tăng dần, rồi đề hẹp trước.
  List<Exam> filter({String? level, int? lesson}) {
    final out = exams
        .where((e) => level == null || e.level == level)
        .where((e) => lesson == null || e.covers(lesson))
        .toList();
    out.sort((a, b) {
      final f = a.from.compareTo(b.from);
      if (f != 0) return f;
      final t = a.to.compareTo(b.to);
      return t != 0 ? t : a.id.compareTo(b.id);
    });
    return out;
  }
}

/// Điểm theo thang đề thật N5: kiến thức + đọc quy về 120, nghe quy về 60.
/// Đỗ khi tổng ≥ 80, phần 1 ≥ 38, phần 2 ≥ 19.
class ExamScore {
  const ExamScore({
    required this.right,
    required this.count,
    required this.part1,
    required this.part2,
  });

  final Map<ExamSection, int> right;
  final Map<ExamSection, int> count;
  final int part1;
  final int part2;

  int get total => part1 + part2;
  bool get pass => total >= 80 && part1 >= 38 && part2 >= 19;

  factory ExamScore.of(Exam exam, Map<String, String> answers) {
    final right = <ExamSection, int>{};
    final count = <ExamSection, int>{};
    for (final q in exam.questions) {
      count[q.section] = (count[q.section] ?? 0) + 1;
      if (answers[q.id] == q.answer) {
        right[q.section] = (right[q.section] ?? 0) + 1;
      }
    }
    int r(ExamSection s) => right[s] ?? 0;
    int n(ExamSection s) => count[s] ?? 0;
    final ln = n(ExamSection.vocab) + n(ExamSection.grammar) + n(ExamSection.reading);
    final lr = r(ExamSection.vocab) + r(ExamSection.grammar) + r(ExamSection.reading);
    final listenN = n(ExamSection.listening);
    return ExamScore(
      right: right,
      count: count,
      part1: ln == 0 ? 0 : (lr / ln * 120).round(),
      part2: listenN == 0 ? 0 : (r(ExamSection.listening) / listenN * 60).round(),
    );
  }
}
