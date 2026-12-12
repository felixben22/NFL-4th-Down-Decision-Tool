user_lib <- file.path(Sys.getenv("LOCALAPPDATA"), "R", "win-library", "4.6")
.libPaths(c(user_lib, .libPaths()))

suppressPackageStartupMessages({
  library(shiny)
  library(arrow)
  library(dplyr)
  library(nfl4th)
})

# Use a local nflverse row as a schema template, then replace it with user input.
# This keeps the calculator offline after the project data has been downloaded.
template_file <- file.path("data", "pbp", "play_by_play_2024.parquet")
if (!file.exists(template_file)) {
  stop("Missing data file. Run: Rscript code/download_pbp.R 2024 2024")
}
template <- read_parquet(template_file) %>%
  filter(!is.na(posteam), down == 4) %>%
  slice(1)

roof_encoding <- function(roof, season) {
  fg_roof <- if (roof == "outdoors") 1 else 0
  fg_era <- if (season >= 2020) 1 else 0
  paste0(fg_roof, fg_era)
}

calculate_situation <- function(x) {
  x$quarter <- as.numeric(x$quarter)
  x$season <- as.numeric(x$season)
  offense_is_home <- x$possession == "Home"
  posteam <- if (offense_is_home) x$home_team else x$away_team
  defteam <- if (offense_is_home) x$away_team else x$home_team
  quarter_seconds <- x$quarter_minutes * 60 + x$quarter_seconds
  game_seconds <- if (x$quarter <= 2) quarter_seconds + 1800 else quarter_seconds
  half_seconds <- if (x$quarter %% 2 == 1) quarter_seconds + 900 else quarter_seconds
  home_score_diff <- if (offense_is_home) x$score_diff else -x$score_diff
  spread_for_offense <- if (offense_is_home) x$spread_line else -x$spread_line
  home_total <- (x$total_line + x$spread_line) / 2
  away_total <- (x$total_line - x$spread_line) / 2
  model_roof <- if (x$roof == "dome") "dome" else if (x$roof == "retractable") "retractable" else "outdoors"

  row <- template %>% mutate(
    home_team = x$home_team,
    away_team = x$away_team,
    posteam = posteam,
    defteam = defteam,
    down = 4,
    ydstogo = x$yards_to_go,
    yardline_100 = x$yardline_100,
    score_differential = x$score_diff,
    qtr = x$quarter,
    quarter_seconds_remaining = quarter_seconds,
    half_seconds_remaining = half_seconds,
    game_seconds_remaining = game_seconds,
    posteam_timeouts_remaining = x$offense_timeouts,
    defteam_timeouts_remaining = x$defense_timeouts,
    home_timeouts_remaining = if (offense_is_home) x$offense_timeouts else x$defense_timeouts,
    away_timeouts_remaining = if (offense_is_home) x$defense_timeouts else x$offense_timeouts,
    spread_line = x$spread_line,
    total_line = x$total_line,
    home_total = home_total,
    away_total = away_total,
    posteam_spread = spread_for_offense,
    posteam_total = if (offense_is_home) home_total else away_total,
    era3 = as.integer(x$season >= 2014 & x$season <= 2017),
    era4 = as.integer(x$season > 2017),
    outdoors = as.integer(model_roof == "outdoors"),
    retractable = as.integer(model_roof == "retractable"),
    dome = as.integer(model_roof == "dome"),
    roof = model_roof,
    fg_model_roof = roof_encoding(model_roof, x$season),
    sp = 0,
    runoff = 0,
    home_receive_2h_ko = if (x$quarter <= 2) as.integer(x$possession_receives_second_half) else 0,
    end_of_half = 0,
    elapsed_share = (3600 - game_seconds) / 3600,
    spread_time = spread_for_offense * exp(-4 * (3600 - game_seconds) / 3600),
    Diff_Time_Ratio = home_score_diff / exp(-4 * (3600 - game_seconds) / 3600),
    home_score_differential = home_score_diff,
    home_posteam = as.integer(offense_is_home),
    home_yardline_100 = if (offense_is_home) x$yardline_100 else 100 - x$yardline_100,
    home_ep = 0,
    original_posteam = posteam
  )

  result <- nfl4th:::add_probs(row)
  result %>%
    transmute(
      go_wp = go_wp,
      punt_wp = punt_wp,
      fg_wp = fg_wp,
      go_boost = 100 * (go_wp - pmax(punt_wp, fg_wp)),
      first_down_prob = first_down_prob,
      wp_fail = wp_fail,
      wp_succeed = wp_succeed,
      fg_make_prob = fg_make_prob,
      make_fg_wp = make_fg_wp,
      miss_fg_wp = miss_fg_wp
    )
}

percent <- function(value) sprintf("%.1f%%", 100 * value)
number <- function(value) sprintf("%.1f", value)

ui <- fluidPage(
  tags$head(tags$style(HTML(".metric { background:#f5f7fa; border-radius:8px; padding:14px; margin-bottom:12px; } .metric h4 { margin-top:0; color:#52606d; } .metric .value { font-size:25px; font-weight:700; } .recommendation { padding:18px; border-radius:8px; background:#e8f5e9; margin:15px 0; }"))),
  titlePanel("NFL 4th-Down Decision Calculator"),
  sidebarLayout(
    sidebarPanel(
      h4("Game situation"),
      textInput("home_team", "Home team", "BUF"),
      textInput("away_team", "Away team", "ARI"),
      selectInput("possession", "Possession", c("Home", "Away")),
      numericInput("season", "Season", 2024, min = 2014, max = 2100, step = 1),
      selectInput("quarter", "Quarter", c("1" = 1, "2" = 2, "3" = 3, "4" = 4), selected = 2),
      numericInput("quarter_minutes", "Minutes left in quarter", 10, min = 0, max = 15, step = 1),
      numericInput("quarter_seconds", "Additional seconds", 0, min = 0, max = 59, step = 1),
      numericInput("score_diff", "Possession team's score differential", 0, min = -60, max = 60, step = 1),
      numericInput("yardline_100", "Yards from opponent goal line", 45, min = 1, max = 99, step = 1),
      numericInput("yards_to_go", "Yards to go", 2, min = 1, max = 99, step = 1),
      numericInput("offense_timeouts", "Offense timeouts", 3, min = 0, max = 3, step = 1),
      numericInput("defense_timeouts", "Defense timeouts", 3, min = 0, max = 3, step = 1),
      checkboxInput("possession_receives_second_half", "Possession team receives second-half kickoff", FALSE),
      selectInput("roof", "Stadium", c("Outdoors" = "outdoors", "Dome" = "dome", "Retractable roof" = "retractable")),
      h4("Pregame market inputs"),
      numericInput("spread_line", "Home-team spread", 0, min = -30, max = 30, step = 0.5),
      numericInput("total_line", "Over/under total", 43, min = 20, max = 80, step = 0.5),
      actionButton("calculate", "Calculate", class = "btn-primary")
    ),
    mainPanel(
      uiOutput("recommendation"),
      h3("Win-probability calculations"),
      fluidRow(
        column(4, div(class = "metric", h4("Go for it"), div(class = "value", textOutput("go_wp")))),
        column(4, div(class = "metric", h4("Punt"), div(class = "value", textOutput("punt_wp")))),
        column(4, div(class = "metric", h4("Field goal"), div(class = "value", textOutput("fg_wp"))))
      ),
      h3("Supporting calculations"),
      tableOutput("details"),
      p(em("These are model estimates from nfl4th/nflfastR, not guarantees. The pregame spread and total influence the results."))
    )
  )
)

server <- function(input, output, session) {
  result <- eventReactive(input$calculate, {
    req(input$home_team, input$away_team)
    calculate_situation(as.list(input))
  }, ignoreNULL = FALSE)

  output$recommendation <- renderUI({
    r <- result()
    values <- c("Go for it" = r$go_wp, Punt = r$punt_wp, "Field goal" = r$fg_wp)
    ordered <- sort(values, decreasing = TRUE)
    best <- names(ordered)[1]
    margin <- ordered[1] - ordered[2]
    div(class = "recommendation", h3(paste("Model recommendation:", best)), p(paste0("Lead over the next-best option: ", number(margin * 100), " percentage points.")))
  })
  output$go_wp <- renderText(percent(result()$go_wp))
  output$punt_wp <- renderText(percent(result()$punt_wp))
  output$fg_wp <- renderText(percent(result()$fg_wp))
  output$details <- renderTable({
    r <- result()
    data.frame(
      Calculation = c("Go-for-it boost vs. best alternative", "First-down probability", "Win probability if conversion fails", "Win probability if conversion succeeds", "Field-goal make probability", "Win probability if field goal is made", "Win probability if field goal is missed"),
      Value = c(paste0(number(r$go_boost), " percentage points"), percent(r$first_down_prob), percent(r$wp_fail), percent(r$wp_succeed), percent(r$fg_make_prob), percent(r$make_fg_wp), percent(r$miss_fg_wp)),
      check.names = FALSE
    )
  }, striped = TRUE, bordered = TRUE, hover = TRUE)
}

shinyApp(ui, server)
