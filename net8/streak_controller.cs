// Mock controller just for demo on how likely the code was done

using Microsoft.AspNetCore.Mvc;

namespace streak.features.streak;

[Generator_flutter] // this has another story (separate repo), related to automated versioning for endpoints
[ApiController]
[Route(AppRoute.Streak.Controller)]
public sealed class streakController : ControllerBase
{
    [NeedToken]
    [HttpGet(AppRoute.Streak.card)]
    public async Task<ActionResult<streak_card_DTO>> card(CancellationToken ct)
    {
        if (Request.is_dummy()) return Ok(streak_card_DTO.dummy());
        (bool is_dev, string language, string session) = (Request.is_dev(), Request.header_language(), Request.header_session());
        if (session.missing_in(HttpContext, out var error)) return StatusCode(500, error);
        if (session.token_invalid()) return Unauthorized(); // this also has another story, related to "kill a specific session" capability

        streak_card_model model = await streak_query.card(is_dev, language, session, ct);
        if (model.is_force_logout) return Unauthorized();
        if (!model.is_success) return Ok(Failure_DTO.with_message(model.message));

        return Ok(streak_card_DTO.from_model(model));
    }

    [NeedToken]
    [HttpGet(AppRoute.Streak.detail)]
    public async Task<ActionResult<streak_detail_DTO>> detail([FromQuery] streak_detail_fromQuery input, CancellationToken ct)
    {
        if (Request.is_dummy()) return Ok(streak_detail_DTO.dummy(input.month_id));
        (bool is_dev, string language, string session) = (Request.is_dev(), Request.header_language(), Request.header_session());
        if (session.missing_in(HttpContext, out var error)) return StatusCode(500, error);
        if (session.token_invalid()) return Unauthorized();

        streak_detail_model model = await streak_query.detail(is_dev, language, session, input, ct);
        if (model.is_force_logout) return Unauthorized();
        if (!model.is_success) return Ok(Failure_DTO.with_message(model.message));

        return Ok(streak_detail_DTO.from_model(model));
    }
}
