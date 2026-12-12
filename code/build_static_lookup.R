user_lib <- file.path(Sys.getenv("LOCALAPPDATA"), "R", "win-library", "4.6")
.libPaths(c(user_lib, .libPaths()))
suppressPackageStartupMessages({
  library(nfl4th)
  library(dplyr)
  library(jsonlite)
})
options(nflreadr.prefer = "parquet")

pbp <- load_4th_pbp(2024, fast = TRUE) %>%
  filter(down == 4, !is.na(posteam), season_type == "REG") %>%
  mutate(
    time_bin = pmax(0, pmin(6, floor(game_seconds_remaining / 600))),
    score_bin = pmax(-21, pmin(21, 7 * round(score_differential / 7))),
    yardline_bin = pmax(5, pmin(95, 5 * round(yardline_100 / 5))),
    distance_bin = pmin(11, pmax(1, ydstogo)),
    spread_bin = pmax(-14, pmin(14, 3 * round(ifelse(posteam == home_team, spread_line, -spread_line) / 3))),
    total_bin = 5 * round(total_line / 5),
    roof_bin = case_when(roof == "dome" ~ "dome", roof == "retractable" ~ "retractable", TRUE ~ "outdoors")
  ) %>%
  group_by(time_bin, score_bin, yardline_bin, distance_bin, spread_bin, total_bin, roof_bin) %>%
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

dir.create("docs", showWarnings = FALSE)
write_json(pbp, "docs/nfl4th_lookup.json", dataframe = "rows", auto_unbox = TRUE, na = "null", digits = 6)
cat("Wrote", nrow(pbp), "lookup rows.\n")
