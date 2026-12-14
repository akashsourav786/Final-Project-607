# Cold Weather and NYC Heating Complaints

**DATA 607 final project - Akash Sourav**

This project combines NYC 311 heating/hot-water request counts from a JSON web API with a NOAA daily-temperature CSV. It examines the association between temperature and reported service demand during October 1, 2024-April 30, 2025.

The complete source snapshots are included. Rebuilding uses no source API, API key, personal file path, or saved R workspace.

## Start here

- **Read:** open `final-project.html` in a browser. It is self-contained.
- **Review code:** `final-project.qmd` and `R/pipeline.R`.
- **Reproduce:** follow the commands below.

## Results from the submitted snapshot

- 212 calendar days, with complete temperature observations for all 212.
- 272,964 heating/hot-water requests; daily median 1,099.
- Spearman correlation between daily temperature midpoint and citywide request counts: **-0.866**.
- Exploratory seven-day block-bootstrap percentile interval: **[-0.923, -0.786]**.
- Month-adjusted rank correlation: **-0.844**.

These are observational associations for one season. Requests are not unique households or confirmed violations. Borough comparisons use counts, not housing- or population-adjusted rates. Seasonal nonstationarity limits bootstrap-interval interpretation.

## Requirements

- **R 4.5.2** was used for validation. The native pipe requires R 4.1 or later; other R versions were not tested with the lockfile.
- **Quarto CLI 1.11.9** was used for rendering: https://quarto.org/docs/get-started/.
- Internet access for the initial package restore. Subsequent builds and rendering use only the included data.
- Package versions are recorded in `renv.lock`. The setup script installs them into this project's ignored `renv/library/` directory. It does not require activating an RStudio project.

## Rebuild from a fresh download

Extract the ZIP, open a terminal in the project folder, and run:

```bash
Rscript --vanilla scripts/00-setup.R
Rscript --vanilla scripts/02-build.R
Rscript --vanilla scripts/03-verify.R
quarto render
```

The first command restores packages. The second regenerates the processed CSVs, statistical tables, and five PNG figures from raw inputs. The third compares rebuilt results with the included reference tables and checks determinism. Quarto runs the pipeline again and produces `final-project.html`. Cache and freeze are disabled, and execution errors stop the render.

If working in RStudio, set the working directory to the extracted project folder, run `source("scripts/00-setup.R")` once, then open and render `final-project.qmd`.

To inspect the analysis without writing output files:

```r
source("R/pipeline.R")
p <- run_project(write_outputs = FALSE)
p$results$summary
p$results$intervals
```

The scripts set the project root from their own locations when invoked using `Rscript`. The notebook uses Quarto's project execution directory. All submitted paths are relative to the project root.

## Refreshing official data (optional)

Normal reproduction should use the submitted snapshot. To intentionally replace it:

```bash
Rscript --vanilla scripts/01-acquire.R --refresh
Rscript --vanilla scripts/02-build.R
Rscript --vanilla scripts/03-verify.R
quarto render
```

The acquisition script queries public endpoints with no embedded credentials. Public APIs may be unavailable or impose access limits; such failures do not affect rendering from included data. A future refresh may need adaptation if an API changes. Official records can be revised, so updated results may differ. Update this README's result summary after any refresh.

## Files

| Location | Purpose |
|---|---|
| `final-project.qmd` / `.html` | Executable research notebook and rendered report |
| `R/pipeline.R` | Cleaning, assertions, analysis, and charts |
| `scripts/00-setup.R` | Restore recorded dependencies locally |
| `scripts/01-acquire.R` | Optional network acquisition and provenance |
| `scripts/02-build.R` | Rebuild all derived outputs |
| `scripts/03-verify.R` | Compare independently recomputed tables with reference outputs |
| `config.json` | Study dates, station, category, seeds, and bootstrap settings |
| `data/raw/` | Unmodified source JSON/CSV, total-count response, and checksum manifest |
| `data/processed/` | Regenerated daily citywide and borough analysis tables |
| `outputs/` | Statistics, quality checks, PNG figures, and R session information |
| `renv.lock` | Direct and transitive package versions |
| `DATA-DICTIONARY.md` | Field definitions and assumptions |

## Methods and validation

The API aggregates distinct request IDs by local date and borough. Its group counts are reconciled with a separate distinct-ID total query. A complete date/borough calendar makes absent groups explicit; missing weather remains missing. NOAA temperature quality flags are checked before calculating `(TMAX + TMIN) / 2`.

Spearman correlation summarizes the daily association. The beyond-class technique is fixed-length block bootstrapping with `boot::tsboot()` (3, 7, and 14 days; 2,000 replicates each; seed 607 plus block length). This preserves short runs within sampled blocks but cannot remove seasonal trends. A separate rank-based correlation after removing calendar-month effects provides a sensitivity check. Neither analysis establishes causation.

Assertions check source hashes, schemas, query truncation, date ranges, unique join keys, valid counts, total reconciliation, temperature ordering, and calendar continuity. The verification script recomputes six result tables with fixed seeds and checks agreement with the saved tables. A fresh-copy build regenerated all seven CSV outputs with identical SHA-256 hashes, and the Quarto report rendered successfully.

## Sources and acknowledgment

- NYC Open Data, 311 Service Requests: https://data.cityofnewyork.us/Social-Services/311-Service-Requests-from-2020-to-Present/erm2-nwe9
- NOAA NCEI, Daily Summaries: https://www.ncei.noaa.gov/access/search/data-search/daily-summaries/
- NOAA export documentation: https://www.ncei.noaa.gov/access/search/documentation/data-service/
- Socrata queries: https://dev.socrata.com/docs/queries/
- R block-bootstrap documentation: https://stat.ethz.ch/R-manual/R-devel/library/boot/html/tsboot.html

Source URLs, retrieval times, filters, and SHA-256 hashes are in `data/raw/manifest.json`. The project redistributes a small aggregate public-data extract without addresses. Source providers retain their applicable terms; no ownership of their data is claimed.

AI assistance was used to help draft, implement, and check the project. The submitting author should review and understand all code, verify the results, and follow the course's attribution policy.
