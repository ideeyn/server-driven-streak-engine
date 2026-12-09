// this is just a mock example of what the DTO looks like. I could still add more fields when needed anyway:

namespace streak.features.streak;

[Generate_toJson]
[Generate_copyWith]
public record streak_card_DTO
{
    public bool is_success { get; init; } = true;
    public string message { get; init; } = "";

    public required streak_header_DTO header { get; init; }
    public required streak_hero_DTO hero { get; init; }
    public required List<streak_day_DTO> days { get; init; }
    public required List<streak_theme_DTO> themes { get; init; }

    public record streak_header_DTO
    {
        public required string title { get; init; }
        public required string subtitle { get; init; }
        public required string rules { get; init; }
    }

    public record streak_day_DTO
    {
        public required string day_label { get; init; }
        public required bool is_checked_in { get; init; }
        public required bool is_today { get; init; }
    }

    public record streak_theme_DTO
    {
        public required int sequence_number { get; init; }
        public required string theme_name { get; init; }
        public required string theme_description { get; init; }
        public required string theme_hint { get; init; }
        public required bool is_locked { get; init; }
    }

    public record streak_hero_DTO
    {
        public required bool is_flame_lit { get; init; }
        public required bool is_flame_glow { get; init; }
        public required bool is_freeze { get; init; }
        public required bool is_dying { get; init; }
        public required bool is_fresh { get; init; }
        public required double flame_percentage { get; init; }
        public required string flame_progress { get; init; }
        public required int streak_count { get; init; }
        public required string streak_text { get; init; }
        public required string streak_start { get; init; }
        public required streak_label_DTO streak_label { get; init; }

        public record streak_label_DTO
        {
            public required string text { get; init; }
            public required bool is_ok { get; init; }
            public required bool is_warning { get; init; }
            public required bool is_error { get; init; }
        }
    }

    public static streak_card_DTO from_model(streak_card_model m) => new()
    {
        header = new() { title = m.title, subtitle = m.subtitle, rules = m.rules },
        hero = new()
        {
            is_flame_lit = m.is_flame_lit,
            is_flame_glow = m.is_flame_glow,
            is_freeze = m.is_freeze,
            is_dying = m.is_dying,
            is_fresh = m.is_fresh,
            flame_percentage = m.flame_percentage,
            flame_progress = m.flame_progress,
            streak_count = m.streak_count,
            streak_text = m.streak_text,
            streak_start = m.streak_start,
            streak_label = new() { text = m.label_text, is_ok = m.is_ok, is_warning = m.is_warning, is_error = m.is_error },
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
            theme_description = t.theme_description,
            theme_hint = t.theme_hint,
            is_locked = t.is_locked,
        }).ToList(),
    };
}
