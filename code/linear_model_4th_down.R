# Fit and test a linear probability model for fourth-quarter fourth-down win probability.
# Usage: Rscript code/linear_model_4th_down.R
# Or select seasons: Rscript code/linear_model_4th_down.R 2014 2015 2024

user_lib <- file.path(Sys.getenv("LOCALAPPDATA"), "R", "win-library", "4.6")
.libPaths(c(user_lib, .libPaths()))
suppressPackageStartupMessages({ library(arrow); library(dplyr) })

args <- commandArgs(trailingOnly = TRUE)
available_seasons <- as.integer(sub("play_by_play_([0-9]{4})\\.parquet", "\\1", basename(list.files(file.path("data", "pbp"), pattern = "^play_by_play_[0-9]{4}\\.parquet$", full.names = TRUE))))
if (!length(available_seasons)) stop("No play-by-play Parquet files found in data/pbp.")
seasons <- if (length(args) == 0) sort(available_seasons) else as.integer(args)
if (any(is.na(seasons))) stop("Season arguments must be numeric.")

read_season <- function(season) {
  file <- file.path("data", "pbp", paste0("play_by_play_", season, ".parquet"))
  if (!file.exists(file)) stop("Missing ", file, ". Run code/download_pbp.R first.")
  read_parquet(file, col_select = c("game_id", "play_id", "total_home_score", "total_away_score", "season_type", "down", "posteam", "qtr", "home_team", "away_team", "spread_line", "game_seconds_remaining", "score_differential", "yardline_100", "ydstogo", "posteam_timeouts_remaining", "defteam_timeouts_remaining", "roof", "total_line", "wp"))
}

pbp <- bind_rows(lapply(seasons, read_season))

final_scores <- pbp %>%
  group_by(game_id) %>%
  summarise(final_home_score = max(total_home_score, na.rm = TRUE), final_away_score = max(total_away_score, na.rm = TRUE), .groups = "drop") %>%
  mutate(final_home_score = ifelse(is.infinite(final_home_score), NA, final_home_score), final_away_score = ifelse(is.infinite(final_away_score), NA, final_away_score))

fourth <- pbp %>%
  filter(season_type == "REG", down == 4, !is.na(posteam), qtr == 4) %>%
  left_join(final_scores, by = "game_id") %>%
  mutate(
    home_possession = as.integer(posteam == home_team),
    posteam_spread = ifelse(home_possession == 1, spread_line, -spread_line),
    posteam_final_score = ifelse(home_possession == 1, final_home_score, final_away_score),
    defteam_final_score = ifelse(home_possession == 1, final_away_score, final_home_score),
    actual_win = as.integer(posteam_final_score > defteam_final_score),
    roof_group = case_when(roof == "dome" ~ "dome", roof %in% c("retractable", "open", "closed") ~ "retractable", TRUE ~ "outdoors"),
    roof_group = factor(roof_group),
    qtr = factor(qtr)
  ) %>%
  filter(is.finite(actual_win), is.finite(game_seconds_remaining), is.finite(score_differential), is.finite(yardline_100), is.finite(ydstogo), is.finite(posteam_timeouts_remaining), is.finite(defteam_timeouts_remaining), is.finite(posteam_spread), is.finite(total_line))

if (nrow(fourth) < 100) stop("Not enough usable fourth-down plays to fit the model.")

set.seed(310)
games <- unique(fourth$game_id)
test_games <- sample(games, size = max(1, floor(length(games) * 0.20)))
fourth <- fourth %>% mutate(data_split = ifelse(game_id %in% test_games, "test", "train"))
train <- filter(fourth, data_split == "train")
test <- filter(fourth, data_split == "test")

formula <- actual_win ~ game_seconds_remaining + score_differential + yardline_100 + ydstogo + posteam_timeouts_remaining + defteam_timeouts_remaining + home_possession + posteam_spread + total_line + roof_group
model <- lm(formula, data = train)

test <- test %>% mutate(predicted_win_probability = pmin(1, pmax(0, predict(model, newdata = test))), predicted_win = as.integer(predicted_win_probability >= 0.5))
rmse <- function(actual, predicted) sqrt(mean((actual - predicted)^2, na.rm = TRUE))
mae <- function(actual, predicted) mean(abs(actual - predicted), na.rm = TRUE)
brier <- function(actual, predicted) mean((actual - predicted)^2, na.rm = TRUE)
accuracy <- function(actual, predicted) mean(actual == predicted, na.rm = TRUE)

metrics <- bind_rows(
  data.frame(model = "Linear probability model", observations = nrow(test), rmse = rmse(test$actual_win, test$predicted_win_probability), mae = mae(test$actual_win, test$predicted_win_probability), brier_score = brier(test$actual_win, test$predicted_win_probability), classification_accuracy = accuracy(test$actual_win, test$predicted_win)),
  data.frame(model = "Always predict training win rate", observations = nrow(test), rmse = rmse(test$actual_win, mean(train$actual_win)), mae = mae(test$actual_win, mean(train$actual_win)), brier_score = brier(test$actual_win, mean(train$actual_win)), classification_accuracy = accuracy(test$actual_win, as.integer(mean(train$actual_win) >= 0.5)))
)
if ("wp" %in% names(test)) metrics <- bind_rows(metrics, data.frame(model = "nflfastR wp benchmark", observations = sum(is.finite(test$wp)), rmse = rmse(test$actual_win, test$wp), mae = mae(test$actual_win, test$wp), brier_score = brier(test$actual_win, test$wp), classification_accuracy = accuracy(test$actual_win, as.integer(test$wp >= 0.5))))

tag <- paste0("Q4_", paste(seasons, collapse = "_"))
dir.create("outputs", showWarnings = FALSE)
write.csv(metrics, file.path("outputs", paste0("linear_model_metrics_", tag, ".csv")), row.names = FALSE)
coefficient_table <- as.data.frame(summary(model)$coefficients)
coefficient_table$term <- rownames(coefficient_table)
rownames(coefficient_table) <- NULL
coefficient_table <- coefficient_table %>% select(term, estimate = Estimate, std_error = `Std. Error`, t_statistic = `t value`, p_value = `Pr(>|t|)`)
write.csv(coefficient_table, file.path("outputs", paste0("linear_model_coefficients_", tag, ".csv")), row.names = FALSE)
write.csv(test %>% select(game_id, play_id, posteam, qtr, game_seconds_remaining, score_differential, yardline_100, ydstogo, actual_win, predicted_win_probability, predicted_win), file.path("outputs", paste0("linear_model_predictions_", tag, ".csv")), row.names = FALSE)

cat("Fourth-down plays:", nrow(fourth), "\n")
cat("Training plays:", nrow(train), " Testing plays:", nrow(test), "\n")
cat("Training games:", length(unique(train$game_id)), " Testing games:", length(unique(test$game_id)), "\n\n")
print(metrics)
cat("\nModel summary:\n")
print(summary(model))
