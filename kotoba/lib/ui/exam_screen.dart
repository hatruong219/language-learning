import 'dart:async';

import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../data/exam.dart';
import '../data/exam_store.dart';
import '../data/exam_vocab.dart';
import '../data/exam_words.dart';
import '../theme.dart';
import 'lookup_sheet.dart';

/// Hướng dẫn ngắn cho từng もんだい, hiện trên đầu nhóm câu.
const _hints = {
  ExamSection.vocab: {
    1: 'Chọn cách đọc của từ trong 「」.',
    2: 'Chọn cách viết đúng của từ trong 「」.',
    3: 'Chọn từ điền vào （　）.',
    4: 'Chọn câu có nghĩa gần nhất.',
  },
  ExamSection.grammar: {
    1: 'Chọn từ điền vào （　）.',
    2: 'Sắp xếp câu, chọn cụm đứng ở vị trí ★.',
  },
  ExamSection.reading: {1: 'Đọc đoạn văn rồi trả lời.'},
  ExamSection.listening: {1: 'Bấm Nghe, rồi chọn đáp án.'},
};

/// Làm một đề thi thử: màn bắt đầu → làm bài có đồng hồ → nộp, chấm, xem lời giải.
class ExamScreen extends StatefulWidget {
  const ExamScreen({
    super.key,
    required this.exam,
    required this.store,
    this.now,
    this.words,
    this.vocab,
  });

  final Exam exam;
  final ExamStore store;

  /// Từ vựng gắn vào từng câu và kho tiến độ từ. Null thì tự nạp bản dùng chung.
  final ExamWordIndex? words;
  final ExamVocabStore? vocab;

  /// Giờ hiện tại, chỉ để test.
  final DateTime Function()? now;

  @override
  State<ExamScreen> createState() => _ExamScreenState();
}

class _ExamScreenState extends State<ExamScreen> {
  Timer? _tick;
  final _plays = <String, int>{};
  ExamWordIndex _words = ExamWordIndex.empty;
  ExamVocabStore? _vocab;

  /// Đoạn đang bôi đen lúc chữa bài.
  String _selected = '';

  DateTime _now() => (widget.now ?? DateTime.now)();
  ExamRecord get _r => widget.store.recordOf(widget.exam.id);

  @override
  void initState() {
    super.initState();
    widget.store.addListener(_onStore);
    _words = widget.words ?? ExamWordIndex.empty;
    _vocab = widget.vocab;
    if (widget.words == null) {
      ExamWords.load().then((w) {
        if (mounted) _words = w.of(widget.exam.id);
      });
    }
    if (_vocab == null) {
      ExamVocabStore.shared().then((v) {
        if (mounted) _vocab = v;
      }, onError: (_) {});
    }
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _r.inProgress) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    widget.store.removeListener(_onStore);
    widget.store.flush();
    super.dispose();
  }

  void _onStore() {
    if (mounted) setState(() {});
  }

  void _play(ExamQuestion q) {
    final scope = AppScope.of(context);
    scope.speech.speak(q.listeningText, rate: scope.settings.speechRate);
    setState(() => _plays[q.id] = (_plays[q.id] ?? 0) + 1);
  }

  Future<void> _submit() async {
    final missing = widget.exam.questions
        .where((q) => !_r.answers.containsKey(q.id))
        .length;
    if (missing > 0) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Nộp bài?'),
          content: Text('Còn $missing câu chưa làm.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Làm tiếp'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Vẫn nộp'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    if (!mounted) return;
    AppScope.of(context).speech.stopSpeaking();
    _vocab?.recordSubmit(widget.exam, Map.of(_r.answers), _words);
    widget.store.submit(widget.exam, _now());
  }

  /// Bôi đen rồi bấm Tra. Từ nằm trong đoạn tra coi như đang yếu — nhưng chỉ
  /// khi đoạn ngắn (≤ 3 từ): dịch cả đoạn văn không có nghĩa là quên mọi từ.
  void _lookup() {
    final text = _selected.trim();
    if (text.isEmpty) return;
    final ids = <String>{
      for (final w in offlineMatch(text, _words, AppScope.of(context).vocabulary)) w.id,
    };
    if (ids.isEmpty) {
      final inText = _words.wordsIn(text);
      if (inText.length <= 3) ids.addAll(inText);
    }
    _vocab?.markLookedUp(ids);
    showLookupSheet(context, text: text, index: _words);
  }

  @override
  Widget build(BuildContext context) {
    final r = _r;
    final started = r.startedAt != null || r.submitted;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Text(widget.exam.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (r.inProgress)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Center(child: _Clock(exam: widget.exam, record: r, now: _now())),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: started ? _paper(context) : _intro(context),
      ),
    );
  }

  Widget _intro(BuildContext context) {
    final c = context.c;
    final e = widget.exam;
    final r = _r;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        _Info(exam: e),
        const SizedBox(height: 16),
        Container(
          decoration: c.cardBox(),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Trước khi làm',
                style: TextStyle(fontWeight: FontWeight.w600, color: c.ink),
              ),
              const SizedBox(height: 8),
              for (final line in [
                '1. Làm như thi thật: không xem sách, không tra từ.',
                '2. Phần nghe dùng giọng đọc của máy. Thi thật chỉ nghe một lần, nên tập nghe một lần rồi chọn.',
                '3. Đồng hồ đếm ngược ${e.minutes} phút. Hết giờ vẫn làm tiếp được.',
                '4. Thoát giữa chừng thì bài làm được giữ, mở lại làm tiếp.',
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(line, style: TextStyle(fontSize: 14, color: c.inkSoft)),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SizedBox(
          height: 52,
          child: FilledButton(
            onPressed: () => widget.store.start(e.id, _now()),
            style: FilledButton.styleFrom(
              backgroundColor: c.ai,
              foregroundColor: c.onAi,
              shape: const StadiumBorder(),
            ),
            child: Text(
              r.attempts.isEmpty
                  ? 'Bắt đầu làm bài'
                  : 'Bắt đầu lần thi thứ ${r.attempts.length + 1}',
            ),
          ),
        ),
        if (r.attempts.isNotEmpty) ...[
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: _MasteredButton(store: widget.store, examId: e.id),
          ),
          const SizedBox(height: 12),
          _History(attempts: r.attempts),
        ],
      ],
    );
  }

  Widget _paper(BuildContext context) {
    final c = context.c;
    final e = widget.exam;
    final r = _r;
    final sub = r.submitted;
    final children = <Widget>[];

    if (sub) {
      final s = ExamScore.of(e, r.answers);
      children
        ..add(_ScoreCard(score: s, usedSec: r.usedSec))
        ..add(const SizedBox(height: 10))
        ..add(
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                onPressed: () => widget.store.reset(e.id),
                child: const Text('Làm lại đề này'),
              ),
              _MasteredButton(store: widget.store, examId: e.id),
            ],
          ),
        )
        ..add(const SizedBox(height: 8))
        ..add(
          Text(
            'Bôi đen chữ bất kỳ trong đề (giữ rồi kéo) để tra nghĩa, cách đọc và nghe đọc.',
            style: TextStyle(fontSize: 13, color: c.inkFaint),
          ),
        )
        ..add(const SizedBox(height: 12))
        ..add(_History(attempts: r.attempts));
    } else {
      children.add(
        Text(
          'Đã làm ${r.answers.length}/${e.questions.length} câu',
          style: TextStyle(fontSize: 13, color: c.inkFaint),
        ),
      );
    }

    var n = 0;
    for (final s in ExamSection.values) {
      final qs = e.inSection(s).toList();
      if (qs.isEmpty) continue;
      children.add(
        Padding(
          padding: const EdgeInsets.only(top: 24, bottom: 4),
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: s.jp,
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    color: c.ink,
                  ),
                ),
                TextSpan(
                  text: '  ${s.vi}',
                  style: TextStyle(fontSize: 14, color: c.inkFaint),
                ),
              ],
            ),
          ),
        ),
      );
      int? lastMondai;
      int? lastPassage;
      for (final q in qs) {
        n++;
        if (s == ExamSection.vocab || s == ExamSection.grammar) {
          if (q.mondai != lastMondai) {
            lastMondai = q.mondai;
            children.add(_mondai(c, 'もんだい${q.mondai}', _hints[s]?[q.mondai]));
          }
        } else if (s == ExamSection.reading) {
          if (q.passageIndex != lastPassage) {
            lastPassage = q.passageIndex;
            children
              ..add(_mondai(c, null, _hints[s]?[1]))
              ..add(
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: c.sunken,
                    borderRadius: BorderRadius.circular(Radii.control),
                    border: Border.all(color: c.line),
                  ),
                  child: Text(
                    q.passage ?? '',
                    style: TextStyle(fontSize: 17, height: 1.7, color: c.ink),
                  ),
                ),
              );
          }
        } else if (q == qs.first) {
          children.add(_mondai(c, null, _hints[s]?[1]));
        }
        children.add(_question(c, n, q, sub));
      }
    }

    if (!sub) {
      children.add(
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: SizedBox(
            height: 52,
            child: FilledButton(
              onPressed: _submit,
              style: FilledButton.styleFrom(
                backgroundColor: c.ai,
                foregroundColor: c.onAi,
                shape: const StadiumBorder(),
              ),
              child: const Text('Nộp bài'),
            ),
          ),
        ),
      );
    }

    final list = ListView(
      padding: EdgeInsets.fromLTRB(16, 4, 16, sub && _selected.isNotEmpty ? 90 : 24),
      children: children,
    );
    if (!sub) return list; // đang thi: không cho tra
    return Stack(
      children: [
        SelectionArea(
          onSelectionChanged: (content) {
            final t = content?.plainText.trim() ?? '';
            if (t != _selected) setState(() => _selected = t);
          },
          child: list,
        ),
        if (_selected.isNotEmpty)
          Positioned(
            left: 16,
            right: 16,
            bottom: 16,
            child: _LookupBar(text: _selected, onTap: _lookup),
          ),
      ],
    );
  }

  Widget _mondai(Palette c, String? label, String? hint) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 8),
    child: Text.rich(
      TextSpan(
        children: [
          if (label != null)
            TextSpan(
              text: '$label  ',
              style: TextStyle(fontWeight: FontWeight.w600, color: c.ink),
            ),
          if (hint != null) TextSpan(text: hint),
        ],
      ),
      style: TextStyle(fontSize: 13.5, color: c.inkSoft),
    ),
  );

  Widget _question(Palette c, int n, ExamQuestion q, bool sub) {
    final picked = _r.answers[q.id];
    final listening = q.section == ExamSection.listening;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$n.  ',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.ink),
              ),
              Expanded(
                child: listening
                    ? Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 10,
                        children: [
                          FilledButton.tonalIcon(
                            onPressed: () => _play(q),
                            style: FilledButton.styleFrom(
                              backgroundColor: c.aiWash,
                              foregroundColor: c.ai,
                              shape: const StadiumBorder(),
                              visualDensity: VisualDensity.compact,
                            ),
                            icon: const Icon(Icons.play_arrow_rounded),
                            label: const Text('Nghe'),
                          ),
                          if ((_plays[q.id] ?? 0) > 0)
                            Text(
                              'Đã nghe ${_plays[q.id]} lần',
                              style: TextStyle(fontSize: 12.5, color: c.inkFaint),
                            ),
                        ],
                      )
                    : Text(
                        q.prompt,
                        style: TextStyle(fontSize: 17, height: 1.5, color: c.ink),
                      ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final (i, o) in q.shuffledOptions.indexed)
            _OptionTile(
              label: '${i + 1}. $o',
              state: sub
                  ? (o == q.answer
                        ? _Opt.right
                        : o == picked
                        ? _Opt.wrong
                        : _Opt.idle)
                  : (o == picked ? _Opt.picked : _Opt.idle),
              onTap: sub ? null : () => widget.store.answer(widget.exam.id, q.id, o),
            ),
          if (sub) ...[
            const SizedBox(height: 4),
            Text(
              '${picked == null ? 'Chưa làm. ' : ''}${q.explain}',
              style: TextStyle(fontSize: 13.5, height: 1.45, color: c.inkSoft),
            ),
            if (listening)
              Container(
                margin: const EdgeInsets.only(top: 6),
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                decoration: BoxDecoration(
                  color: c.aiWash,
                  borderRadius: BorderRadius.circular(Radii.control),
                ),
                child: Text(
                  [
                    if (q.intro.isNotEmpty) q.intro,
                    for (final l in q.script)
                      '${l.who == 'M' ? 'おとこ' : 'おんな'}：${l.text}',
                    if (q.question.isNotEmpty) q.question,
                  ].join('\n'),
                  style: TextStyle(fontSize: 15, height: 1.5, color: c.ink),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _LookupBar extends StatelessWidget {
  const _LookupBar({required this.text, required this.onTap});

  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final short = text.length > 18 ? '${text.substring(0, 18)}…' : text;
    return Material(
      color: c.ai,
      elevation: 4,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          child: Row(
            children: [
              Icon(Icons.search_rounded, color: c.onAi),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Tra 「$short」',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: c.onAi),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Đánh dấu đề đã thuộc ("Mastered") để cất khỏi danh sách mặc định.
class _MasteredButton extends StatelessWidget {
  const _MasteredButton({required this.store, required this.examId});

  final ExamStore store;
  final String examId;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final on = store.isMastered(examId);
    return on
        ? FilledButton.tonalIcon(
            onPressed: () => store.setMastered(examId, false),
            style: FilledButton.styleFrom(
              backgroundColor: c.matchaWash,
              foregroundColor: c.matcha,
            ),
            icon: const Icon(Icons.check_circle_rounded, size: 18),
            label: const Text('Mastered · Unmark'),
          )
        : OutlinedButton.icon(
            onPressed: () => store.setMastered(examId, true),
            icon: const Icon(Icons.verified_outlined, size: 18),
            label: const Text('Mark as Mastered'),
          );
  }
}

enum _Opt { idle, picked, right, wrong }

class _OptionTile extends StatelessWidget {
  const _OptionTile({required this.label, required this.state, this.onTap});

  final String label;
  final _Opt state;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final (bg, border, fg) = switch (state) {
      _Opt.idle => (c.card, c.line, c.ink),
      _Opt.picked => (c.aiWash, c.ai, c.ai),
      _Opt.right => (c.matchaWash, c.matcha, c.matcha),
      _Opt.wrong => (c.shuWash, c.shu, c.shu),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.control),
          side: BorderSide(color: border, width: state == _Opt.idle ? 1 : 1.5),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.control),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 16,
                height: 1.4,
                color: fg,
                fontWeight: state == _Opt.idle ? FontWeight.w400 : FontWeight.w600,
                decoration: state == _Opt.wrong ? TextDecoration.lineThrough : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Clock extends StatelessWidget {
  const _Clock({required this.exam, required this.record, required this.now});

  final Exam exam;
  final ExamRecord record;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final elapsed = ((now.millisecondsSinceEpoch - record.startedAt!) / 1000).floor();
    final left = exam.minutes * 60 - elapsed;
    final a = left.abs();
    final mm = '${a ~/ 60}:${(a % 60).toString().padLeft(2, '0')}';
    return Text(
      left >= 0 ? mm : 'Hết giờ +$mm',
      style: TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w700,
        color: left < 60 ? c.shu : c.ai,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

class _Info extends StatelessWidget {
  const _Info({required this.exam});

  final Exam exam;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Text(
      '${exam.level} · Bài ${exam.from}–${exam.to} · '
      '${exam.questions.length} câu · ${exam.minutes} phút',
      style: TextStyle(fontSize: 14, color: c.inkSoft),
    );
  }
}

class _ScoreCard extends StatelessWidget {
  const _ScoreCard({required this.score, required this.usedSec});

  final ExamScore score;
  final int usedSec;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final s = score;
    final tone = s.pass ? c.matcha : c.shu;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(Radii.card),
        border: Border.all(color: tone, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '${s.total}',
                  style: TextStyle(fontSize: 40, fontWeight: FontWeight.w700, color: c.ink),
                ),
                TextSpan(
                  text: ' /180',
                  style: TextStyle(fontSize: 17, color: c.inkFaint),
                ),
              ],
            ),
          ),
          Text(
            s.pass ? 'Đạt mức đỗ (quy đổi tham khảo)' : 'Chưa đạt mức đỗ (quy đổi tham khảo)',
            style: TextStyle(fontWeight: FontWeight.w600, color: tone),
          ),
          const SizedBox(height: 6),
          Text(
            'Kiến thức + đọc: ${s.part1}/120 (cần ≥ 38) · Nghe: ${s.part2}/60 (cần ≥ 19) · Tổng cần ≥ 80',
            style: TextStyle(fontSize: 13, color: c.inkSoft),
          ),
          const SizedBox(height: 4),
          Text(
            [
              for (final sec in ExamSection.values)
                if ((s.count[sec] ?? 0) > 0)
                  '${sec.vi} ${s.right[sec] ?? 0}/${s.count[sec]}',
              if (usedSec > 0) 'Thời gian ${(usedSec / 60).round()} phút',
            ].join(' · '),
            style: TextStyle(fontSize: 13, color: c.inkSoft),
          ),
        ],
      ),
    );
  }
}

class _History extends StatelessWidget {
  const _History({required this.attempts});

  final List<ExamAttempt> attempts;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    if (attempts.isEmpty) return const SizedBox.shrink();
    final best = attempts.map((a) => a.total).reduce((a, b) => a > b ? a : b);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Lịch sử thi (${attempts.length} lần)',
          style: TextStyle(fontWeight: FontWeight.w600, color: c.ink),
        ),
        const SizedBox(height: 6),
        for (final (i, a) in attempts.indexed.toList().reversed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Text(
              'Lần ${i + 1} · ${a.at} · ${a.total}/180'
              '${a.total == best && attempts.length > 1 ? ' ★' : ''}'
              ' · ${a.pass ? 'Đạt' : 'Chưa đạt'}',
              style: TextStyle(fontSize: 13.5, color: c.inkSoft),
            ),
          ),
      ],
    );
  }
}
