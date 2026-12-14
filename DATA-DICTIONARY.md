# Data dictionary

## `data/raw/nyc311-daily-borough.json`

Official Socrata JSON response. Each object is a date/borough group. This is a source-side aggregate, not individual request microdata.

| Field | Meaning |
|---|---|
| `day` | `date_trunc_ymd(created_date)`: NYC local creation date represented as a floating timestamp |
| `borough` | Borough recorded by NYC 311; blank/unknown values are retained as unspecified during cleaning |
| `complaints` | Count of distinct `unique_key` request identifiers in this date/borough group; API returns numeric strings |

Filter: `complaint_type='HEAT/HOT WATER'`, creation timestamp from `2024-10-01T00:00:00` inclusive to `2025-05-01T00:00:00` exclusive. Addresses and request identifiers are not downloaded.

`nyc311-total.json` is a separate query counting distinct request identifiers under the identical filter, without grouping. It validates that daily/borough sums reconcile with the citywide total.

## `data/raw/noaa-central-park.csv`

| Field | Meaning |
|---|---|
| `STATION` | NOAA GHCN-Daily station identifier, `USW00094728` |
| `NAME` | Station name returned by NOAA, NY CITY CENTRAL PARK |
| `DATE` | Observation date |
| `TMAX` | Daily maximum temperature in degrees Celsius, requested with `units=metric` |
| `TMIN` | Daily minimum temperature in degrees Celsius |
| `TMAX_ATTRIBUTES`, `TMIN_ATTRIBUTES` | Comma-separated measurement flag, quality flag, source flag, and observation time if supplied |

The pipeline sets a temperature to missing if its second attribute field (quality flag) is nonblank. It does not treat all other flags as failures. No missing temperature is replaced with zero or interpolated. Station observation windows can differ from request calendar boundaries.

## `data/processed/daily-analysis.csv`

One row per study date, sorted chronologically.

| Field | Type/unit | Meaning |
|---|---|---|
| `date` | ISO date | Join key and analysis day |
| `complaints` | Nonnegative integer | Citywide daily count, including unspecified boroughs if present |
| `tmax_c` | Degrees Celsius | Quality-screened daily maximum |
| `tmin_c` | Degrees Celsius | Quality-screened daily minimum |
| `temp_mid_c` | Degrees Celsius | `(tmax_c + tmin_c) / 2`; midpoint approximation rather than observed 24-hour mean |
| `month` | `YYYY-MM` | Calendar month used for the rank-correlation sensitivity check |
| `weekday` | Text | Day-of-week label; descriptive field, not a fitted control |
| `temperature_band` | Text | Below 5 C or 5 C or warmer, based on `temp_mid_c`; descriptive threshold |

## `data/processed/daily-borough-counts.csv`

One row per date/borough combination, with `date`, `borough`, and `complaints`. A group absent from the complete, reconciled source query is zero-filled. The five named boroughs are always included; an `UNSPECIFIED` category is included if observed.

## Statistical outputs

| File | Contents |
|---|---|
| `outputs/summary.csv` | Counts, descriptive statistics, Spearman correlation, month-adjusted rank correlation, complaint lag-one autocorrelation |
| `outputs/bootstrap-intervals.csv` | Block length, replicate count, point estimate, and 2.5th/97.5th percentiles |
| `outputs/temperature-bands.csv` | Day counts and mean/median requests for each temperature band |
| `outputs/borough-totals.csv` | Total requests and percentage of citywide requests by borough |
| `outputs/data-quality.csv` | Calendar coverage, complete temperatures, total reconciliation, and unknown borough counts |

Percentile intervals are exploratory because block resampling across a whole season does not establish stationarity. No independent-day p-value or causal effect estimate is reported.
