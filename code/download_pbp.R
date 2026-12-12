# Download nflverse play-by-play data for the project.
# Usage: Rscript code/download_pbp.R [first_season] [last_season]

args <- commandArgs(trailingOnly = TRUE)
first_season <- if (length(args) >= 1) as.integer(args[[1]]) else 1999L
last_season <- if (length(args) >= 2) as.integer(args[[2]]) else as.integer(format(Sys.Date(), "%Y"))

if (!requireNamespace("nflreadr", quietly = TRUE)) {
  stop("Install nflverse first with: Rscript code/install_nflverse.R")
}

data_dir <- file.path("data", "pbp")
dir.create(data_dir, recursive = TRUE, showWarnings = FALSE)

for (season in first_season:last_season) {
  destination <- file.path(data_dir, paste0("play_by_play_", season, ".parquet"))
  if (file.exists(destination)) {
    message("Skipping existing ", destination)
    next
  }
  url <- paste0("https://github.com/nflverse/nflverse-data/releases/download/pbp/play_by_play_", season, ".parquet")
  message("Downloading ", season)
  download.file(url, destination, mode = "wb", quiet = FALSE)
}
