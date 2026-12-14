# All analysis functions read local snapshots. None performs a network request.
if (dir.exists("renv/library")) .libPaths(c(normalizePath("renv/library"), .libPaths()))
project_config <- function() jsonlite::fromJSON("config.json")

check <- function(condition, message) {
  if (!isTRUE(condition)) stop(message, call. = FALSE)
}

check_snapshots <- function() {
  manifest <- jsonlite::fromJSON("data/raw/manifest.json", simplifyVector = FALSE)
  for (s in manifest$sources) {
    check(file.exists(s$file), paste("Missing source snapshot:", s$file))
    actual <- digest::digest(file = s$file, algo = "sha256")
    check(identical(actual, s$sha256), paste("Source checksum mismatch:", s$file))
  }
  invisible(manifest)
}

load_and_clean <- function(cfg = project_config()) {
  check_snapshots()
  dates <- seq(as.Date(cfg$start_date), as.Date(cfg$end_date), by = "day")
  raw <- jsonlite::fromJSON("data/raw/nyc311-daily-borough.json")
  check(all(c("day", "borough", "complaints") %in% names(raw)),
        "311 source schema changed.")
  check(nrow(raw) < 10000L, "311 response may be truncated.")
  known <- c("BRONX", "BROOKLYN", "MANHATTAN", "QUEENS", "STATEN ISLAND")
  raw$borough <- toupper(trimws(raw$borough))
  raw$borough[is.na(raw$borough) | !raw$borough %in% known] <- "UNSPECIFIED"
  raw$date <- as.Date(substr(raw$day, 1, 10))
  raw$complaints <- as.numeric(raw$complaints)
  check(!anyNA(raw$date) && all(raw$date %in% dates), "311 dates are invalid.")
  check(!anyNA(raw$complaints) && all(raw$complaints >= 0 &
        raw$complaints == floor(raw$complaints)), "311 counts are invalid.")
  # Unknown borough spellings collapse into a single explicit category.
  grouped <- raw |>
    dplyr::group_by(date, borough) |>
    dplyr::summarise(complaints = sum(complaints), .groups = "drop")
  check(!anyDuplicated(grouped[c("date", "borough")]), "Duplicate date/borough keys.")
  boroughs <- sort(unique(c(known, grouped$borough)))
  grid <- expand.grid(date = dates, borough = boroughs, stringsAsFactors = FALSE)
  borough_daily <- dplyr::left_join(grid, grouped, by = c("date", "borough"),
                                   relationship = "one-to-one")
  # An absent group is zero only because the complete, validated source query
  # returned no requests for that date/borough. Missing weather stays missing.
  borough_daily$complaints[is.na(borough_daily$complaints)] <- 0
  borough_daily <- dplyr::arrange(borough_daily, date, borough)
  city <- borough_daily |>
    dplyr::group_by(date) |>
    dplyr::summarise(complaints = sum(complaints), .groups = "drop")
  total <- as.numeric(jsonlite::fromJSON("data/raw/nyc311-total.json")$total_requests)
  check(length(total) == 1L && sum(city$complaints) == total,
        "Daily counts do not reconcile with the independent total query.")

  weather_raw <- readr::read_csv("data/raw/noaa-central-park.csv",
                               col_types = readr::cols(.default = readr::col_character()),
                               show_col_types = FALSE)
  check(all(c("DATE", "STATION", "TMAX", "TMIN") %in% names(weather_raw)),
        "NOAA source schema changed.")
  check(all(weather_raw$STATION == cfg$station), "Unexpected weather station.")
  weather <- data.frame(
    date = as.Date(weather_raw$DATE),
    tmax_c = as.numeric(weather_raw$TMAX),
    tmin_c = as.numeric(weather_raw$TMIN)
  )
  check(!anyNA(weather$date) && all(weather$date %in% dates), "NOAA dates are invalid.")
  check(!anyDuplicated(weather$date), "Duplicate NOAA station/date observations.")
  # NOAA attributes are measurement flag, quality flag, source flag, observation
  # time. A nonblank second field means the observation failed a quality check.
  for (variable in c("TMAX", "TMIN")) {
    attr_col <- paste0(variable, "_ATTRIBUTES")
    if (attr_col %in% names(weather_raw)) {
      bad <- vapply(strsplit(ifelse(is.na(weather_raw[[attr_col]]), "",
                                   weather_raw[[attr_col]]), ",", fixed = TRUE),
                    function(x) length(x) >= 2L && nzchar(trimws(x[2])), logical(1))
      weather[[paste0(tolower(variable), "_c")]][bad] <- NA_real_
    }
  }
  check(all(weather$tmin_c <= weather$tmax_c | is.na(weather$tmin_c) |
              is.na(weather$tmax_c)), "Minimum temperature exceeds maximum.")
  weather$temp_mid_c <- (weather$tmax_c + weather$tmin_c) / 2
  city <- dplyr::left_join(city, weather, by = "date", relationship = "one-to-one")
  city$month <- format(city$date, "%Y-%m")
  city$weekday <- weekdays(city$date)
  # Local calendar dates are joined, without a UTC conversion of floating dates.
  check(nrow(city) == length(dates) && !anyDuplicated(city$date),
        "Citywide table does not have exactly one row per study date.")
  check(all(diff(city$date) == 1), "The analysis calendar has a gap.")
  coverage <- data.frame(
    check = c("Expected calendar days", "Observed weather dates",
              "Days with complete temperatures", "Missing temperature days",
              "311 source groups", "Reconciled 311 requests",
              "Requests with unspecified borough"),
    value = c(length(dates), nrow(weather), sum(complete.cases(city$temp_mid_c)),
              sum(is.na(city$temp_mid_c)), nrow(raw), total,
              sum(borough_daily$complaints[borough_daily$borough == "UNSPECIFIED"]))
  )
  list(city = city, borough_daily = borough_daily, coverage = coverage,
       raw_weather = weather_raw, total = total)
}

analyze <- function(data, cfg = project_config()) {
  city <- data$city
  complete <- complete.cases(city$temp_mid_c, city$complaints)
  check(sum(complete) >= 30, "Fewer than 30 complete analysis days.")
  rho <- stats::cor(city$temp_mid_c[complete], city$complaints[complete],
                    method = "spearman")
  # Resample paired observations in contiguous blocks. Keep missing-weather
  # dates in the sequence so removing them cannot create artificial adjacency.
  paired <- as.matrix(city[c("temp_mid_c", "complaints")])
  statistic <- function(x) {
    keep <- stats::complete.cases(x)
    stats::cor(x[keep, 1], x[keep, 2], method = "spearman")
  }
  intervals <- lapply(cfg$block_lengths, function(block) {
    set.seed(as.integer(cfg$bootstrap_seed + block))
    b <- boot::tsboot(paired, statistic = statistic,
                      R = cfg$bootstrap_replicates, l = block,
                      sim = "fixed", endcorr = TRUE)
    check(all(is.finite(b$t)), "A bootstrap replicate was undefined.")
    ci <- stats::quantile(b$t, c(0.025, 0.975), names = FALSE)
    data.frame(block_days = block, replicates = cfg$bootstrap_replicates,
               rho = rho, lower = ci[1], upper = ci[2])
  })
  intervals <- dplyr::bind_rows(intervals)
  # A month-centered rank correlation checks whether the seasonal transition
  # alone explains the pattern. This remains an observational sensitivity check.
  t_rank <- rank(city$temp_mid_c[complete], ties.method = "average")
  c_rank <- rank(city$complaints[complete], ties.method = "average")
  month <- factor(city$month[complete])
  adjusted_rho <- stats::cor(stats::residuals(stats::lm(t_rank ~ month)),
                              stats::residuals(stats::lm(c_rank ~ month)))
  city$temperature_band <- factor(
    ifelse(is.na(city$temp_mid_c), NA,
           ifelse(city$temp_mid_c < 5, "Below 5 C", "5 C or warmer")),
    levels = c("Below 5 C", "5 C or warmer")
  )
  bands <- city |>
    dplyr::filter(!is.na(temperature_band)) |>
    dplyr::group_by(temperature_band) |>
    dplyr::summarise(days = dplyr::n(), median_complaints = median(complaints),
                     mean_complaints = mean(complaints), .groups = "drop")
  borough_totals <- data$borough_daily |>
    dplyr::group_by(borough) |>
    dplyr::summarise(complaints = sum(complaints), .groups = "drop") |>
    dplyr::mutate(share_pct = 100 * complaints / sum(complaints)) |>
    dplyr::arrange(dplyr::desc(complaints))
  summary <- data.frame(
    days = nrow(city), complete_days = sum(complete), total_requests = data$total,
    daily_mean = mean(city$complaints), daily_median = median(city$complaints),
    daily_min = min(city$complaints), daily_max = max(city$complaints),
    temperature_min_c = min(city$temp_mid_c, na.rm = TRUE),
    temperature_max_c = max(city$temp_mid_c, na.rm = TRUE),
    spearman_rho = rho, month_adjusted_rank_correlation = adjusted_rho,
    complaint_lag1_acf = as.numeric(stats::acf(city$complaints, plot = FALSE)$acf[2])
  )
  list(city = city, intervals = intervals, bands = bands,
       borough_totals = borough_totals, summary = summary)
}

make_plots <- function(data, results) {
  navy <- "#18354A"
  teal <- "#087F8C"
  base <- ggplot2::theme_minimal(base_size = 12) +
    ggplot2::theme(panel.grid.minor = ggplot2::element_blank(),
                   plot.title = ggplot2::element_text(face = "bold", color = navy),
                   plot.subtitle = ggplot2::element_text(color = "#4B5563"),
                   plot.caption = ggplot2::element_text(hjust = 0),
                   axis.title = ggplot2::element_text(color = navy))
  city <- results$city
  distribution <- ggplot2::ggplot(city, ggplot2::aes(complaints)) +
    ggplot2::geom_histogram(bins = 25, fill = teal, color = "white") +
    ggplot2::labs(title = "Daily complaint volume varies widely",
                   x = "Citywide requests per day", y = "Number of days",
                   caption = "NYC 311: HEAT/HOT WATER, October 2024-April 2025") + base
  series <- dplyr::bind_rows(
    data.frame(date = city$date, value = city$complaints, measure = "311 requests per day"),
    data.frame(date = city$date, value = city$temp_mid_c, measure = "Temperature midpoint (C)")
  )
  timeline <- ggplot2::ggplot(series, ggplot2::aes(date, value)) +
    ggplot2::geom_line(color = teal, linewidth = 0.65, na.rm = TRUE) +
    ggplot2::facet_wrap(~measure, ncol = 1, scales = "free_y") +
    ggplot2::scale_x_date(date_breaks = "1 month", date_labels = "%b") +
    ggplot2::labs(title = "Compare complaint volume and temperature over time",
                   x = NULL, y = NULL,
                   caption = "Separate vertical scales; temperatures are (TMAX + TMIN) / 2.") + base
  scatter <- ggplot2::ggplot(city, ggplot2::aes(temp_mid_c, complaints)) +
    ggplot2::geom_point(color = teal, alpha = 0.65, size = 2) +
    ggplot2::labs(title = "Temperature and reported heating-service demand",
                   subtitle = sprintf("Spearman correlation: %.3f; each point is one day",
                                      results$summary$spearman_rho),
                   x = "Central Park temperature midpoint (C)", y = "Citywide requests per day",
                   caption = "Association within one season; this chart does not establish causation.") + base
  borough <- ggplot2::ggplot(results$borough_totals,
                              ggplot2::aes(reorder(borough, complaints), complaints)) +
    ggplot2::geom_col(fill = navy, width = 0.65) +
    ggplot2::coord_flip() +
    ggplot2::scale_y_continuous(labels = function(x) format(x, big.mark = ",", scientific = FALSE)) +
    ggplot2::labs(title = "Reported volume differs across boroughs", x = NULL,
                   y = "Total requests during the study period",
                   caption = "Counts are not adjusted for population, housing stock, or repeat requests.") + base
  uncertainty <- ggplot2::ggplot(results$intervals,
                                  ggplot2::aes(rho, factor(block_days))) +
    ggplot2::geom_vline(xintercept = 0, linetype = "dashed", color = "#9CA3AF") +
    ggplot2::geom_segment(ggplot2::aes(x = lower, xend = upper,
                                       yend = factor(block_days)), color = teal, linewidth = 1.2) +
    ggplot2::geom_point(size = 3, color = navy) +
    ggplot2::labs(title = "Explore uncertainty using contiguous blocks of days",
                   x = "Spearman correlation and 95% percentile interval",
                   y = "Block length (days)",
                   caption = "2,000 resamples per block length. Seasonal nonstationarity limits interval interpretation.") + base
  list(distribution = distribution, timeline = timeline, scatter = scatter,
       borough = borough, uncertainty = uncertainty)
}

run_project <- function(write_outputs = TRUE) {
  cfg <- project_config()
  data <- load_and_clean(cfg)
  results <- analyze(data, cfg)
  plots <- make_plots(data, results)
  if (write_outputs) {
    dir.create("data/processed", recursive = TRUE, showWarnings = FALSE)
    dir.create("outputs/figures", recursive = TRUE, showWarnings = FALSE)
    readr::write_csv(results$city, "data/processed/daily-analysis.csv")
    readr::write_csv(data$borough_daily, "data/processed/daily-borough-counts.csv")
    readr::write_csv(data$coverage, "outputs/data-quality.csv")
    readr::write_csv(results$summary, "outputs/summary.csv")
    readr::write_csv(results$intervals, "outputs/bootstrap-intervals.csv")
    readr::write_csv(results$bands, "outputs/temperature-bands.csv")
    readr::write_csv(results$borough_totals, "outputs/borough-totals.csv")
    for (name in names(plots)) {
      ggplot2::ggsave(file.path("outputs/figures", paste0(name, ".png")),
                       plots[[name]], width = 9, height = if (name == "timeline") 6 else 5,
                       dpi = 160, bg = "white")
    }
    writeLines(capture.output(sessionInfo()), "outputs/session-info.txt")
  }
  list(config = cfg, data = data, results = results, plots = plots)
}
