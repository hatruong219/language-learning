import 'package:flutter/material.dart';

import '../theme.dart';
import 'daily_plan_screen.dart';
import 'daily_study_screen.dart';
import 'exam_list.dart';
import 'quiz_screen.dart';

/// Tab Từ vựng: Học ngay · Lịch tuần · Luyện tập · Thi thử.
///
/// Luyện tập (trước là tab riêng ở thanh dưới) gộp vào đây vì cùng là ôn từ;
/// Thi thử vốn nằm trong Luyện tập nên đi theo.
class DailyTabs extends StatefulWidget {
  const DailyTabs({super.key});

  static const int tabStudy = 0;
  static const int tabPlan = 1;
  static const int tabPractice = 2;
  static const int tabExam = 3;

  /// Khoá để chỗ khác (màn trống của Trang chủ) nhảy thẳng vào một tab con.
  static final GlobalKey<DailyTabsState> globalKey =
      GlobalKey<DailyTabsState>();

  static void select(int index) => globalKey.currentState?.select(index);

  @override
  State<DailyTabs> createState() => DailyTabsState();
}

class DailyTabsState extends State<DailyTabs>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 4, vsync: this);

  void select(int index) => _tabs.animateTo(index);

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        title: const Text('Từ vựng'),
        bottom: TabBar(
          controller: _tabs,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          // Bốn tab con phải vừa một màn iPhone SE ở cỡ chữ thường: bỏ khoảng
          // chừa 52dp mặc định bên trái và thu lề mỗi tab.
          padding: const EdgeInsets.only(left: 8),
          labelPadding: const EdgeInsets.symmetric(horizontal: 12),
          labelColor: c.ai,
          unselectedLabelColor: c.inkFaint,
          indicatorColor: c.ai,
          indicatorSize: TabBarIndicatorSize.label,
          dividerColor: c.line,
          labelStyle: const TextStyle(
            fontFamily: bundledFontFamily,
            fontFamilyFallback: bundledFontFallback,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
          unselectedLabelStyle: const TextStyle(
            fontFamily: bundledFontFamily,
            fontFamilyFallback: bundledFontFallback,
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
          tabs: const [
            Tab(text: 'Học ngay'),
            Tab(text: 'Lịch tuần'),
            Tab(text: 'Luyện tập'),
            Tab(text: 'Thi thử'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        // Vuốt ngang trong khung viết không được lật sang tab khác.
        physics: const NeverScrollableScrollPhysics(),
        children: const [
          DailyStudyScreen(),
          DailyPlanScreen(),
          QuizScreen(embedded: true),
          ExamList(),
        ],
      ),
    );
  }
}
