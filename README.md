# NFL-4th-Down-Decision-Tool
Tool that determines whether or not to go for it on 4th down in the NFL

## nflverse setup

The local `data/pbp/` directory contains Parquet play-by-play files for seasons 1999–2026. The directory is intentionally ignored by Git because the archive is approximately 548 MB.

R 4.6.2 and the official `nflverse` package family are installed. To install the packages on another machine, run:

```r
Rscript code/install_nflverse.R
```

To download or update seasons, run:

```r
Rscript code/download_pbp.R 1999 2026
```

The downloader skips files that already exist.

To run the fourth-down analysis and create a CSV summary:

```r
Rscript code/analyze_nfl4th.R 2024
```

The result is written to `outputs/nfl4th_summary_2024.csv`. Multiple seasons can be supplied, for example `Rscript code/analyze_nfl4th.R 2022 2023 2024`.

## Linear regression test

To fit a linear probability model using fourth-quarter fourth-down plays from every locally downloaded season and test it against the actual game winner, run:

```r
Rscript code/linear_model_4th_down.R
```

The script holds out 20% of games for testing and writes metrics, coefficients, and test predictions under `outputs/`. It reports RMSE, MAE, Brier score, and classification accuracy, with the existing nflfastR `wp` value included as a benchmark. Specific seasons can still be supplied as arguments.

## Run the website

From the project directory, run:

```r
shiny::runApp()
```

Then open the local address printed by R. The app is in `app.R` and uses the downloaded 2024 Parquet file as a local data template while calculating the entered situation with the `nfl4th` models.

## GitHub Pages version

The static version is in `docs/index.html`. It uses `docs/nfl4th_lookup.json`, a lookup table generated from every usable fourth-quarter point from 2014–2025, so it can run on GitHub Pages without an R server. It displays the expected win probability for going, punting, and kicking, plus conversion/failure outcomes and field-goal make/miss outcomes. It also lists the actual 2014–2025 fourth-quarter plays in the selected game-state bin from `docs/nfl4th_bin_plays.json`. Yardline bins are 50–54, 55–69, 70–84, and 85–100 yards from the opponent’s goal line. Its time bins are two-minute fourth-quarter bins, and score bins are exact from -3 through 3, then seven-point bins through ±21. Enable GitHub Pages in repository settings with the `bento` branch and `/docs` folder.
