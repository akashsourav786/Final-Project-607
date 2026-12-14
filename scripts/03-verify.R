# Validate reproducibility against the committed output tables.
args <- commandArgs(trailingOnly = FALSE)
file_arg <- grep("^--file=", args, value = TRUE)
if (length(file_arg)) {
  script <- normalizePath(sub("^--file=", "", file_arg[[1]]))
  setwd(dirname(dirname(script)))
}
source("R/pipeline.R")
p <- run_project(write_outputs = FALSE)
compare_csv <- function(current, path) {
  saved <- readr::read_csv(path, show_col_types = FALSE)
  # CSV does not retain factor classes, so compare their character values.
  normalize <- function(x) {
    x <- as.data.frame(x)
    x[] <- lapply(x, function(y) if (is.factor(y)) as.character(y) else y)
    x
  }
  check(isTRUE(all.equal(normalize(current), normalize(saved),
                         check.attributes = FALSE, tolerance = 1e-10)),
        paste("Rebuilt values differ from:", path))
}
compare_csv(p$results$city, "data/processed/daily-analysis.csv")
compare_csv(p$data$borough_daily, "data/processed/daily-borough-counts.csv")
compare_csv(p$results$summary, "outputs/summary.csv")
compare_csv(p$results$intervals, "outputs/bootstrap-intervals.csv")
compare_csv(p$results$borough_totals, "outputs/borough-totals.csv")
compare_csv(p$results$bands, "outputs/temperature-bands.csv")
check(all(p$results$intervals$lower <= p$results$intervals$rho &
          p$results$intervals$rho <= p$results$intervals$upper),
      "A bootstrap interval unexpectedly excludes the point estimate.")
check(all(abs(unlist(p$results$intervals[c("lower", "upper")])) <= 1),
      "Correlation intervals exceed their valid range.")
check(length(p$plots) == 5L, "Expected five figures.")
cat("PASS: source checksums, date coverage, unique keys, count reconciliation,\n",
    "weather quality checks, deterministic analysis, six output tables, and five figures.\n", sep = "")
