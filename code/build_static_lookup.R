user_lib <- file.path(Sys.getenv("LOCALAPPDATA"), "R", "win-library", "4.6")
.libPaths(c(user_lib, .libPaths()))
suppressPackageStartupMessages({ library(nfl4th); library(dplyr); library(jsonlite); library(arrow) })
options(nflreadr.prefer = "parquet")

seasons <- 2014:2025
yardline_centers <- c(100, 85, 70, 55, 50, 45, 40, 35, 30, 25, 20, 15, 10, 5, 1)
source_pbp <- bind_rows(lapply(seasons, function(season) load_4th_pbp(season, fast = TRUE))) %>%
  filter(down == 4, !is.na(posteam), qtr == 4) %>%
  filter(is.finite(spread_line), is.finite(total_line), is.finite(ydstogo), is.finite(yardline_100))

offense_is_home <- source_pbp$posteam == source_pbp$home_team
source_pbp <- source_pbp %>% mutate(
  home_possession = as.integer(offense_is_home), posteam_spread = ifelse(home_possession == 1, spread_line, -spread_line),
  home_total = (total_line + spread_line) / 2, away_total = (total_line - spread_line) / 2,
  posteam_total = ifelse(home_possession == 1, home_total, away_total),
  era3 = as.integer(season >= 2014 & season <= 2017), era4 = as.integer(season > 2017),
  model_roof = case_when(roof == "dome" ~ "dome", roof %in% c("retractable", "open", "closed") ~ "retractable", TRUE ~ "outdoors"),
  outdoors = as.integer(model_roof == "outdoors"), retractable = as.integer(model_roof == "retractable"), dome = as.integer(model_roof == "dome"), roof = model_roof,
  fg_model_roof = as.factor(paste0(as.integer(model_roof == "outdoors"), as.integer(season >= 2020))),
  sp = 0, runoff = 0, end_of_half = 0,
  home_receive_2h_ko = ifelse(qtr <= 2 & home_opening_kickoff == 1, -1, ifelse(qtr <= 2 & home_opening_kickoff == 0, 1, 0)),
  elapsed_share = (3600 - game_seconds_remaining) / 3600, spread_time = posteam_spread * exp(-4 * elapsed_share),
  Diff_Time_Ratio = ifelse(home_possession == 1, score_differential, -score_differential) / exp(-4 * elapsed_share),
  home_score_differential = ifelse(home_possession == 1, score_differential, -score_differential), home_posteam = home_possession,
  home_yardline_100 = ifelse(home_possession == 1, yardline_100, 100 - yardline_100), home_ep = 0, original_posteam = posteam
) %>% select(-any_of(c("go_boost", "go_wp", "punt_wp", "fg_wp", "boot_pct", "boot_go_pct", "go_boost_lo", "go_boost_hi")))

modeled_pbp <- nfl4th:::add_probs(source_pbp) %>% mutate(
  quarter_bin = 4, fourth_time_bin = ifelse(quarter_seconds_remaining < 120, floor(quarter_seconds_remaining / 30), 4 + floor((quarter_seconds_remaining - 120) / 120)),
  score_bin = pmax(-21, pmin(21, ifelse(score_differential >= -3 & score_differential <= 3, score_differential, 7 * round(score_differential / 7)))),
  yardline_bin = vapply(yardline_100, function(value) yardline_centers[which.min(abs(yardline_centers - value))], numeric(1)), distance_bin = pmin(11, pmax(1, ydstogo)),
  spread_bin = pmax(-14, pmin(14, 3 * round(posteam_spread / 3))), total_bin = 5 * round(total_line / 5), roof_bin = model_roof,
  action = case_when(play_type_nfl == "PUNT" ~ "Punt", play_type_nfl == "FIELD_GOAL" ~ "Field goal", play_type_nfl %in% c("PASS", "RUSH", "SACK", "INTERCEPTION") ~ "Go for it", TRUE ~ "Other")
)

lookup <- modeled_pbp %>% group_by(quarter_bin, fourth_time_bin, score_bin, yardline_bin, distance_bin) %>% summarise(
  n = n(), go_wp = mean(go_wp, na.rm = TRUE), punt_wp = mean(punt_wp, na.rm = TRUE), fg_wp = mean(fg_wp, na.rm = TRUE),
  go_boost = mean(100 * (go_wp - pmax(punt_wp, fg_wp)), na.rm = TRUE), first_down_prob = mean(first_down_prob, na.rm = TRUE),
  wp_fail = mean(wp_fail, na.rm = TRUE), wp_succeed = mean(wp_succeed, na.rm = TRUE), fg_make_prob = mean(fg_make_prob, na.rm = TRUE),
  make_fg_wp = mean(make_fg_wp, na.rm = TRUE), miss_fg_wp = mean(miss_fg_wp, na.rm = TRUE), .groups = "drop") %>%
  mutate(across(where(is.numeric), ~ ifelse(is.nan(.x), NA, .x)))

history <- bind_rows(lapply(1999:2025, function(season) {
  read_parquet(file.path("data", "pbp", paste0("play_by_play_", season, ".parquet")), col_select = c("season", "season_type", "down", "qtr", "posteam", "home_team", "away_team", "yardline_100", "ydstogo", "score_differential", "quarter_seconds_remaining", "spread_line", "total_line", "roof", "game_date", "week", "game_id", "play_id", "defteam", "play_type_nfl", "desc"))
})) %>%
  filter(down == 4, qtr == 4, !is.na(posteam), is.finite(yardline_100)) %>%
  mutate(
    quarter_bin = 4,
    fourth_time_bin = ifelse(quarter_seconds_remaining < 120, floor(quarter_seconds_remaining / 30), 4 + floor((quarter_seconds_remaining - 120) / 120)),
    score_bin = pmax(-21, pmin(21, ifelse(score_differential >= -3 & score_differential <= 3, score_differential, 7 * round(score_differential / 7)))),
    yardline_bin = vapply(yardline_100, function(value) yardline_centers[which.min(abs(yardline_centers - value))], numeric(1)),
    distance_bin = pmin(11, pmax(1, ydstogo)),
    posteam_spread = ifelse(posteam == home_team, spread_line, -spread_line),
    spread_bin = ifelse(is.finite(posteam_spread), pmax(-14, pmin(14, 3 * round(posteam_spread / 3))), NA),
    total_bin = ifelse(is.finite(total_line), 5 * round(total_line / 5), NA),
    roof_bin = case_when(roof == "dome" ~ "dome", roof %in% c("retractable", "open", "closed") ~ "retractable", TRUE ~ "outdoors"),
    action = case_when(play_type_nfl == "PUNT" ~ "Punt", play_type_nfl == "FIELD_GOAL" ~ "Field goal", play_type_nfl %in% c("PASS", "RUSH", "SACK", "INTERCEPTION") ~ "Go for it", TRUE ~ "Other")
  )
bin_plays <- history %>% select(quarter_bin, fourth_time_bin, score_bin, yardline_bin, distance_bin, spread_bin, total_bin, roof_bin, season, game_date, week, game_id, play_id, posteam, defteam, play_type_nfl, action, desc, ydstogo, yardline_100, score_differential)
dir.create("docs", showWarnings = FALSE)
write_json(lookup, "docs/nfl4th_lookup.json", dataframe = "rows", auto_unbox = TRUE, na = "null", digits = 6)
write_json(bin_plays, "docs/nfl4th_bin_plays.json", dataframe = "rows", auto_unbox = TRUE, na = "null", digits = 6)
cat("Wrote", nrow(lookup), "lookup bins from", nrow(modeled_pbp), "modeled plays across", paste(range(seasons), collapse = "-"), "and", nrow(history), "historical plays across 1999-2025.\n")
