user_lib <- file.path(Sys.getenv("LOCALAPPDATA"), "R", "win-library", "4.6")
.libPaths(c(user_lib, .libPaths()))
suppressPackageStartupMessages({
  library(nfl4th)
  library(dplyr)
  library(jsonlite)
  library(arrow)
})
options(nflreadr.prefer = "parquet")

source_pbp <- load_4th_pbp(2024, fast = TRUE) %>%
  filter(down == 4, !is.na(posteam), season_type == "REG", qtr <= 4) %>%
  mutate(
    quarter_bin = qtr,
    fourth_time_bin = ifelse(qtr == 4, pmin(7, floor(quarter_seconds_remaining / 120)), 0),
    score_bin = pmax(-21, pmin(21, ifelse(score_differential >= -3 & score_differential <= 3, score_differential, 7 * round(score_differential / 7)))),
    yardline_bin = pmax(5, pmin(95, 5 * round(yardline_100 / 5))),
    distance_bin = pmin(11, pmax(1, ydstogo)),
    spread_bin = pmax(-14, pmin(14, 3 * round(ifelse(posteam == home_team, spread_line, -spread_line) / 3))),
    total_bin = 5 * round(total_line / 5),
    roof_bin = case_when(roof == "dome" ~ "dome", roof == "retractable" ~ "retractable", TRUE ~ "outdoors")
  ) %>%
  mutate(
    action = case_when(
      play_type_nfl == "PUNT" ~ "Punt",
      play_type_nfl == "FIELD_GOAL" ~ "Field goal",
      play_type_nfl %in% c("PASS", "RUSH", "SACK", "INTERCEPTION") ~ "Go for it",
      TRUE ~ "Other"
    )
  )

lookup <- source_pbp %>%
  group_by(quarter_bin, fourth_time_bin, score_bin, yardline_bin, distance_bin, spread_bin, total_bin, roof_bin) %>%
  summarise(
    n = n(),
    go_wp = mean(go_wp, na.rm = TRUE),
    punt_wp = mean(punt_wp, na.rm = TRUE),
    fg_wp = mean(fg_wp, na.rm = TRUE),
    go_boost = mean(go_boost, na.rm = TRUE),
    boot_pct = mean(boot_pct, na.rm = TRUE),
    boot_go_pct = mean(boot_go_pct, na.rm = TRUE),
    go_boost_lo = mean(go_boost_lo, na.rm = TRUE),
    go_boost_hi = mean(go_boost_hi, na.rm = TRUE),
    .groups = "drop"
  ) %>%
  mutate(across(where(is.numeric), ~ ifelse(is.nan(.x), NA, .x)))

# Recalculate outcome-level fields for representative points in each lookup bin.
raw <- read_parquet(file.path("data", "pbp", "play_by_play_2024.parquet"))
base <- raw %>% filter(!is.na(posteam), down == 4) %>% slice(1)
n <- nrow(lookup)
rows <- base[rep(1, n), ]
qtr <- lookup$quarter_bin
quarter_seconds <- ifelse(qtr == 4, lookup$fourth_time_bin * 120 + 60, 450)
game_seconds <- ifelse(qtr == 1, quarter_seconds + 2700, ifelse(qtr == 2, quarter_seconds + 1800, ifelse(qtr == 3, quarter_seconds + 900, quarter_seconds)))
model_roof <- lookup$roof_bin
rows <- rows %>% mutate(
  home_team = "BUF", away_team = "ARI", posteam = "BUF", defteam = "ARI",
  down = 4, ydstogo = lookup$distance_bin, yardline_100 = lookup$yardline_bin,
  score_differential = lookup$score_bin, qtr = qtr,
  quarter_seconds_remaining = quarter_seconds,
  half_seconds_remaining = ifelse(qtr %% 2 == 1, quarter_seconds + 900, quarter_seconds),
  game_seconds_remaining = game_seconds,
  posteam_timeouts_remaining = 3, defteam_timeouts_remaining = 3,
  home_timeouts_remaining = 3, away_timeouts_remaining = 3,
  spread_line = lookup$spread_bin, total_line = lookup$total_bin,
  home_total = (total_line + spread_line) / 2,
  away_total = (total_line - spread_line) / 2,
  posteam_spread = lookup$spread_bin, posteam_total = home_total,
  era3 = 0, era4 = 1, outdoors = as.integer(model_roof == "outdoors"),
  retractable = as.integer(model_roof == "retractable"), dome = as.integer(model_roof == "dome"),
  roof = model_roof, fg_model_roof = ifelse(model_roof == "outdoors", "11", "01"),
  sp = 0, runoff = 0, home_receive_2h_ko = 0, end_of_half = 0,
  elapsed_share = (3600 - game_seconds) / 3600,
  spread_time = lookup$spread_bin * exp(-4 * (3600 - game_seconds) / 3600),
  Diff_Time_Ratio = lookup$score_bin / exp(-4 * (3600 - game_seconds) / 3600),
  home_score_differential = lookup$score_bin, home_posteam = 1,
  home_yardline_100 = lookup$yardline_bin, home_ep = 0, original_posteam = "BUF"
)
outcomes <- nfl4th:::add_probs(rows) %>% transmute(
  first_down_prob, wp_fail, wp_succeed, fg_make_prob, make_fg_wp, miss_fg_wp
)
lookup <- bind_cols(lookup, outcomes)

bin_plays <- source_pbp %>%
  select(quarter_bin, fourth_time_bin, score_bin, yardline_bin, distance_bin, spread_bin, total_bin, roof_bin, game_date, week, game_id, play_id, posteam, defteam, play_type_nfl, action, desc, ydstogo, yardline_100, score_differential)

dir.create("docs", showWarnings = FALSE)
write_json(lookup, "docs/nfl4th_lookup.json", dataframe = "rows", auto_unbox = TRUE, na = "null", digits = 6)
write_json(bin_plays, "docs/nfl4th_bin_plays.json", dataframe = "rows", auto_unbox = TRUE, na = "null", digits = 6)
cat("Wrote", nrow(lookup), "lookup rows.\n")
