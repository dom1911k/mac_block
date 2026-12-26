// Copied from contract/rules.json, so the numbers are part of the program. A test checks that both are the same.
let contractRulesJSON = #"""
{
  "contract": 1,
  "protocol": {
    "day_start": "04:00",
    "day_least_h": 20,
    "claim_check_s": 5,
    "claim_valid_s": 180,
    "beat_s": 60,
    "own_gap_s": 120,
    "release_s": 180,
    "keep_days": 7
  },
  "rules": {
    "aimless_min":            { "value": 20, "looser": "more", "limit": 60, "shared": true },
    "share_min":              { "value": 10, "looser": "more", "limit": 60, "shared": true },
    "marketplaces_min":       { "value": 20, "looser": "more", "limit": 45, "shared": true },
    "chess_min":              { "value": 60, "looser": "more", "limit": 120, "shared": true },
    "claude_min":             { "value": 180, "looser": "more", "limit": 360, "shared": true },
    "last_start":             { "value": "22:30", "looser": "more", "limit": "23:30", "shared": true },
    "sit_min":                { "value": 12, "looser": "less", "limit": 5, "shared": true },
    "visit_phone_min":        { "value": 5, "looser": "more", "limit": 15, "shared": true },
    "visit_computer_min":     { "value": 20, "looser": "more", "limit": 45, "shared": true },
    "loosening_h":            { "value": 24, "looser": "less", "limit": 24, "shared": true },

    "evening_from":           { "value": "17:00", "looser": "less" },
    "visit_waits_s":          { "value": [10, 10, 10, 60, 60, 180, 180, 600], "looser": "less" },
    "offline_visit_wait_s":   { "value": 60, "looser": "less" },
    "purpose_words":          { "value": 3, "looser": "less" },
    "reason_chars":           { "value": 12, "looser": "less" },
    "exception_min":          { "value": 5, "looser": "more" },
    "exception_waits_s":      { "value": [60, 180, 600, 1200], "looser": "less" },
    "exception_late_from":    { "value": "20:00", "looser": "more" },
    "exception_least_wait_s": { "value": 300, "looser": "less" },
    "urgent_phone_min":       { "value": 10, "looser": "more" },
    "urgent_computer_min":    { "value": 20, "looser": "more" },
    "urgent_waits_s":         { "value": [0, 0, 0, 30], "looser": "less" },
    "payment_page_min":       { "value": 5, "looser": "more" },

    "computers_close":        { "value": "23:00", "looser": "more" },
    "computers_open":         { "value": "06:00", "looser": "less" },
    "reselling_weekday":      { "value": 7, "looser": "any" },
    "reselling_from":         { "value": "10:00", "looser": "less" },
    "reselling_to":           { "value": "18:00", "looser": "more" },
    "japanese_visit_min":     { "value": 60, "looser": "more" },
    "claude_visit_min":       { "value": 45, "looser": "more" },
    "mail_visit_min":         { "value": 30, "looser": "more" },
    "book_visit_min":         { "value": 15, "looser": "more" },
    "book_per_day":           { "value": 2, "looser": "more" },
    "bass_check_visit_min":   { "value": 20, "looser": "more" },
    "bass_check_per_day":     { "value": 2, "looser": "more" },

    "plan_ahead_h":           { "value": 24, "looser": "less" },
    "plan_least_min":         { "value": 30, "looser": "less" },
    "plan_most_min":          { "value": 90, "looser": "more" },
    "film_most_min":          { "value": 180, "looser": "more" },
    "plan_slip_min":          { "value": 120, "looser": "more" },
    "plans_per_day":          { "value": 1, "looser": "more" },
    "plans_per_week":         { "value": 3, "looser": "more" },

    "guarding":               { "value": true, "looser": "less" },

    "closed":                 { "value": [], "looser": "removed", "shared": true },
    "door_places":            { "value": [], "looser": "added", "shared": true },
    "tools":                  { "value": [], "looser": "added", "shared": true },
    "tab_places":             { "value": [], "looser": "added" },

    "door_devices": {
      "looser": "added",
      "value": [
        "aimless:mac", "aimless:pc", "aimless:phone",
        "bass_check:pc",
        "book:mac",
        "chess:mac", "chess:phone",
        "claude:mac", "claude:pc",
        "exception:mac", "exception:pc", "exception:phone",
        "japanese:mac", "japanese:pc",
        "mail:mac", "mail:pc", "mail:phone",
        "marketplaces:phone",
        "mistake:mac", "mistake:pc", "mistake:phone",
        "planned:mac", "planned:pc", "planned:phone",
        "reselling:mac", "reselling:phone",
        "something_else:mac", "something_else:pc", "something_else:phone",
        "urgent:mac", "urgent:pc", "urgent:phone"
      ]
    },
    "side_doors":             { "value": ["planned:claude"], "looser": "added" },
    "door_opens": {
      "looser": "added",
      "value": [
        "aimless:aimless", "aimless:streaming",
        "bass_check:bass_check",
        "book:book",
        "chess:chess",
        "claude:claude",
        "exception:aimless", "exception:streaming",
        "japanese:japanese",
        "mail:mail",
        "marketplaces:marketplace",
        "mistake:program", "mistake:shopping",
        "planned:book", "planned:japanese", "planned:mail", "planned:shopping", "planned:streaming", "planned:web",
        "reselling:marketplace", "reselling:shopping",
        "something_else:book", "something_else:japanese", "something_else:mail", "something_else:shopping", "something_else:web",
        "urgent:book", "urgent:claude", "urgent:japanese", "urgent:mail", "urgent:marketplace", "urgent:program", "urgent:shopping", "urgent:web"
      ]
    }
  }
}

"""#
