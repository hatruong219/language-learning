import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../data/review_schedule.dart';
import '../data/vocabulary.dart';
import '../theme.dart';
import 'motion.dart';

/// Lật thẻ ôn danh sách "Cần học lại".
///
/// Mặt trước là nghĩa tiếng Việt, chạm để lật ra chữ Nhật. Lật xong mới chọn
/// được "Đã nhớ" (gỡ khỏi danh sách) hay "Chưa nhớ" (giữ lại cho hôm sau). Mỗi
/// thẻ chỉ lật một lượt.
///
/// [forced]: buổi ôn bắt buộc theo lịch — không có nút đóng, không vuốt lùi
/// được, và chỉ lật những thẻ hôm nay chưa lật (mở lại giữa chừng thì làm
/// tiếp). Mở tay từ Trang chủ thì lật cả danh sách và đóng lúc nào cũng được.
class ReviewFlashcardScreen extends StatefulWidget {
  const ReviewFlashcardScreen({super.key, this.forced = false, this.now});

  final bool forced;

  /// Giờ hiện tại, chỉ để test ghim ngày. Null thì lấy giờ máy.
  final DateTime Function()? now;

  @override
  State<ReviewFlashcardScreen> createState() => _ReviewFlashcardScreenState();
}

class _ReviewFlashcardScreenState extends State<ReviewFlashcardScreen> {
  /// Hàng đợi chốt một lần lúc mở: bấm "Đã nhớ" làm danh sách sao co lại,
  /// nhưng buổi ôn đang chạy thì không được xô lệch.
  List<Word>? _queue;
  int _index = 0;
  bool _flipped = false;
  int _remembered = 0;
  int _notYet = 0;

  DateTime _now() => (widget.now ?? DateTime.now)();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_queue != null) return;
    final scope = AppScope.of(context);
    final starred = scope.vocabulary.byIds(scope.progress.starredIds);
    if (!widget.forced) {
      _queue = starred;
      return;
    }
    final day = dayKey(_now());
    final pending = pendingToday(
      orderedStarred: [for (final w in starred) w.id],
      seenToday: scope.settings.reviewSeenOn(day),
    ).toSet();
    _queue = [
      for (final w in starred)
        if (pending.contains(w.id)) w,
    ];
  }

  Word? get _current {
    final q = _queue!;
    return _index < q.length ? q[_index] : null;
  }

  void _flip() {
    final w = _current;
    if (w == null) return;
    setState(() => _flipped = !_flipped);
    final scope = AppScope.of(context);
    if (_flipped && scope.settings.autoSpeakAnswer) _speak(w);
  }

  void _speak(Word w) {
    final scope = AppScope.of(context);
    scope.speech.speak(w.reading, rate: scope.settings.speechRate);
  }

  void _answer({required bool remembered}) {
    final w = _current;
    if (w == null) return;
    final scope = AppScope.of(context);
    scope.settings.markReviewSeen(dayKey(_now()), w.id);
    if (remembered) scope.progress.setStarred(w.id, false);
    setState(() {
      remembered ? _remembered++ : _notYet++;
      _index++;
      _flipped = false;
    });
  }

  void _finish() {
    AppScope.of(context).settings.reviewDoneDay = dayKey(_now());
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final total = _queue!.length;
    final w = _current;

    return PopScope(
      canPop: !widget.forced,
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 20,
          automaticallyImplyLeading: !widget.forced,
          title: Text(widget.forced ? 'Giờ ôn bài' : 'Lật thẻ cần học lại'),
        ),
        body: SafeArea(
          top: false,
          child: w == null
              ? _Done(
                  remembered: _remembered,
                  notYet: _notYet,
                  forced: widget.forced,
                  onFinish: _finish,
                )
              : Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Text(
                            'Thẻ ${_index + 1}/$total',
                            style: TextStyle(fontSize: 13, color: c.inkSoft),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Đã nhớ $_remembered · Chưa nhớ $_notYet',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.right,
                              style: TextStyle(fontSize: 13, color: c.inkFaint),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: total == 0 ? 1 : _index / total,
                          minHeight: 6,
                          color: c.ai,
                          backgroundColor: c.sunken,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Expanded(
                        // Thẻ rộng hết bề ngang, cao tối đa 440 rồi canh giữa:
                        // để AnimatedSwitcher tự co thì thẻ chỉ rộng bằng chữ
                        // và thành một dải dọc hẹp (lỗi đã gặp trên iPhone).
                        child: Center(
                          child: ConstrainedBox(
                            key: const ValueKey('review-card'),
                            constraints: const BoxConstraints(
                              maxWidth: 520,
                              maxHeight: 440,
                            ),
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: _flip,
                              child: AnimatedSwitcher(
                                duration: Motion.of(context, Motion.quick),
                                switchInCurve: Motion.ease,
                                layoutBuilder: (current, previous) => Stack(
                                  fit: StackFit.expand,
                                  children: [...previous, ?current],
                                ),
                                child: _flipped
                                    ? _Back(
                                        key: ValueKey('back-${w.id}'),
                                        word: w,
                                        onSpeak: () => _speak(w),
                                      )
                                    : _Front(
                                        key: ValueKey('front-${w.id}'),
                                        word: w,
                                      ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        height: 52,
                        child: _flipped
                            ? Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton(
                                      onPressed: () =>
                                          _answer(remembered: false),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: c.shu,
                                        side: BorderSide(color: c.shu),
                                        shape: const StadiumBorder(),
                                      ),
                                      child: const Text('Chưa nhớ'),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: FilledButton(
                                      onPressed: () =>
                                          _answer(remembered: true),
                                      style: FilledButton.styleFrom(
                                        backgroundColor: c.matcha,
                                        foregroundColor: c.onAi,
                                        shape: const StadiumBorder(),
                                      ),
                                      child: const Text('Đã nhớ'),
                                    ),
                                  ),
                                ],
                              )
                            : FilledButton(
                                onPressed: _flip,
                                style: FilledButton.styleFrom(
                                  backgroundColor: c.ai,
                                  foregroundColor: c.onAi,
                                  shape: const StadiumBorder(),
                                ),
                                child: const Text('Lật thẻ'),
                              ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

class _Front extends StatelessWidget {
  const _Front({super.key, required this.word});

  final Word word;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      decoration: c.cardBox(),
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            word.meaning,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 24,
              height: 1.3,
              fontWeight: FontWeight.w600,
              color: c.ink,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            [
              if (word.posVi.isNotEmpty) word.posVi,
              'Bài ${word.lesson}',
            ].join(' · '),
            style: TextStyle(fontSize: 13, color: c.inkFaint),
          ),
          const SizedBox(height: 28),
          Text(
            'Chạm để lật thẻ',
            style: TextStyle(fontSize: 13, color: c.inkFaint),
          ),
        ],
      ),
    );
  }
}

class _Back extends StatelessWidget {
  const _Back({super.key, required this.word, required this.onSpeak});

  final Word word;
  final VoidCallback onSpeak;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final kanji = word.kanji;
    return Container(
      decoration: c.cardBox(),
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (kanji != null && kanji.isNotEmpty && kanji != word.reading) ...[
            Text(
              kanji,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 22, color: c.inkSoft),
            ),
            const SizedBox(height: 6),
          ],
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              word.reading,
              maxLines: 1,
              style: TextStyle(
                fontSize: 36,
                fontWeight: FontWeight.w600,
                color: c.ink,
              ),
            ),
          ),
          if (word.romaji.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              word.romaji,
              style: TextStyle(fontSize: 15, color: c.inkFaint),
            ),
          ],
          const SizedBox(height: 16),
          Text(
            word.meaning,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 15, height: 1.3, color: c.inkSoft),
          ),
          const SizedBox(height: 20),
          IconButton.filledTonal(
            onPressed: onSpeak,
            tooltip: 'Nghe',
            icon: const Icon(Icons.volume_up_rounded),
          ),
        ],
      ),
    );
  }
}

class _Done extends StatelessWidget {
  const _Done({
    required this.remembered,
    required this.notYet,
    required this.forced,
    required this.onFinish,
  });

  final int remembered, notYet;
  final bool forced;
  final VoidCallback onFinish;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final total = remembered + notYet;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(Icons.check_circle_rounded, size: 56, color: c.matcha),
          const SizedBox(height: 16),
          Text(
            total == 0 ? 'Không có thẻ nào cần ôn' : 'Đã lật hết $total thẻ',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w600,
              color: c.ink,
            ),
          ),
          const SizedBox(height: 8),
          if (total > 0)
            Text(
              'Đã nhớ $remembered · Còn lại $notYet từ cho lần ôn sau',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: c.inkSoft),
            ),
          const SizedBox(height: 28),
          SizedBox(
            height: 52,
            child: FilledButton(
              onPressed: onFinish,
              style: FilledButton.styleFrom(
                backgroundColor: c.ai,
                foregroundColor: c.onAi,
                shape: const StadiumBorder(),
              ),
              child: Text(forced ? 'Vào app' : 'Xong'),
            ),
          ),
        ],
      ),
    );
  }
}
