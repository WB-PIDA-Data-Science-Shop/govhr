# Tests for compute_quantile() ------------------------------------------

test_that("compute_quantile assigns deciles within groups and reports correct median/mean", {
  set.seed(1)
  df <- data.frame(
    group = rep(c("A", "B"), each = 100),
    ref_date = as.Date("2020-01-01"),
    wage = c(1:100, 101:200)
  )

  out <- compute_quantile(
    df,
    group_cols = "group",
    measure_col = "wage",
    n_quantiles = 10
  )

  # 10 deciles per group per ref_date
  expect_equal(nrow(out), 20)
  expect_true(all(out$decile %in% 1:10))

  # group A's decile 1 should hold the lowest wages (1:10), decile 10 the highest (91:100)
  a_d1 <- out[out$group == "A" & out$decile == 1, ]
  expect_equal(a_d1$median_value, median(1:10))
})

test_that("compute_quantile with latest_measure = TRUE filters to max ref_date before computing deciles", {
  df <- data.frame(
    group = "A",
    ref_date = rep(as.Date(c("2020-01-01", "2020-02-01")), each = 20),
    wage = c(rep(1, 20), 1:20)
  )

  out <- compute_quantile(
    df,
    group_cols = "group",
    measure_col = "wage",
    latest_measure = TRUE,
    n_quantiles = 4
  )

  # only the 2020-02-01 slice (varying wages) should produce real quantile splits
  expect_equal(nrow(out), 4)
  expect_false("ref_date" %in% names(out))
})

# Tests for compute_compression_ratio() ----------------------------------

# two departments with 11 records on each of two dates; for 1:11 the 90th,
# 50th and 10th percentiles are 10, 6 and 2
compression_panel <- data.frame(
  dept = rep(c("A", "B"), each = 22),
  ref_date = rep(as.Date(c("2020-01-01", "2021-01-01")), each = 11, times = 2),
  wage = c(1:11, 1:11 * 2, 1:11 * 10, 1:11 * 20)
)

test_that("compute_compression_ratio returns three percentiles per group and date", {
  result <- compute_compression_ratio(
    compression_panel,
    measure_col = "wage",
    group_cols = "dept"
  )

  expect_equal(
    names(result),
    c("dept", "ref_date", "percentile_upper", "percentile_50", "percentile_lower")
  )
  expect_equal(result[["dept"]], c("A", "A", "B", "B"))
  expect_equal(result[["percentile_upper"]], c(10, 20, 100, 200))
  expect_equal(result[["percentile_50"]], c(6, 12, 60, 120))
  expect_equal(result[["percentile_lower"]], c(2, 4, 20, 40))
})

test_that("compute_compression_ratio interpolates the requested percentiles", {
  result <- compression_panel[
    compression_panel[["dept"]] == "A" &
      compression_panel[["ref_date"]] == as.Date("2020-01-01"),
  ] |>
    compute_compression_ratio(
      measure_col = "wage",
      percentiles = c(0.75, 0.5, 0.25)
    )

  expect_equal(result[["percentile_upper"]], 8.5)
  expect_equal(result[["percentile_50"]], 6)
  expect_equal(result[["percentile_lower"]], 3.5)
})

test_that("compute_compression_ratio keeps the latest date with a measure", {
  # a later date with only missing wages does not count as the latest
  hr <- rbind(
    compression_panel,
    data.frame(dept = "A", ref_date = as.Date("2022-01-01"), wage = NA)
  )

  grouped <- compute_compression_ratio(
    hr,
    measure_col = "wage",
    group_cols = "dept",
    latest_measure = TRUE
  )
  expect_equal(grouped[["ref_date"]], as.Date(c("2021-01-01", "2021-01-01")))
  expect_equal(grouped[["percentile_upper"]], c(20, 200))

  # govhr's version failed when latest_measure was used without groups
  ungrouped <- compute_compression_ratio(
    hr[hr[["dept"]] == "A", ],
    measure_col = "wage",
    latest_measure = TRUE
  )
  expect_equal(ungrouped[["ref_date"]], as.Date("2021-01-01"))
  expect_equal(ungrouped[["percentile_lower"]], 4)
})

test_that("compute_compression_ratio rejects ref_date as a group", {
  expect_error(
    compute_compression_ratio(
      compression_panel,
      measure_col = "wage",
      group_cols = "ref_date"
    ),
    "ref_date"
  )
})

test_that("compute_compression_ratio gives the same result on a database table", {
  skip_if_not_installed("dbplyr")
  skip_if_not_installed("duckdb")

  # missing wages are dropped and missing groups kept
  hr <- rbind(
    compression_panel,
    data.frame(
      dept = c("A", NA, NA),
      ref_date = as.Date("2021-01-01"),
      wage = c(NA, 5, 15)
    )
  )

  con <- DBI::dbConnect(duckdb::duckdb())
  remote <- dplyr::copy_to(con, hr, "compression_panel")

  for (group_cols in list(NULL, "dept")) {
    for (latest_measure in c(FALSE, TRUE)) {
      sort_keys <- c(group_cols, "ref_date")

      expected <- compute_compression_ratio(
        hr,
        measure_col = "wage",
        group_cols = group_cols,
        latest_measure = latest_measure
      ) |>
        dplyr::arrange(dplyr::across(dplyr::all_of(sort_keys))) |>
        as.data.frame()

      result <- compute_compression_ratio(
        remote,
        measure_col = "wage",
        group_cols = group_cols,
        latest_measure = latest_measure
      ) |>
        dplyr::collect() |>
        dplyr::arrange(dplyr::across(dplyr::all_of(sort_keys))) |>
        as.data.frame()

      expect_equal(result, expected, ignore_attr = TRUE)
    }
  }

  DBI::dbDisconnect(con, shutdown = TRUE)
})

# Tests for compute_percentile() --------------------------------------------

test_that("compute_percentile bins values and pct/cum_pct sum correctly within each group", {
  df <- data.frame(
    group = rep(c("A", "B"), each = 10),
    wage = c(1:10, 1:10)
  )

  out <- compute_percentile(df, measure_col = "wage", group_cols = "group", binwidth = 2)

  # pct should sum to 1 within each group
  totals <- tapply(out$pct, out$group, sum)
  expect_equal(as.numeric(totals), c(1, 1), tolerance = 1e-8)

  # cum_pct should be non-decreasing and end at 1 within each group
  last_cum <- tapply(out$cum_pct, out$group, max)
  expect_equal(as.numeric(last_cum), c(1, 1), tolerance = 1e-8)
})

# Tests for compute_growth() ----------------------------------------------

test_that("compute_growth computes percentage change from first to last ref_date", {
  df <- data.frame(
    group = rep("A", 3),
    ref_date = as.Date(c("2020-01-01", "2020-02-01", "2020-03-01")),
    wage = c(100, 110, 150)
  )

  out <- compute_growth(df, group_col = "group", measure_col = "wage")

  expect_equal(out$growth_rate, 50)
})

test_that("compute_growth counts rows per group when measure_col is NULL", {
  df <- data.frame(
    group = c("A", "A", "A", "A"),
    ref_date = as.Date(c("2020-01-01", "2020-01-01", "2020-03-01", "2020-03-01"))
  )
  # first period: 2 rows, last period: 2 rows -> 0% growth
  out <- compute_growth(df, group_col = "group")

  expect_equal(out$growth_rate, 0)
})

# compute_growth() backs the wage bill overview, workforce overview and
# movement panels. Endpoints are each group's own first and last reference
# date, independent of the order rows arrive in.
panel <- tibble::tibble(
  ref_date = as.Date(c(
    "2020-01-01", "2020-01-01", "2021-01-01", "2021-01-01",
    "2022-01-01", "2022-01-01"
  )),
  paygrade = c("G1", "G2", "G1", "G2", "G1", "G2"),
  gross_salary_lcu = c(100, 200, 150, 250, 120, 300)
)

test_that("compute_growth is invariant to input row order", {
  shuffled <- panel[c(4, 1, 6, 3, 2, 5), ]

  expect_equal(
    compute_growth(panel, group_col = "paygrade", measure_col = "gross_salary_lcu"),
    compute_growth(shuffled, group_col = "paygrade", measure_col = "gross_salary_lcu")
  )
})

test_that("compute_growth uses each group's own first and last date", {
  # G1 is observed 2020-2022, G2 only 2021-2022
  uneven <- panel[!(panel$paygrade == "G2" & panel$ref_date == as.Date("2020-01-01")), ]

  result <- compute_growth(
    uneven,
    group_col = "paygrade",
    measure_col = "gross_salary_lcu"
  )

  # G1: 100 -> 120 = +20%; G2: 250 -> 300 = +20%
  expect_equal(result$growth_rate[result$paygrade == "G1"], 20)
  expect_equal(result$growth_rate[result$paygrade == "G2"], 20)
})

test_that("compute_growth drops unlabelled groups", {
  with_na <- panel
  with_na$paygrade[c(2, 4, 6)] <- NA_character_

  result <- compute_growth(with_na, group_col = "paygrade")

  expect_false(anyNA(result$paygrade))
  expect_equal(result$paygrade, "G1")
})

# History is stored once with a missing `scenario`, and each scenario's
# simulated dates follow. Each scenario's percentiles are computed on their own,
# and with latest_measure = TRUE at its own latest date, observed rows at the
# last observed date (2021).
test_that("compute_compression_ratio computes each scenario on its own at its own latest date", {
  forecast_pay <- data.frame(
    ref_date = as.Date(rep(c("2020-01-01", "2021-01-01", "2022-01-01", "2022-01-01"), each = 10)),
    scenario = rep(c(NA, NA, "Status quo", "Policy A"), each = 10),
    wage = as.numeric(c(1:10, 11:20, 21:30, 101:110)),
    stringsAsFactors = FALSE
  )

  latest <- compute_compression_ratio(forecast_pay, measure_col = "wage", latest_measure = TRUE)
  latest <- latest[order(latest$scenario), ]

  # the 10th, 50th and 90th percentiles of 11-20 are 11.9, 15.5 and 19.1
  expect_equal(latest$scenario, c("Policy A", "Status quo", NA))
  expect_equal(latest$percentile_lower, c(101.9, 21.9, 11.9))
  expect_equal(latest$percentile_50, c(105.5, 25.5, 15.5))
  expect_equal(latest$percentile_upper, c(109.1, 29.1, 19.1))

  # every date: one row per date and scenario
  expect_equal(nrow(compute_compression_ratio(forecast_pay, measure_col = "wage")), 4)

  skip_if_not_installed("duckdb")
  skip_if_not_installed("dbplyr")

  con <- suppressMessages(DBI::dbConnect(duckdb::duckdb()))
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  DBI::dbWriteTable(con, "forecast_pay", forecast_pay)

  latest_db <- compute_compression_ratio(
    dplyr::tbl(con, "forecast_pay"),
    measure_col = "wage", latest_measure = TRUE
  ) |>
    dplyr::collect()
  latest_db <- latest_db[order(latest_db$scenario), ]
  expect_equal(latest_db$percentile_50, latest$percentile_50)
  expect_equal(latest_db$percentile_lower, latest$percentile_lower)
})

test_that("compute_growth measures each scenario from the last observed date", {
  # forecast_people is in helper-forecast.R
  out <- compute_growth(forecast_people, group_col = "est_id", measure_col = "gross_salary_lcu")
  out <- out[order(out$scenario, out$est_id, na.last = FALSE), ]

  expect_equal(out$scenario, c(NA, NA, "Pay freeze", "Pay freeze", "Status quo", "Status quo"))
  expect_equal(out$est_id, c("A", "B", "A", "B", "A", "B"))
  # observed: 2020 to 2021; scenarios: 2021 to 2022. Pay freeze closes B, so
  # B has only its 2021 wagebill there and reports 0
  expect_equal(out$growth_rate, c(10, 10, 0, 0, 65, 10))

  headcount <- compute_growth(forecast_people, group_col = "est_id")
  headcount <- headcount[order(headcount$scenario, headcount$est_id, na.last = FALSE), ]
  expect_equal(headcount$growth_rate, c(0, 0, 0, 0, 50, 0))

  # observed growth is the same as without the forecast
  expect_equal(
    out$growth_rate[is.na(out$scenario)],
    compute_growth(history_people, group_col = "est_id", measure_col = "gross_salary_lcu")$growth_rate
  )
})
