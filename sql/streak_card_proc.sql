-- mock example on how the `weekly streak aggregation` + `1-week grace skip (freeze)` was done

CREATE PROCEDURE dbo.sp_user_streak_card (
    @session_key VARCHAR(40),
    @language    VARCHAR(10) = 'en'
)
AS BEGIN
    SET NOCOUNT ON;

    DECLARE @streak_launch_date DATE = '2026-12-01';

    -- 1) Resolve active @user_uid from user_session (omitted for brevity)
    -- 2) Aggregate immutable check-in logs into deterministic Mon-Sun week buckets
    DECLARE @today DATE = CAST(SYSUTCDATETIME() AS DATE);
    DECLARE @cur_week_id INT = DATEDIFF(day, '1900-01-01', @today) / 7;

    DECLARE @weekly_visits TABLE (
        week_id     INT PRIMARY KEY,
        visit_count INT NOT NULL
    );

    INSERT INTO @weekly_visits (week_id, visit_count)
    SELECT
        DATEDIFF(day, '1900-01-01', CAST(tc.check_in AS DATE)) / 7 AS week_id,
        COUNT(*) AS visit_count
    FROM dbo.t_checkin tc
    WHERE tc.user_uid = @user_uid
      AND tc.check_in >= @streak_launch_date
    GROUP BY DATEDIFF(day, '1900-01-01', CAST(tc.check_in AS DATE)) / 7;

    DECLARE @min_weekly_visits INT = 1;
    DECLARE @glow_threshold    INT = 3;

    -- 3) Set-based grace-skip streak evaluation over materialized @weekly_visits (zero WHILE loop)
    --    gap = 1 -> consecutive week | gap = 2 -> 1-week grace freeze | gap > 2 -> 2+ missed weeks (reset)
    DECLARE @prior_streak INT = 0;

    ;WITH active_prior AS (
        SELECT
            week_id,
            ROW_NUMBER() OVER (ORDER BY week_id DESC) AS rn
        FROM @weekly_visits
        WHERE week_id < @cur_week_id
          AND visit_count >= @min_weekly_visits
    ),
    with_gaps AS (
        SELECT
            cur.rn,
            cur.week_id,
            ISNULL(prev_w.week_id, @cur_week_id) - cur.week_id AS gap_weeks
        FROM active_prior cur
        LEFT JOIN active_prior prev_w ON prev_w.rn = cur.rn - 1
    ),
    first_break AS (
        SELECT MIN(rn) AS break_rn
        FROM with_gaps
        WHERE gap_weeks > 2
    )
    SELECT @prior_streak = COUNT(*)
    FROM with_gaps g
    CROSS JOIN first_break b
    WHERE b.break_rn IS NULL OR g.rn < b.break_rn;

    -- 4) Emit server-driven visual flags (FE stays a dumb renderer)
    DECLARE @cur_week_visits   INT = ISNULL((SELECT visit_count FROM @weekly_visits WHERE week_id = @cur_week_id), 0);
    DECLARE @last_week_visits  INT = ISNULL((SELECT visit_count FROM @weekly_visits WHERE week_id = @cur_week_id - 1), 0);
    DECLARE @days_left_in_week INT = 6 - (DATEDIFF(day, '1900-01-01', @today) % 7);

    -- Result Set 1: Hero & server-driven visual state flags
    SELECT
        @prior_streak + CASE WHEN @cur_week_visits >= @min_weekly_visits THEN 1 ELSE 0 END AS streak_count,
        CAST(CASE WHEN @cur_week_visits >= @min_weekly_visits THEN 1 ELSE 0 END AS BIT) AS is_flame_lit,
        CAST(CASE WHEN @cur_week_visits >= @glow_threshold    THEN 1 ELSE 0 END AS BIT) AS is_flame_glow,
        CAST(CASE WHEN @prior_streak > 0 AND @last_week_visits = 0 AND @cur_week_visits = 0 THEN 1 ELSE 0 END AS BIT) AS is_freeze,
        CAST(CASE WHEN @prior_streak > 0 AND @cur_week_visits = 0  AND @days_left_in_week <= 2 THEN 1 ELSE 0 END AS BIT) AS is_dying,
        CAST(CASE WHEN @prior_streak = 0 AND @cur_week_visits = 0 THEN 1 ELSE 0 END AS BIT) AS is_fresh,
        CASE WHEN @cur_week_visits >= @glow_threshold THEN 100.0
             ELSE CAST(@cur_week_visits * 100.0 / @glow_threshold AS DECIMAL(5,2)) END AS flame_percentage;

    -- Result Set 2: Unlockable themes reusing @weekly_visits (missed/freeze weeks stay in the denominator so avg drops naturally)
    DECLARE @weekly_avg DECIMAL(5,2) = ISNULL(
        (SELECT CAST(SUM(visit_count) AS DECIMAL(10,2)) / NULLIF(@cur_week_id - MIN(week_id) + 1, 0) FROM @weekly_visits),
        0.0
    );

    SELECT
        t.sequence_number,
        t.theme_name,
        CAST(CASE WHEN @weekly_avg >= t.min_avg THEN 0 ELSE 1 END AS BIT) AS is_locked
    FROM (
        SELECT 1 AS sequence_number, 'Classic'  AS theme_name, CAST(0.0 AS DECIMAL(5,2)) AS min_avg UNION ALL
        SELECT 2, 'Ember',    1.5 UNION ALL
        SELECT 3, 'Blaze',    2.5 UNION ALL
        SELECT 4, 'Inferno',  3.5 UNION ALL
        SELECT 5, 'Obsidian', 4.5
    ) t
    ORDER BY t.sequence_number;

    -- Result Set 3: 7-day current-week strip (omitted for brevity)
END