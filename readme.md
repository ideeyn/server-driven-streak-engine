# Server-Driven Streak & Gamification Engine (SQL Server + .NET 10 + Flutter)

In a subscription/check-in app with `under 100k active users`, retention almost directly translate into revenue. So `"How do we make user visit more often"` and keep their engagement?

This repo is a bit different from my average repos, because... Usually I got solid requirements to fullfill, or list of issues to solve. But in this repo, the starting point is a really loose idea. Just a simple abstract `"How do we make user visit more often?"` instead of usual solid starting point like `"I need the app to allow multiple login, cut the OTP cost down, while migrating Postgres to SQL-Server"`. So this entire requirements and issues come from me (I proposed then solved them). This is an architectural take, plus business decision and concept.

Well... my answer was gamification through a `weekly streak`. 

But gamification means, you should be able to rewarrd and punish the users --or it's not a game then. But how? I proposed that each reward and punishment, to be solid, should fulfill these:

```
REWARD
- should have clear bare minimum. 
- should have multi-level reward. so extra performers can still achieve compared to bare-minimum users (Score Inflation, Weber-Fechner Law. psychologically, human perceive changes relatively --going from score 10 to 20 feels like a really big achievement, while getting extra 50 score feels nothing once your total score is 10k. From what I read, this is a real wall in game industrial that I really need to solve).
- should have recognizable signature, that could give a good reason for players to chase it, and not foreign / too-alien for newcomers (or whoever see our program).

PUNISHMENT
- should not be scary or too strict, or too hurt for users, that they would just skip the entire game instead.
- should still be punishing enough, so they have a reason to avoid it.
```

Translating to my `weekly streak` proposal, I need to answer these questions before designing the API:

1. The bare minimum is clear, `1x/week` to keep streak alive. But then how do I reward users who visit `5x/week` vs `1x/week` without [A] adding extra cost to the company (andd they will directly trash my proposal) or [B] cluttering the UI and weakening the signature branding or [C] making the achievement meaningless by score-inflation?
2. How do I make the streak forgiving enough not to punish a sick-week or busy-week, without making it so loose that it loses urgency?
3. How do I ship all of this with **zero new database tables** and without waiting on AppStore / PlayStore reviews every time company needs to tweak a rule?

> This is just an architecture reference snapshot (never a runnable or maintained template) --plus business model. I'll just focus on decisions and flow patterns. I stripped all identifiers on purpose.

---

## Context & Constraints

- **Business goal**: Without extra company cost, try to `drive higher visit frequency` in a physical-visit subscription app (`under 100k active users`).
- **Team constraints**: From the entire department, only 2 people assigned to the app (`Me` on BE + critical FE wiring, 1 `FE dev` on UI finalization and release). `~75%` of the wider team knows SQL Server + C#/VB, so keeping business logic `Procedure Centric` lets more of us maintain it when needed.

---

## Design Decisions

### 1. Rewarding `5x/week` vs `1x/week` (Zero Cost, No UI Clutter)
> A weekly streak shows the same `X Week Streak` whether a user visits once or five times a week. Adding a second number (like, `X Week Streak -- avg 4.8/week`) clutters the UI and weakens the signature.
- **My solution**: Create `dynamic card themes` feature, that, you can select what theme to show for the streak. Then these themes are locked. The higher your `weekly visit average`, the more themes you could unlock and use. The card still showing only `X Week Streak`, but the theme could tell how loyal/often you visit the company. That's the reward, UI that cost nothing for the company.

### 2. Forgiving Without Being Too Loose
> Losing a `50-week streak` over one sick-week or busy-week could kill motivation, while infinite forgiveness will kill urgency.
- **My answer**: `1-week grace freeze` -- the 1st skipped week preserves the streak (but yes your `weekly average` drops, as a light punishment), returning in week 2 continues it, and 2 consecutive skipped weeks resets it. Because it is `pure math` on check-in gaps, I don't need separate `freeze balance system` nor extra tables (unlike Duolingo).

### 3. Zero New DB Tables & Server-Driven Rules
> Team constraint (`create less table`) meant no dedicated streak, freeze, or theme-unlock tables. But marketing/product still needed to tune `bare-minimums`, `thresholds`, or `freeze rules`. Not to mention, The app does support version range (we don't force update unless it's critical, as UX good-pratice) which mean hotfixes somewhat could be a trouble.
- **Zero-table**: I served *everything* (streak count, freeze state, weekly average, theme unlocks) on-the-fly from existing immutable `check_in` logs, pure by `math`. The real tradeoff is query cost, so I added caching + debouncer on FE's pull-to-refresh to avoid hammering the API --user could still pull-refresh the page, but behind the scene it never hit the API during the debounce window and keep showing cached data instead.
- **Server-driven UI**: I make sure that every UI flag comes from the BE regardless of app build, so rule hotfixes only touch `Stored Procedures` without the need to wait for AppStore / PlayStore review, or caring the `version-range` randomness. The FE stays only as a thin renderer. the only FE-side piece is the physical `card-themes` visual decorations, mapped by index from the API. So, any changes from BE are almost instant (considering the debouncer might keep the staled cache for a short-while)

---

## Architecture & Flow

Here what it looks like, overall:

```mermaid
flowchart LR
    DB["Immutable Check-In Logs (SQL Server)"] --> PROC["Streak Stored Procedure"]

    subgraph ENGINE["Stored Procedure (the Math Engine)"]
        PROC --> BUCKET["Mon-Sun Week Bucketing (DATEFIRST-safe)"]
        BUCKET --> GRACE["1-Week Grace / Freeze Evaluation"]
        GRACE --> FLAGS["Visual State Flags (lit / glow / freeze / dying / fresh)"]
        GRACE --> THEMES["Unlockable Themes (Weekly Avg Thresholds)"]
        GRACE --> TODAY["Today UI Components (Flame, texts)"]
    end

    FLAGS --> DTO["streak_card_DTO (.NET 10 API)"]
    THEMES --> DTO
    TODAY --> DTO
    DTO --> APP["Flutter Dumb Renderer (Streak_card, Streak_history)"]
```

Ofcourse, there are some tradeoffs. Especially when using math too much to derive multi-level multi-batch concept. I will cover that in the last section. For now, let's see how I deliver this:

---

## Key Patterns

### 1. Flexible Grouping

Storing a fragile `current_streak` or `weekly_avg` decimal could drift whenever a check-in is backdated or corrected. So I just let SQL computes `weekly buckets` directly from `check_in` timestamps. Using `DATEDIFF(day, '1900-01-01', date) / 7` (`1900-01-01` was a Monday) guarantees deterministic Monday–Sunday, and I could just change to Sunday-Saturday whenever needed:

```sql
-- Deterministic Monday-Sunday week_id independent of server locale / DATEFIRST
;WITH weekly_visits AS (
    SELECT
        DATEDIFF(day, '1900-01-01', CAST(c.check_in AS DATE)) / 7 AS week_id,
        COUNT(*) AS visit_count
    FROM dbo.t_checkin c
    WHERE c.user_uid = @user_uid
      AND c.check_in >= @streak_launch_date
    GROUP BY DATEDIFF(day, '1900-01-01', CAST(c.check_in AS DATE)) / 7
)
-- ...streak & freeze evaluation follows
```

### 2. Server-Driven Visual State Machine (`streak_card_DTO`)

Rather than shipping raw visit counts and letting Flutter decide *"is the flame dying? is it frozen? what color should the badge be?"*, the server returns explicit visual state flags, progress percentage, localized rules copy, and unlockable theme metadata:

- **Hero state flags**: `is_flame_lit`, `is_flame_glow`, `is_freeze`, `is_dying`, `is_fresh`, `flame_percentage`.
- **Severity label**: `streak_label` (`text`, `is_ok`, `is_warning`, `is_error`).
- **Unlockable themes**: Server returns each theme's `sequence_number`, `theme_name`, `theme_description`, `theme_hint`, and `is_locked` based on weekly visit average (the user's chosen theme lives purely in FE local storage -- zero DB columns needed).

The logics mainly live in the `Stored Procedures`, as I stated about **team constraints** before. Here how it looks like:

```sql
-- Partial clip: SQL emits visual state flags directly so FE stays a dumb renderer
SELECT
    CAST(CASE WHEN @cur_week_visits >= @min_weekly_visits THEN 1 ELSE 0 END AS BIT) AS is_flame_lit,
    CAST(CASE WHEN @cur_week_visits >= @glow_threshold    THEN 1 ELSE 0 END AS BIT) AS is_flame_glow,
    CAST(CASE WHEN @prior_streak > 0 AND @last_week_visits = 0 AND @cur_week_visits = 0 THEN 1 ELSE 0 END AS BIT) AS is_freeze,
    CAST(CASE WHEN @prior_streak > 0 AND @cur_week_visits = 0  AND @days_left_in_week <= 2 THEN 1 ELSE 0 END AS BIT) AS is_dying,
    CAST(CASE WHEN @prior_streak = 0 AND @cur_week_visits = 0 THEN 1 ELSE 0 END AS BIT) AS is_fresh,
    CASE WHEN @cur_week_visits >= @glow_threshold THEN 100.0
         ELSE CAST(@cur_week_visits * 100.0 / @glow_threshold AS DECIMAL(5,2)) END AS flame_percentage;
```

And then, API job is mainly to shape the nested DTO:

```csharp
public static streak_card_DTO from_model(streak_card_model m) => new()
{
    header = new() { title = m.title, subtitle = m.subtitle, rules = m.rules },
    hero = new()
    {
        is_flame_lit = m.is_flame_lit,
        is_freeze = m.is_freeze,
        is_dying = m.is_dying,
        flame_percentage = m.flame_percentage,
        streak_count = m.streak_count,
        streak_label = new() { text = m.label_text, is_ok = m.is_ok, is_warning = m.is_warning, is_error = m.is_error },
        // ...other hero fields
    },
    days = m.days.Select(d => new streak_day_DTO
    {
        day_label = d.day_label,
        is_checked_in = d.is_checked_in,
        is_today = d.is_today,
    }).ToList(),
    themes = m.themes.Select(t => new streak_theme_DTO
    {
        sequence_number = t.sequence_number,
        theme_name = t.theme_name,
        is_locked = t.is_locked,
        // ...description & unlock hint
    }).ToList(),
};
```

### 3. Dumb Flutter Renderer + Forward-Compatible Theme Clamping

Flutter renders strictly from those server booleans. No business math on client, except the card theme. The card theme rely on index to connect with the API DTO response, and the final UI simply clamp to the lowest count found. So if API has 6 but FE only have 5, or the reverse, the final UI will only show 5 (so `index-out-of-range` is impossible)

```dart
final Color flameColor = isDying ? theme.colorScheme.error
    : isFreeze ? theme.colorScheme.secondary
    : isGlow   ? theme.colorScheme.primary
    : isLit    ? theme.colorScheme.tertiary
    : theme.colorScheme.outline;

// Forward-compatible: never crash if server returns more themes than this app build knows
final totalCount = math.min(
  Streak_theme.values.length,
  data.themes?.length ?? Streak_theme.values.length,
);

// Dumb 7-day strip: server owns weekday order, labels, and check-in flags
final List<Widget> dayBadges = (data.days ?? []).map((day) {
  final bg = day.is_checked_in == true
      ? theme.colorScheme.primary
      : theme.colorScheme.surfaceContainerHighest;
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
```

---

## Verification

- Historical visits before feature launch are not included in streak-count, making sure a fair start for all members.
- All fire states show correctly (`fresh`, `lit`, `glow`, `freeze` after 1 missed week, `dying` near week end)
- Freeze work on first week skip, and reset the streak on the second consecutive-skip week. This is verifiable through the `streak history page`, where it shows full month dates with monthly summary under, and swipe left-right to move to prev/next month.
- The theme selector are locked, based on `weekly average visit` value.
- Backward compatible when 2 different app version live at once with one single shared API
- all these points, done by relying entirely on the BE side. confirmed, changing something in BE directly reflected on the UI side.

---

## Tradeoffs & Known Limits

- **Compute-on-read vs cached streak column**: Aggregating `t_checkin` on each card load guarantees zero drift when check-ins are edited, at the cost of a small indexed scan per user. At `under 100k` users scoped to `check_in >= @launch_date`, it stays sub-millisecond with a **covering index**. at millions of users, I think a `materialized weekly summary table` would do better (with drift tradeoff). To compensate the expensivenes, beside a proper indexing, I implemented debouncer + caching mechanism so hammering API is more unlikely.
- **Themes still need client assets for brand-new visuals**: Server controls unlock thresholds, copy, lock state, and ordering immediately, **but** adding a completely new custom shader/gradient still requires a mobile release. Mitigated by shipping a batch of themes upfront and clamping on old builds --anyway, this is more rare to happen.
- **Coupled UI contract**: Moving display flags (`is_dying`, `is_freeze`, `is_ok`/`is_warning`/`is_error`) to the server means backend owns some UX vocabulary -- worth so we can apply quick hotfixes, also, to get more hands to maintain the feature due to my `team constraints` I've talked about.
- **Historical Streak is Not Stored**. Try answer this question: "We change the streak from minimum 1x/week to 2x/week, how we keep old streak count stays for users with 1x/week in their history?" Well... It is still mathematically calculable by creating separate batch for the new period, then `UNION ALL` them at the end. Ofcourse, this is not optimal as an approach and need IT ticket to do the change. This was ok due to our scale and resources. That's why, for more serious system where streak is a core feature (not just an add-on like ours), I think a `materialized weekly summary table` will scale better (with drift as natural tradeoff, it's solvable also anyway with regular sync or whatever once you really think about it)

---

## Repository Layout

- [sql/](sql/) -- Example of weekly bucketing & grace-skip streak calculation procedure (Don't expect to be runnable, not maintained).
- [net/](net/) -- Mock `streak` API shape (mainly the DTO)
- [dart/](dart/) -- Overall view of the Flutter dumb-renderer `Streak_card` widget.