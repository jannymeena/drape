"""Profile route tests — onboarding step machine + measurements encryption.

Measurements POST encrypts at rest; GET decrypts and round-trips. The test
asserts both the wire-shape contract and that the raw ciphertext on the row
isn't readable (plaintext bytes shouldn't be substring-searchable)."""
from __future__ import annotations

from sqlalchemy import select

from app.db.models import UserMeasurements


# Standard measurement payload reused across tests.
_MEAS = {
    "height_cm": 175.0,
    "weight_kg": 70.0,
    "shoulders_cm": 42.0,
    "chest_cm": 96.0,
    "waist_cm": 78.0,
    "inseam_cm": 80.0,
    "thigh_cm": 56.0,
    "hips_cm": 98.0,
    "unit_system": "metric",
}


# ---------------------------------------------------------------------------
# Onboarding step machine
# ---------------------------------------------------------------------------


def test_onboarding_status_returns_next_step(client, make_user, auth_headers):
    """New user with no profile fields starts at blueprint step 1."""
    user = make_user(
        email="onboard@example.com",
        onboarding_completed=False,
        shopping_style=None,
        age_range=None,
        style_goals=None,
    )
    r = client.get("/api/v1/profile/onboarding-status", headers=auth_headers(user))
    assert r.status_code == 200
    body = r.json()
    assert body["onboarding_completed"] is False
    assert body["next_step"] == "style_blueprint_1"
    # No measurements yet — resume-banner progress starts at zero.
    assert body["measurement_steps_completed"] == 0
    assert body["next_incomplete_step"] == "measurements_step_1"


def test_onboarding_status_reports_measurement_progress(authed_client):
    """After submit, the status carries the resume-banner progress fields:
    all 8 fields saved -> 8 done, nothing left."""
    r = authed_client.post("/api/v1/profile/measurements", json=_MEAS)
    assert r.status_code == 200, r.text

    r = authed_client.get("/api/v1/profile/onboarding-status")
    assert r.status_code == 200
    body = r.json()
    assert body["measurement_steps_completed"] == 8
    assert body["next_incomplete_step"] is None


def test_onboarding_status_weight_optional_counts_seven(authed_client):
    """Weight is optional: 7 required fields -> 7 done but still complete
    (next_incomplete_step is None, never routes to the weight step)."""
    payload = {k: v for k, v in _MEAS.items() if k != "weight_kg"}
    r = authed_client.post("/api/v1/profile/measurements", json=payload)
    assert r.status_code == 200, r.text

    r = authed_client.get("/api/v1/profile/onboarding-status")
    body = r.json()
    assert body["measurement_steps_completed"] == 7
    assert body["next_incomplete_step"] is None


# ---------------------------------------------------------------------------
# Style Blueprint — the 7-step onboarding chain
# ---------------------------------------------------------------------------

# One valid body per blueprint step, in flow order: (path suffix, payload).
_BLUEPRINT_STEPS = [
    ("identity", {"shopping_style": "womens", "age_range": "25-34"}),
    ("fit", {"body_shape": "hourglass", "fit_tops": "regular", "fit_bottoms": "relaxed"}),
    ("aesthetics", {"style_aesthetics": ["minimalist", "romantic"]}),
    ("color", {"skin_shade": 5, "undertone": "warm"}),
    (
        "palettes",
        {"color_palettes": ["earth_tones", "neutrals"], "avoid_colors": ["magenta"]},
    ),
    (
        "work",
        {
            "occupations": ["marketing", "other"],
            "occupation_other": "Brand Strategist",
            "dress_code": "smart_casual",
            "day_formality": "smart_casual",
            "impression_goal": "dating",
        },
    ),
    (
        "shopping",
        {
            "shopping_feelings": ["confident", "necessity"],
            "accessories": "minimal",
            "brand_tier": "premium",
        },
    ),
    (
        "goals",
        {
            "three_month_feelings": ["confident_anywhere", "excited_not_stressed"],
            "style_goals": ["polished", "maximize_wardrobe"],
        },
    ),
]


def _walk_blueprint(client, through: int = 8) -> str:
    """POST the first [through] blueprint steps in order; returns the last
    `next_step`."""
    nxt = ""
    for suffix, payload in _BLUEPRINT_STEPS[:through]:
        r = client.post(f"/api/v1/profile/style-blueprint/{suffix}", json=payload)
        assert r.status_code == 200, f"{suffix}: {r.text}"
        nxt = r.json()["next_step"]
    return nxt


def test_blueprint_steps_chain_in_order(authed_client):
    """Each step advances to the next; step 8 hands off to the reveal."""
    for i, (suffix, payload) in enumerate(_BLUEPRINT_STEPS, start=1):
        r = authed_client.post(
            f"/api/v1/profile/style-blueprint/{suffix}", json=payload
        )
        assert r.status_code == 200, r.text
        expected = "style_blueprint_reveal" if i == 8 else f"style_blueprint_{i + 1}"
        assert r.json()["next_step"] == expected


def test_blueprint_complete_lands_on_dashboard(authed_client):
    _walk_blueprint(authed_client)
    r = authed_client.post("/api/v1/profile/style-blueprint/complete")
    assert r.status_code == 200
    assert r.json()["next_step"] == "today_dashboard"


def test_blueprint_answers_accumulate_in_style_profile(authed_client):
    """Each step merges into the same JSONB blob rather than replacing it."""
    _walk_blueprint(authed_client)

    body = authed_client.get("/api/v1/profile/onboarding-status").json()
    profile = body["style_profile"]
    assert profile["body_shape"] == "hourglass"
    assert profile["style_aesthetics"] == ["minimalist", "romantic"]
    assert profile["undertone"] == "warm"
    assert profile["skin_shade"] == 5
    assert profile["color_palettes"] == ["earth_tones", "neutrals"]
    assert profile["avoid_colors"] == ["magenta"]
    assert profile["occupations"] == ["marketing", "other"]
    assert profile["shopping_feelings"] == ["confident", "necessity"]
    assert profile["brand_tier"] == "premium"
    assert profile["occupation_other"] == "Brand Strategist"
    assert profile["dress_code"] == "smart_casual"
    assert profile["day_formality"] == "smart_casual"
    assert profile["three_month_feelings"] == [
        "confident_anywhere",
        "excited_not_stressed",
    ]
    # Step 1 and 7 still write their dedicated columns.
    assert body["shopping_style"] == "womens"
    assert body["age_range"] == "25-34"
    assert body["style_goals"] == ["polished", "maximize_wardrobe"]


def test_blueprint_aesthetics_saves_micro_aesthetics(authed_client):
    """Step 3's optional tags are saved with the cards, in the order sent,
    de-duplicated; re-answering without them clears them."""
    url = "/api/v1/profile/style-blueprint/aesthetics"
    r = authed_client.post(
        url,
        json={
            "style_aesthetics": ["minimalist"],
            "micro_aesthetics": ["quiet_luxury", "90s_slouch", "quiet_luxury"],
        },
    )
    assert r.status_code == 200, r.text
    profile = authed_client.get("/api/v1/profile/onboarding-status").json()[
        "style_profile"
    ]
    assert profile["micro_aesthetics"] == ["quiet_luxury", "90s_slouch"]

    authed_client.post(url, json={"style_aesthetics": ["minimalist"]})
    profile = authed_client.get("/api/v1/profile/onboarding-status").json()[
        "style_profile"
    ]
    assert profile["micro_aesthetics"] == []


def test_blueprint_aesthetics_rejects_unknown_micro_aesthetic(authed_client):
    r = authed_client.post(
        "/api/v1/profile/style-blueprint/aesthetics",
        json={"style_aesthetics": ["minimalist"], "micro_aesthetics": ["goth"]},
    )
    assert r.status_code == 422


def test_micro_aesthetics_reach_the_stylist_prompt():
    from app.services.stylist_prompt import about_the_user

    block = about_the_user(
        style_profile={"micro_aesthetics": ["quiet_luxury", "french_chic"]}
    )
    assert "micro aesthetics: quiet_luxury, french_chic." in block


def test_blueprint_color_skip_saves_nothing_and_moves_on(authed_client):
    """"Skip for now": no shade, no undertone; the step still completes, and
    an earlier answer is cleared."""
    url = "/api/v1/profile/style-blueprint/color"
    authed_client.post(url, json={"skin_shade": 7, "undertone": "cool"})
    r = authed_client.post(url, json={})
    assert r.status_code == 200, r.text
    assert r.json()["next_step"] == "style_blueprint_5"
    profile = authed_client.get("/api/v1/profile/onboarding-status").json()[
        "style_profile"
    ]
    assert profile["skin_shade"] is None and profile["undertone"] is None


def test_blueprint_color_rejects_a_shade_off_the_scale(authed_client):
    url = "/api/v1/profile/style-blueprint/color"
    for shade in (0, 11):
        r = authed_client.post(url, json={"skin_shade": shade, "undertone": "warm"})
        assert r.status_code == 422, shade


def test_skin_shade_reaches_the_prompt_with_its_scale():
    from app.services.stylist_prompt import about_the_user

    block = about_the_user(style_profile={"skin_shade": 8, "undertone": "warm"})
    assert "skin shade: 8 on a 1 (fairest) to 10 (deepest) scale." in block
    assert "undertone: warm." in block


def test_blueprint_palettes_saves_palettes_and_avoided_colours(authed_client):
    """Step 5: both saved (de-duplicated, in the order sent) without touching
    step 4's answers; re-answering without avoided colours clears them."""
    authed_client.post(
        "/api/v1/profile/style-blueprint/color",
        json={"skin_shade": 6, "undertone": "warm"},
    )
    url = "/api/v1/profile/style-blueprint/palettes"
    r = authed_client.post(
        url,
        json={
            "color_palettes": ["pastels", "pastels", "neutrals"],
            "avoid_colors": ["neon_yellow", "red"],
        },
    )
    assert r.status_code == 200, r.text
    assert r.json()["next_step"] == "style_blueprint_6"
    profile = authed_client.get("/api/v1/profile/onboarding-status").json()[
        "style_profile"
    ]
    assert profile["color_palettes"] == ["pastels", "neutrals"]
    assert profile["avoid_colors"] == ["neon_yellow", "red"]
    assert profile["skin_shade"] == 6 and profile["undertone"] == "warm"

    authed_client.post(url, json={"color_palettes": ["pastels"]})
    profile = authed_client.get("/api/v1/profile/onboarding-status").json()[
        "style_profile"
    ]
    assert profile["avoid_colors"] == []


def test_blueprint_palettes_rejects_bad_input(authed_client):
    url = "/api/v1/profile/style-blueprint/palettes"
    for bad in (
        {"color_palettes": []},  # at least one
        {"color_palettes": ["sepia"]},
        {"color_palettes": ["pastels"], "avoid_colors": ["chartreuse"]},
    ):
        r = authed_client.post(url, json=bad)
        assert r.status_code == 422, bad


def test_avoided_colours_reach_the_prompt_in_words():
    from app.services.stylist_prompt import about_the_user

    block = about_the_user(
        style_profile={"avoid_colors": ["bright_orange", "hot_pink"]}
    )
    assert "colours they avoid: bright orange, hot pink." in block


_WORK = {
    "occupations": ["healthcare"],
    "dress_code": "uniform_other",
    "day_formality": "casual",
    "impression_goal": "work",
}


def test_blueprint_work_marks_step_6_done(authed_client):
    r = authed_client.post("/api/v1/profile/style-blueprint/work", json=_WORK)
    assert r.status_code == 200, r.text
    assert r.json()["next_step"] == "style_blueprint_7"


def test_blueprint_work_not_working_drops_the_dress_code(authed_client):
    r = authed_client.post(
        "/api/v1/profile/style-blueprint/work",
        json=dict(_WORK, occupations=["not_working"], dress_code="casual"),
    )
    assert r.status_code == 200, r.text
    profile = authed_client.get("/api/v1/profile/onboarding-status").json()[
        "style_profile"
    ]
    assert profile["occupations"] == ["not_working"]
    assert profile["dress_code"] is None


def test_blueprint_work_keeps_other_text_only_with_other(authed_client):
    authed_client.post(
        "/api/v1/profile/style-blueprint/work",
        json=dict(_WORK, occupation_other="  Florist  "),
    )
    profile = authed_client.get("/api/v1/profile/onboarding-status").json()[
        "style_profile"
    ]
    assert profile["occupation_other"] is None


def test_blueprint_work_rejects_inconsistent_answers(authed_client):
    url = "/api/v1/profile/style-blueprint/work"
    for bad in (
        dict(_WORK, occupations=[]),
        dict(_WORK, occupations=["business", "student", "education"]),  # > 2
        dict(_WORK, occupations=["not_working", "student"]),
        dict(_WORK, occupations=["other"]),  # no occupation_other
        dict(_WORK, occupations=["other"], occupation_other="   "),
        dict(_WORK, occupation_other="x" * 41, occupations=["other"]),
        dict(_WORK, dress_code=None),  # working, so required
        dict(_WORK, day_formality="black_tie"),
        dict(_WORK, occupations=["astronaut"]),
    ):
        r = authed_client.post(url, json=bad)
        assert r.status_code == 422, bad


def test_free_text_occupation_stays_out_of_the_prompt():
    from app.services.stylist_prompt import about_the_user

    block = about_the_user(
        style_profile={
            "occupations": ["other"],
            "occupation_other": "Brand Strategist",
            "day_formality": "business",
        }
    )
    assert "Brand Strategist" not in block
    assert "day formality: business." in block


def test_blueprint_shopping_saves_up_to_three_feelings(authed_client):
    url = "/api/v1/profile/style-blueprint/shopping"
    body = {"accessories": "statement", "brand_tier": "mix"}
    r = authed_client.post(
        url,
        json=dict(body, shopping_feelings=["exploring", "frustrated", "exploring"]),
    )
    assert r.status_code == 200, r.text
    assert r.json()["next_step"] == "style_blueprint_8"
    profile = authed_client.get("/api/v1/profile/onboarding-status").json()[
        "style_profile"
    ]
    assert profile["shopping_feelings"] == ["exploring", "frustrated"]
    assert profile["accessories"] == "statement"

    for bad in (
        dict(body, shopping_feelings=[]),
        dict(body, shopping_feelings=["confident", "necessity", "frustrated", "exploring"]),
        dict(body, shopping_feelings=["bored"]),
        {"shopping_feelings": ["confident"], "brand_tier": "mix"},  # accessories
    ):
        assert authed_client.post(url, json=bad).status_code == 422, bad


def test_goals_is_step_8_and_leads_to_the_reveal(authed_client):
    r = authed_client.post(
        "/api/v1/profile/style-blueprint/goals",
        json={"three_month_feelings": ["found_my_look"], "style_goals": ["polished"]},
    )
    assert r.status_code == 200, r.text
    assert r.json()["next_step"] == "style_blueprint_reveal"


def test_goals_needs_a_list_of_feelings(authed_client):
    url = "/api/v1/profile/style-blueprint/goals"
    for bad in (
        {"style_goals": ["polished"]},  # no feelings
        {"three_month_feeling": "found_my_look", "style_goals": ["polished"]},
        {"three_month_feelings": [], "style_goals": ["polished"]},
        {"three_month_feelings": ["meh"], "style_goals": ["polished"]},
    ):
        assert authed_client.post(url, json=bad).status_code == 422, bad


def test_retired_endpoints_are_gone(authed_client):
    for path in ("lifestyle", "habits"):
        r = authed_client.post(f"/api/v1/profile/style-blueprint/{path}", json={})
        assert r.status_code in (404, 405), path


def test_status_skips_answers_from_earlier_versions(authed_client, db):
    """Keys the flow no longer asks, and a value whose option was retired,
    read as unanswered; the rest still comes through."""
    user = authed_client.test_user
    user.style_profile = {
        "occupation": "Marketing",
        "shopping_feeling": "confident",
        "impression_goal": "content",  # retired option
        "undertone": "warm",
    }
    db.commit()
    r = authed_client.get("/api/v1/profile/onboarding-status")
    assert r.status_code == 200, r.text
    profile = r.json()["style_profile"]
    assert profile["undertone"] == "warm"
    assert profile["impression_goal"] is None
    assert "occupation" not in profile and "shopping_feeling" not in profile


def test_prompt_only_shows_current_answers():
    from app.services.stylist_prompt import about_the_user

    block = about_the_user(
        style_profile={"occupation": "Nurse", "shopping_feeling": "confident"}
    )
    assert "Nurse" not in block and "shopping feeling" not in block


def test_blueprint_identity_accepts_null_age_skip(authed_client):
    """Doc 1 says the age question is skippable."""
    r = authed_client.post(
        "/api/v1/profile/style-blueprint/identity",
        json={"shopping_style": "mens", "age_range": None},
    )
    assert r.status_code == 200
    assert r.json()["next_step"] == "style_blueprint_2"


def test_blueprint_goals_requires_at_least_one(authed_client):
    r = authed_client.post(
        "/api/v1/profile/style-blueprint/goals",
        json={"three_month_feelings": ["found_my_look"], "style_goals": []},
    )
    assert r.status_code == 422


def test_blueprint_fit_accepts_not_sure_shape(authed_client):
    """"Not sure" sends an explicit null, which overwrites an earlier pick."""
    fit = "/api/v1/profile/style-blueprint/fit"
    body = {"body_shape": "hourglass", "fit_tops": "regular", "fit_bottoms": "relaxed"}
    assert authed_client.post(fit, json=body).status_code == 200
    r = authed_client.post(fit, json={**body, "body_shape": None})
    assert r.status_code == 200
    body = authed_client.get("/api/v1/profile/onboarding-status").json()
    assert body["style_profile"]["body_shape"] is None


def test_blueprint_fit_requires_the_shape_key(authed_client):
    r = authed_client.post(
        "/api/v1/profile/style-blueprint/fit",
        json={"fit_tops": "regular", "fit_bottoms": "relaxed"},
    )
    assert r.status_code == 422


def test_blueprint_rejects_unknown_enum_value(authed_client):
    r = authed_client.post(
        "/api/v1/profile/style-blueprint/fit",
        json={"body_shape": "pyramid", "fit_tops": "regular", "fit_bottoms": "relaxed"},
    )
    assert r.status_code == 422


def test_legacy_step_pointer_restarts_the_blueprint(client, make_user, auth_headers):
    """A session paused mid-way through the old 15-screen flow resumes at
    step 1 rather than stranding on a screen that no longer chains."""
    user = make_user(email="legacy@example.com", onboarding_completed=False)
    r = client.post(
        "/api/v1/profile/save-progress",
        json={"last_completed_step": "measurements_step_4"},
        headers=auth_headers(user),
    )
    assert r.status_code == 200
    assert r.json()["next_step"] == "style_blueprint_1"


# ---------------------------------------------------------------------------
# Measurements — encrypt + round-trip
# ---------------------------------------------------------------------------


def test_measurements_round_trip_through_encryption(authed_client):
    """POST → GET returns the same values. Encryption is a service concern;
    from the API surface it's just data going in and out."""
    r1 = authed_client.post("/api/v1/profile/measurements", json=_MEAS)
    assert r1.status_code == 200, r1.text
    assert r1.json()["measurements_completed"] is True

    r2 = authed_client.get("/api/v1/profile/measurements")
    assert r2.status_code == 200
    body = r2.json()
    for key, expected in _MEAS.items():
        if key == "unit_system":
            continue
        assert body[key] == expected, f"{key}: got {body[key]}, expected {expected}"


def test_measurements_ciphertext_is_unreadable_on_disk(authed_client, db):
    """The raw row in `user_measurements` must not contain plaintext substrings —
    confirms the encryptor actually ran (not a plaintext fall-through)."""
    authed_client.post("/api/v1/profile/measurements", json=_MEAS)
    row = db.scalar(
        select(UserMeasurements).where(
            UserMeasurements.user_id == authed_client.test_user.id
        )
    )
    assert row is not None
    raw = bytes(row.ciphertext)
    # Plaintext substrings that would appear in the JSON: "175", "height_cm".
    assert b"175" not in raw, "ciphertext contains plaintext height value"
    assert b"height_cm" not in raw, "ciphertext contains plaintext JSON keys"


def test_measurements_get_before_post_returns_404(authed_client):
    r = authed_client.get("/api/v1/profile/measurements")
    assert r.status_code == 404


def test_measurements_rejects_implausible_values(authed_client):
    """Plausibility validation: height 500cm should be rejected at the schema
    boundary (catches imperial-as-metric submission errors)."""
    bad = dict(_MEAS, height_cm=500.0)
    r = authed_client.post("/api/v1/profile/measurements", json=bad)
    assert r.status_code == 422


# ---------------------------------------------------------------------------
# Measurements — partial save (PATCH)
# ---------------------------------------------------------------------------

# The four the Style Blueprint shape finder asks for.
_SHAPE_FINDER = {
    "chest_cm": 92.0,
    "waist_cm": 72.0,
    "hips_cm": 98.0,
    "shoulders_cm": 40.0,
}


def _row(db, user):
    db.expire_all()
    return db.scalar(select(UserMeasurements).where(UserMeasurements.user_id == user.id))


def test_patch_saves_a_partial_set_with_none_before(authed_client, db):
    r = authed_client.patch("/api/v1/profile/measurements", json=_SHAPE_FINDER)
    assert r.status_code == 200, r.text
    body = r.json()
    assert body["is_complete"] is False
    assert body["waist_cm"] == 72.0
    assert body["height_cm"] is None
    assert body["unit_system"] == "metric"

    # GET reads the partial set back, the missing ones as null.
    r = authed_client.get("/api/v1/profile/measurements")
    assert r.status_code == 200
    got = r.json()
    for key, value in _SHAPE_FINDER.items():
        assert got[key] == value
    assert got["inseam_cm"] is None and got["is_complete"] is False

    row = _row(db, authed_client.test_user)
    assert row.is_complete is False and row.completed_at is None
    # Encrypted like a full set.
    assert b"waist_cm" not in bytes(row.ciphertext)
    # Bust, waist and hips are enough for the fit profile's shape.
    assert row.fit_profile and "body_shape" in row.fit_profile


def test_patch_merges_into_a_full_set(authed_client, db):
    authed_client.post("/api/v1/profile/measurements", json=_MEAS)
    completed_at = _row(db, authed_client.test_user).completed_at

    r = authed_client.patch(
        "/api/v1/profile/measurements", json={"waist_cm": 80.0, "unit_system": "imperial"}
    )
    assert r.status_code == 200, r.text
    body = r.json()
    assert body["waist_cm"] == 80.0
    # Everything else as it was; still complete, completed_at unchanged.
    for key in ("height_cm", "weight_kg", "inseam_cm", "thigh_cm", "hips_cm"):
        assert body[key] == _MEAS[key]
    assert body["is_complete"] is True and body["unit_system"] == "imperial"
    assert _row(db, authed_client.test_user).completed_at == completed_at


def test_patch_completes_the_set_once_every_required_field_is_in(authed_client, db):
    authed_client.patch("/api/v1/profile/measurements", json=_SHAPE_FINDER)
    r = authed_client.patch(
        "/api/v1/profile/measurements",
        json={"height_cm": 165.0, "inseam_cm": 76.0, "thigh_cm": 54.0},
    )
    assert r.json()["is_complete"] is True  # weight is optional
    assert _row(db, authed_client.test_user).completed_at is not None

    status = authed_client.get("/api/v1/profile/onboarding-status").json()
    assert status["measurement_steps_completed"] == 7
    assert status["next_incomplete_step"] is None


def test_patch_null_clears_a_field(authed_client, db):
    authed_client.post("/api/v1/profile/measurements", json=_MEAS)
    # Thigh is optional: clearing it keeps the set complete…
    r = authed_client.patch("/api/v1/profile/measurements", json={"thigh_cm": None})
    assert r.status_code == 200, r.text
    assert r.json()["thigh_cm"] is None
    assert r.json()["is_complete"] is True
    # …shoulders isn't.
    r = authed_client.patch("/api/v1/profile/measurements", json={"shoulders_cm": None})
    assert r.json()["shoulders_cm"] is None
    assert r.json()["is_complete"] is False
    assert _row(db, authed_client.test_user).completed_at is None


def test_the_five_the_fit_profile_reads_complete_the_set(authed_client):
    """Height, shoulders, chest, waist and hips; weight, inseam and thigh
    are optional (nothing reads them yet)."""
    four = {"height_cm": 168.0, "chest_cm": 90.0, "waist_cm": 72.0, "hips_cm": 98.0}
    r = authed_client.patch("/api/v1/profile/measurements", json=four)
    assert r.json()["is_complete"] is False
    r = authed_client.patch("/api/v1/profile/measurements", json={"shoulders_cm": 41.0})
    assert r.json()["is_complete"] is True
    hub = authed_client.get("/api/v1/profile/hub").json()
    assert hub["measurements_added"] == 5
    assert hub["measurements_complete"] is True

    # A full submit no longer needs inseam or thigh either.
    r = authed_client.post(
        "/api/v1/profile/measurements",
        json={**four, "shoulders_cm": 41.0, "unit_system": "metric"},
    )
    assert r.status_code == 200, r.text


def test_hub_carries_the_fit_consent(authed_client):
    hub = authed_client.get("/api/v1/profile/hub").json()
    assert hub["use_measurements_for_fit"] is False
    assert hub["measurements_complete"] is False
    uid = authed_client.test_user.id
    r = authed_client.patch(f"/api/v1/users/{uid}", json={"use_measurements_for_fit": True})
    assert r.status_code == 200, r.text
    assert authed_client.get("/api/v1/profile/hub").json()["use_measurements_for_fit"] is True


def test_patch_partial_progress_shows_on_onboarding_status(authed_client):
    authed_client.patch("/api/v1/profile/measurements", json=_SHAPE_FINDER)
    status = authed_client.get("/api/v1/profile/onboarding-status").json()
    assert status["measurement_steps_completed"] == 4
    assert status["next_incomplete_step"] == "measurements_step_1"  # height


def test_patch_rejects_nothing_unknown_and_implausible(authed_client):
    for bad in (
        {},
        {"unit_system": "imperial"},  # no measurement in it
        {"neck_cm": 38.0},
        {"waist_cm": 500.0},
    ):
        r = authed_client.patch("/api/v1/profile/measurements", json=bad)
        assert r.status_code == 422, (bad, r.text)
    # Nothing was saved.
    assert authed_client.get("/api/v1/profile/measurements").status_code == 404


# ---------------------------------------------------------------------------
# Save progress
# ---------------------------------------------------------------------------


def test_save_progress_persists_last_step(authed_client):
    r = authed_client.post(
        "/api/v1/profile/save-progress",
        json={"last_completed_step": "measurements_step_4"},
    )
    assert r.status_code == 200


# ---------------------------------------------------------------------------
# Avatar upload
# ---------------------------------------------------------------------------

_TINY_PNG = (
    b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR\x00\x00\x00\x01\x00\x00\x00\x01"
    b"\x08\x06\x00\x00\x00\x1f\x15\xc4\x89\x00\x00\x00\rIDATx\x9cc\xfc\xcf"
    b"\xc0\x00\x00\x00\x05\x00\x01\xa5\x86\x82\x16\x00\x00\x00\x00IEND\xaeB`\x82"
)


def test_avatar_upload_sets_url_and_surfaces_on_me(authed_client):
    r = authed_client.post(
        "/api/v1/profile/avatar/upload",
        files={"file": ("me.png", _TINY_PNG, "image/png")},
    )
    assert r.status_code == 200, r.text
    url = r.json()["avatar_url"]
    assert url and url.endswith(".png")
    # Round-trips on /users/me (proves it persisted to the profile row).
    me = authed_client.get("/api/v1/users/me")
    assert me.json()["avatar_url"] == url


def test_avatar_upload_rejects_unsupported_type(authed_client):
    r = authed_client.post(
        "/api/v1/profile/avatar/upload",
        files={"file": ("me.gif", b"GIF89a", "image/gif")},
    )
    assert r.status_code == 415
