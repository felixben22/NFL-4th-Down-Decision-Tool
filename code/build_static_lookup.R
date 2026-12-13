user_lib <- file.path(Sys.getenv("LOCALAPPDATA"), "R", "win-library", "4.6")
.libPaths(c(user_lib, .libPaths()))
suppressPackageStartupMessages({ library(nfl4th); library(dplyr); library(jsonlite); library(arrow) })
options(nflreadr.prefer = "parquet")

seasons <- 2014:2025
yardline_centers <- c(100, 85, 70, 55, 50, 45, 40, 35, 30, 25, 20, 15, 10, 5, 1)
score_centers <- c(-21, -14, -7, -3, -2, -1, 0, 1, 2, 3, 7, 14, 21)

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
  sp = 0, runoff = 0, end_of_half = 0, home_receive_2h_ko = 0,
  elapsed_share = (3600 - game_seconds_remaining) / 3600, spread_time = posteam_spread * exp(-4 * elapsed_share),
  Diff_Time_Ratio = ifelse(home_possession == 1, score_differential, -score_differential) / exp(-4 * elapsed_share),
  home_score_differential = ifelse(home_possession == 1, score_differential, -score_differential), home_posteam = home_possession,
  home_yardline_100 = ifelse(home_possession == 1, yardline_100, 100 - yardline_100), home_ep = 0, original_posteam = posteam
) %>% select(-any_of(c("go_boost", "go_wp", "punt_wp", "fg_wp", "boot_pct", "boot_go_pct", "go_boost_lo", "go_boost_hi")))

make_bins <- function(data) {
  data %>% mutate(
    quarter_bin = 4,
    fourth_time_bin = ifelse(quarter_seconds_remaining < 120, floor(quarter_seconds_remaining / 30), 4 + floor((quarter_seconds_remaining - 120) / 120)),
    score_bin = pmax(-21, pmin(21, ifelse(score_differential >= -3 & score_differential <= 3, score_differential, 7 * round(score_differential / 7)))),
    yardline_bin = vapply(yardline_100, function(value) yardline_centers[which.min(abs(yardline_centers - value))], numeric(1)),
    distance_bin = pmin(11, pmax(1, ydstogo))
  )
}

observed_counts <- make_bins(source_pbp) %>% count(quarter_bin, fourth_time_bin, score_bin, yardline_bin, distance_bin, name = "n")

# Create every possible combination, including combinations with no historical play.
grid <- expand.grid(quarter_bin = 4, fourth_time_bin = 0:10, score_bin = score_centers, yardline_bin = yardline_centers, distance_bin = 1:11)
rows <- source_pbp[rep(1, nrow(grid)), ]
quarter_seconds <- ifelse(grid$fourth_time_bin < 4, grid$fourth_time_bin * 30 + 15, 120 + (grid$fourth_time_bin - 4) * 120 + 60)
rows <- rows %>% mutate(
  home_team = "BUF", away_team = "ARI", posteam = "BUF", defteam = "ARI", season = 2024,
  down = 4, qtr = 4, ydstogo = grid$distance_bin, yardline_100 = grid$yardline_bin, score_differential = grid$score_bin,
  quarter_seconds_remaining = quarter_seconds, half_seconds_remaining = quarter_seconds, game_seconds_remaining = quarter_seconds,
  posteam_timeouts_remaining = 3, defteam_timeouts_remaining = 3, home_timeouts_remaining = 3, away_timeouts_remaining = 3,
  spread_line = 0, total_line = 45, home_total = 22.5, away_total = 22.5, posteam_spread = 0, posteam_total = 22.5,
  era3 = 0, era4 = 1, model_roof = "outdoors", outdoors = 1, retractable = 0, dome = 0, roof = "outdoors",
  fg_model_roof = factor("11", levels = c("00", "01", "10", "11")), sp = 0, runoff = 0, end_of_half = 0, home_receive_2h_ko = 0,
  elapsed_share = (3600 - game_seconds_remaining) / 3600, spread_time = 0, Diff_Time_Ratio = score_differential / exp(-4 * elapsed_share),
  home_score_differential = score_differential, home_posteam = 1, home_yardline_100 = yardline_100, home_ep = 0, original_posteam = "BUF"
)
outcomes <- nfl4th:::add_probs(rows) %>% transmute(
  go_wp, punt_wp, fg_wp, go_boost = 100 * (go_wp - pmax(punt_wp, fg_wp)), first_down_prob, wp_fail, wp_succeed, fg_make_prob, make_fg_wp, miss_fg_wp
)
lookup <- bind_cols(grid, outcomes) %>% left_join(observed_counts, by = c("quarter_bin", "fourth_time_bin", "score_bin", "yardline_bin", "distance_bin")) %>% mutate(n = ifelse(is.na(n), 0L, n))

history <- bind_rows(lapply(1999:2025, function(season) {
  read_parquet(file.path("data", "pbp", paste0("play_by_play_", season, ".parquet")), col_select = c("season", "season_type", "down", "qtr", "posteam", "home_team", "away_team", "yardline_100", "ydstogo", "score_differential", "quarter_seconds_remaining", "spread_line", "total_line", "roof", "game_date", "week", "game_id", "play_id", "defteam", "play_type_nfl", "desc"))
})) %>% filter(down == 4, qtr == 4, !is.na(posteam), is.finite(yardline_100)) %>% mutate(
  quarter_bin = 4, fourth_time_bin = ifelse(quarter_seconds_remaining < 120, floor(quarter_seconds_remaining / 30), 4 + floor((quarter_seconds_remaining - 120) / 120)),
  score_bin = pmax(-21, pmin(21, ifelse(score_differential >= -3 & score_differential <= 3, score_differential, 7 * round(score_differential / 7)))),
  yardline_bin = vapply(yardline_100, function(value) yardline_centers[which.min(abs(yardline_centers - value))], numeric(1)), distance_bin = pmin(11, pmax(1, ydstogo)),
  action = case_when(play_type_nfl == "PUNT" ~ "Punt", play_type_nfl == "FIELD_GOAL" ~ "Field goal", play_type_nfl %in% c("PASS", "RUSH", "SACK", "INTERCEPTION") ~ "Go for it", TRUE ~ "Other")
)
bin_plays <- history %>% select(quarter_bin, fourth_time_bin, score_bin, yardline_bin, distance_bin, season, game_date, week, game_id, play_id, posteam, defteam, play_type_nfl, action, desc, ydstogo, yardline_100, score_differential)

dir.create("docs", showWarnings = FALSE)
write_json(lookup, "docs/nfl4th_lookup.json", dataframe = "rows", auto_unbox = TRUE, na = "null", digits = 6)
write_json(bin_plays, "docs/nfl4th_bin_plays.json", dataframe = "rows", auto_unbox = TRUE, na = "null", digits = 6)
cat("Wrote", nrow(lookup), "complete bins from", nrow(source_pbp), "modeled plays and", nrow(history), "historical plays.\n")
