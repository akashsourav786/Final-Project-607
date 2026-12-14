args <- commandArgs(trailingOnly = FALSE)
file_arg <- grep("^--file=", args, value = TRUE)
if (length(file_arg)) {
  script <- normalizePath(sub("^--file=", "", file_arg[[1]]))
  setwd(dirname(dirname(script)))
}
source("R/pipeline.R")
project <- run_project()
print(project$data$coverage, row.names = FALSE)
print(project$results$summary, row.names = FALSE)
print(project$results$intervals, row.names = FALSE)
cat("Build complete. All data-quality assertions passed.\n")

