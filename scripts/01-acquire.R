# Run from any directory: Rscript --vanilla path/to/scripts/01-acquire.R
# Network access is needed ONLY for this optional source-refresh script.
args <- commandArgs(trailingOnly = FALSE)
file_arg <- grep("^--file=", args, value = TRUE)
if (length(file_arg)) {
  script <- normalizePath(sub("^--file=", "", file_arg[[1]]))
  setwd(dirname(dirname(script)))
}
if (dir.exists("renv/library")) .libPaths(c(normalizePath("renv/library"), .libPaths()))
required <- c("httr2", "jsonlite", "digest")
missing <- required[!vapply(required, requireNamespace, logical(1), quietly = TRUE)]
if (length(missing)) stop("Install packages first: ", paste(missing, collapse = ", "))
cfg <- jsonlite::fromJSON("config.json")
raw_dir <- file.path("data", "raw")
dir.create(raw_dir, recursive = TRUE, showWarnings = FALSE)
if (file.exists(file.path(raw_dir, "manifest.json")) &&
    !"--refresh" %in% commandArgs(trailingOnly = TRUE)) {
  stop("Snapshots already exist. Use --refresh to deliberately replace them.")
}

fetch <- function(req) {
  req |>
    httr2::req_user_agent("DATA607-NYC-Heating-Academic-Project/1.0") |>
    httr2::req_timeout(90) |>
    httr2::req_retry(max_tries = 3) |>
    httr2::req_perform()
}
save_response <- function(resp, path) {
  writeBin(httr2::resp_body_raw(resp), path)
  list(file = path, request_url = httr2::resp_url(resp),
       retrieved_utc = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
       sha256 = digest::digest(file = path, algo = "sha256"))
}

# Socrata timestamps are local floating timestamps. The half-open interval
# includes all of April 30 without accidentally excluding late-night requests.
where <- sprintf(
  "created_date >= '%sT00:00:00' AND created_date < '%sT00:00:00' AND complaint_type='%s'",
  cfg$start_date, cfg$end_exclusive, cfg$complaint_type
)
base_url <- "https://data.cityofnewyork.us/resource/erm2-nwe9.json"
daily_req <- httr2::request(base_url) |>
  httr2::req_url_query(
    `$select` = paste("date_trunc_ymd(created_date) as day, borough,",
                      "count(distinct unique_key) as complaints"),
    `$where` = where,
    `$group` = "day, borough",
    `$order` = "day, borough",
    `$limit` = 10000
  )
daily_resp <- fetch(daily_req)
daily <- httr2::resp_body_json(daily_resp, simplifyVector = TRUE)
if (!is.data.frame(daily) || nrow(daily) == 0L || nrow(daily) >= 10000L ||
    !all(c("day", "complaints") %in% names(daily))) {
  stop("Unexpected or truncated NYC response; existing snapshots were not replaced.")
}
total_resp <- httr2::request(base_url) |>
  httr2::req_url_query(`$select` = "count(distinct unique_key) as total_requests",
                      `$where` = where) |>
  fetch()
total <- httr2::resp_body_json(total_resp, simplifyVector = TRUE)
stopifnot(sum(as.numeric(daily$complaints)) == as.numeric(total$total_requests))

# NOAA CSV is a second input format, not a CSV conversion of the 311 response.
weather_req <- httr2::request("https://www.ncei.noaa.gov/access/services/data/v1") |>
  httr2::req_url_query(
    dataset = "daily-summaries", stations = cfg$station,
    startDate = cfg$start_date, endDate = cfg$end_date,
    dataTypes = "TMAX,TMIN", units = "metric", format = "csv",
    includeAttributes = "true", includeStationName = "true"
  )
weather_resp <- fetch(weather_req)
weather_text <- httr2::resp_body_string(weather_resp)
if (!all(vapply(c("DATE", "TMAX", "TMIN"), grepl, logical(1),
                x = strsplit(weather_text, "\n", fixed = TRUE)[[1]][1], fixed = TRUE))) {
  stop("NOAA did not return the expected weather CSV; snapshots were not replaced.")
}

manifest <- list(
  description = "Frozen official source responses for the 2024-2025 heating-season analysis",
  period = list(start = cfg$start_date, end = cfg$end_date),
  nyc_filter = where,
  sources = list(
    nyc_daily = save_response(daily_resp, file.path(raw_dir, "nyc311-daily-borough.json")),
    nyc_total = save_response(total_resp, file.path(raw_dir, "nyc311-total.json")),
    noaa_weather = save_response(weather_resp, file.path(raw_dir, "noaa-central-park.csv"))
  )
)
jsonlite::write_json(manifest, file.path(raw_dir, "manifest.json"),
                     pretty = TRUE, auto_unbox = TRUE)
cat("Saved", nrow(daily), "daily/borough source rows representing",
    as.numeric(total$total_requests), "requests.\n")
cat("Run Rscript --vanilla scripts/02-build.R to rebuild and validate outputs.\n")

