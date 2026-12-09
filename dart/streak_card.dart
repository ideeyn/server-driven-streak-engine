// Flutter side example:

import 'dart:math' as math;
import 'package:flutter/material.dart';

class Streak_card extends StatelessWidget {
  final streak_card_DTO? streak;
  final int savedThemeIndex; // stored locally on FE (e.g., SharedPreferences)

  const Streak_card({super.key, this.streak, this.savedThemeIndex = 0});

  @override
  Widget build(BuildContext context) {
    if (streak == null) return const SizedBox.shrink();

    final data = streak!;
    final hero = data.hero;

    final isGlow   = hero?.is_flame_glow == true;
    final isLit    = hero?.is_flame_lit == true;
    final isFreeze = hero?.is_freeze == true;
    final isDying  = hero?.is_dying == true;

    // Pure visual mapping from server-driven state flags (zero client-side business rules)
    final colorScheme = Theme.of(context).colorScheme;
    final Color flameColor = isDying
        ? colorScheme.error
        : isFreeze
        ? colorScheme.secondary
        : isGlow
        ? colorScheme.primary
        : isLit
        ? colorScheme.tertiary
        : colorScheme.outline;

    final IconData flameIcon = isDying
        ? Icons.warning_amber_rounded
        : isFreeze
        ? Icons.ac_unit_rounded
        : isLit
        ? Icons.local_fire_department_rounded
        : Icons.eco_rounded;

    final progressPct = ((hero?.flame_percentage ?? 0.0) / 100.0).clamp(0.0, 1.0);

    // Safe forward compatibility: if server adds new themes before old app builds update, clamp cleanly
    final themes = data.themes ?? const [];
    final totalCount = math.min(
      Streak_theme.values.length,
      themes.length,
    );

    // Resolve FE-saved theme index: clamp to what this build + API support, and fall back to base theme if API locked it
    final clampedIdx = totalCount == 0 ? 0 : savedThemeIndex.clamp(0, totalCount - 1);
    final isLocked = totalCount == 0 || themes[clampedIdx].is_locked == true;
    final selectedTheme = Streak_theme.values[isLocked ? 0 : clampedIdx];

    // Dumb 7-day strip: server owns weekday order, labels, and check-in flags
    final List<Widget> dayBadges = (data.days ?? []).map((day) {
      final bg = day.is_checked_in == true
          ? colorScheme.primary
          : colorScheme.surfaceContainerHighest;
      return Column(
        children: [
          CircleAvatar(
            radius: 14,
            backgroundColor: bg,
            child: day.is_checked_in == true ? const Icon(Icons.check, size: 14) : null,
          ),
          const SizedBox(height: 4),
          Text(
            day.day_label ?? '',
            style: TextStyle(fontWeight: day.is_today == true ? FontWeight.bold : FontWeight.normal),
          ),
        ],
      );
    }).toList();

    return StreakCardBox(
      flameColor: flameColor,
      flameIcon: flameIcon,
      progressPct: progressPct,
      selectedTheme: selectedTheme,
      themeCount: totalCount,
      dayBadges: dayBadges,
      data: data,
    );
  }
}
