# Run from the project root. Installs this project's recorded package versions.
options(repos = c(CRAN = "https://cloud.r-project.org"))
dir.create("renv/library", recursive = TRUE, showWarnings = FALSE)
.libPaths(c(normalizePath("renv/library"), .libPaths()))
if (!requireNamespace("renv", quietly = TRUE)) install.packages("renv", lib = "renv/library")
Sys.setenv(RENV_CONFIG_CACHE_ENABLED = "FALSE",
           RENV_PATHS_ROOT = file.path(getwd(), "renv", ".cache"))
renv::restore(project = ".", library = "renv/library", prompt = FALSE)
cat("Packages restored. Run Rscript --vanilla scripts/02-build.R, then quarto render.\n")
