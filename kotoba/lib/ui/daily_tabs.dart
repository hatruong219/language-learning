import 'package:flutter/material.dart';

import '../theme.dart';
import 'daily_plan_screen.dart';
import 'daily_study_screen.dart';

/// Tab Từ vựng mỗi ngày: Học ngay (nội dung hôm nay) · Lịch tuần (cài đặt).
class DailyTabs extends StatelessWidget {
  const DailyTabs({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 20,
          title: const Text('Từ vựng mỗi ngày'),
          bottom: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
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
            ],
          ),
        ),
        body: const TabBarView(
          // Vuốt ngang trong khung viết không được lật sang tab khác.
          physics: NeverScrollableScrollPhysics(),
          children: [DailyStudyScreen(), DailyPlanScreen()],
        ),
      ),
    );
  }
}
