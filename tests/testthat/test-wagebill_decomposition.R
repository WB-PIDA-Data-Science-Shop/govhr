test_that("mid-panel gap produces exit then entry, not a fabricated collapse", {
  d <- data.frame(
    dept = c("A", "A", rep("B", 4)),
    # dept A missing in 2021 and 2022; dept B keeps those dates in the calendar
    ref_date = as.Date(c("2020-01-01", "2023-01-01", paste0(2020:2023, "-01-01"))),
    gross_salary_lcu = c(100000, 130000, rep(50000, 4))
  )

  res <- compute_growth_decomposition(d, group_cols = "dept")
  res <- res[res$dept == "A", ]

  expect_equal(res[res$ref_date == as.Date("2021-01-01"), "transition_type"] |> dplyr::pull(), "exit")
  expect_equal(res[res$ref_date == as.Date("2022-01-01"), "transition_type"] |> dplyr::pull(), "exit")
  expect_equal(res[res$ref_date == as.Date("2023-01-01"), "transition_type"] |> dplyr::pull(), "entry")

  expect_equal(res[res$ref_date == as.Date("2021-01-01"), "exit_effect"] |> dplyr::pull(), -100000)
  expect_equal(res[res$ref_date == as.Date("2023-01-01"), "entry_effect"] |> dplyr::pull(), 130000)
  # nothing should look like an ordinary continuing-period effect across the gap
  expect_true(is.na(res[res$ref_date == as.Date("2021-01-01"), "total_effect"] |> dplyr::pull()) == FALSE)
})

test_that("entry/exit effects telescope to the correct total wagebill change", {
  d <- data.frame(
    dept = "A",
    ref_date = as.Date(c("2020-01-01", "2023-01-01")),
    gross_salary_lcu = c(100000, 130000)
  )
  res <- compute_growth_decomposition(d, group_cols = "dept")
  expect_equal(sum(res$total_effect, na.rm = TRUE), 130000 - 100000)
})

test_that("a group entering mid-panel is classified entry, not a fabricated collapse before it existed", {
  d <- data.frame(
    dept = c("A", "A", "B"),
    ref_date = as.Date(c("2020-01-01", "2021-01-01", "2021-01-01")),
    gross_salary_lcu = c(100000, 105000, 50000)
  )
  res <- compute_growth_decomposition(d, group_cols = "dept")
  b_2020 <- res[res$dept == "B" & res$ref_date == as.Date("2020-01-01"), ]
  b_2021 <- res[res$dept == "B" & res$ref_date == as.Date("2021-01-01"), ]
  expect_equal(b_2020$transition_type, "exit")     # dept B didn't exist yet
  expect_equal(b_2021$transition_type, "entry")   # first real appearance
  expect_equal(b_2021$entry_effect, 50000)
})

test_that("the very first period in the panel is 'start', not 'entry' (left-censoring)", {
  d <- data.frame(
    dept = "A",
    ref_date = as.Date(c("2020-01-01", "2021-01-01")),
    gross_salary_lcu = c(100000, 105000)
  )
  res <- compute_growth_decomposition(d, group_cols = "dept")
  first_row <- res[res$ref_date == as.Date("2020-01-01"), ]
  expect_equal(first_row$transition_type, "start")
  expect_true(is.na(first_row$total_effect))
  expect_true(is.na(first_row$entry_effect))  # not conflated with a genuine entry
})

test_that("a balanced panel is entirely 'continuing' after the first period", {
  d <- data.frame(
    dept = "A",
    ref_date = as.Date(c("2020-01-01", "2021-01-01", "2022-01-01")),
    gross_salary_lcu = c(100000, 105000, 110000)
  )
  res <- compute_growth_decomposition(d, group_cols = "dept")
  expect_equal(res$transition_type, c("start", "continuing", "continuing"))
  expect_true(all(is.na(res$entry_effect)))
  expect_true(all(is.na(res$exit_effect)))
})

test_that("a multi-period gap has no 'gap' label -- only entry/exit", {
  d <- data.frame(
    dept = c("A", "A", rep("B", 4)),
    # dept A missing in 2021 and 2022; dept B keeps those dates in the calendar
    ref_date = as.Date(c("2020-01-01", "2023-01-01", paste0(2020:2023, "-01-01"))),
    gross_salary_lcu = c(100000, 130000, rep(50000, 4))
  )
  res <- compute_growth_decomposition(d, group_cols = "dept")
  res <- res[res$dept == "A", ]
  expect_false("gap" %in% res$transition_type)
  types <- setNames(res$transition_type, as.character(res$ref_date))
  expect_equal(unname(types["2021-01-01"]), "exit")
  expect_equal(unname(types["2022-01-01"]), "exit")
  expect_equal(unname(types["2023-01-01"]), "entry")
})

test_that("exit_effect fires once at the boundary, zero for the rest of the gap", {
  d <- data.frame(
    dept = c("A", "A", rep("B", 4)),
    # dept A missing in 2021 and 2022; dept B keeps those dates in the calendar
    ref_date = as.Date(c("2020-01-01", "2023-01-01", paste0(2020:2023, "-01-01"))),
    gross_salary_lcu = c(100000, 130000, rep(50000, 4))
  )
  res <- compute_growth_decomposition(d, group_cols = "dept")
  res <- res[res$dept == "A", ]
  eff <- setNames(res$exit_effect, as.character(res$ref_date))
  expect_equal(unname(eff["2021-01-01"]), -100000)  # the real drop
  expect_equal(unname(eff["2022-01-01"]), 0)         # still gone, no new change
})

test_that("telescoping holds across gaps of any length", {
  d <- data.frame(
    dept = "A",
    ref_date = as.Date(c("2020-01-01", "2025-01-01")),  # 4-period gap
    gross_salary_lcu = c(100000, 145000)
  )
  res <- compute_growth_decomposition(d, group_cols = "dept")
  expect_equal(sum(res$total_effect, na.rm = TRUE), 145000 - 100000)
})

# FHK --------------------------------------------------------------------
test_that("pure composition shift with no pay changes shows up entirely as between_effect", {
  raw <- data.frame(
    dept = c(rep("A", 100), rep("A", 50), rep("B", 100), rep("B", 150)),
    ref_date = as.Date(c(
      rep("2020-01-01", 100), rep("2021-01-01", 50),
      rep("2020-01-01", 100), rep("2021-01-01", 150)
    )),
    gross_salary_lcu = c(rep(1000, 100), rep(1000, 50),   # dept A: 100 -> 50 people, same pay
                          rep(2000, 100), rep(2000, 150))  # dept B: 100 -> 150 people, same pay
  )
  gd <- compute_growth_decomposition(raw, group_cols = "dept", simplify = FALSE)
  wd <- compute_wage_decomposition(gd, simplify = FALSE)

  row2021 <- wd[ref_date == as.Date("2021-01-01")]
  expect_equal(row2021$within_effect, 0, tolerance = 1e-8)
  expect_equal(row2021$cross_effect, 0, tolerance = 1e-8)
  expect_equal(row2021$between_effect, 250, tolerance = 1e-8)
  expect_gt(row2021$between_effect, 0)
  expect_equal(row2021$total_effect, row2021$avg_wage - row2021$avg_wage_lag)
})

test_that("pure within-group raises with no reallocation shows up entirely as within_effect", {
  raw <- data.frame(
    dept = rep(c("A", "B"), c(200, 200)),
    ref_date = rep(as.Date(c("2020-01-01", "2021-01-01")), c(100, 100)) |> rep(2),
    gross_salary_lcu = c(rep(1000, 100), rep(1100, 100),   # dept A raised
                          rep(2000, 100), rep(2200, 100))  # dept B raised, same headcount
  )
  gd <- compute_growth_decomposition(raw, group_cols = "dept", simplify = FALSE)
  wd <- compute_wage_decomposition(gd, simplify = FALSE)

  row2021 <- wd[ref_date == as.Date("2021-01-01")]
  expect_equal(row2021$between_effect, 0, tolerance = 1e-8)
  expect_equal(row2021$cross_effect, 0, tolerance = 1e-8)
  expect_gt(row2021$within_effect, 0)
  expect_equal(row2021$total_effect, row2021$avg_wage - row2021$avg_wage_lag)
})

test_that("identity holds with entry, exit, and within effects all present at once", {
  raw <- data.frame(
    dept = c(rep("A", 2), rep("B", 1), rep("C", 1)),
    ref_date = as.Date(c("2020-01-01", "2021-01-01", "2020-01-01", "2021-01-01")),
    gross_salary_lcu = c(100000, 105000,     # dept A: continuing, small raise
                          80000,             # dept B: present in 2020 only (exits)
                          60000)             # dept C: present in 2021 only (enters)
  )
  gd <- compute_growth_decomposition(raw, group_cols = "dept", simplify = FALSE)
  wd <- compute_wage_decomposition(gd, simplify = FALSE)

  row2021 <- wd[ref_date == as.Date("2021-01-01")]
  expect_true(row2021$entry_effect != 0)
  expect_true(row2021$exit_effect != 0)
  expect_equal(row2021$total_effect, row2021$avg_wage - row2021$avg_wage_lag)
})

test_that("the panel's first period has NA total_effect, not a spurious number", {
  raw <- data.frame(
    dept = "A", ref_date = c(as.Date("2020-01-01"), as.Date("2021-01-01")), gross_salary_lcu = c(100000, 100000)
  )
  gd <- compute_growth_decomposition(raw, group_cols = "dept", simplify = FALSE)
  wd <- compute_wage_decomposition(gd, group_cols = "dept", simplify = FALSE)
  expect_true(is.na(wd$total_effect[1]))
  expect_true(is.na(wd$avg_wage_lag[1]))
})

test_that("group_cols = 'country' computes composition separately per country", {
  raw <- data.frame(
    country = rep(c("X", "Y"), each = 4),
    dept = rep(c("A", "B"), 4),
    ref_date = rep(as.Date(c("2020-01-01", "2021-01-01")), each = 2, times = 2),
    gross_salary_lcu = c(1000, 2000, 1000, 2000,   # country X: no change
                          1000, 2000, 1500, 2000)  # country Y: dept A raised
  )
  gd <- compute_growth_decomposition(raw, group_cols = c("country", "dept"), simplify = FALSE)
  wd <- compute_wage_decomposition(gd, group_cols = "country")

  x_2021 <- wd[country == "X" & ref_date == as.Date("2021-01-01")]
  y_2021 <- wd[country == "Y" & ref_date == as.Date("2021-01-01")]
  expect_equal(x_2021$total_effect, 0, tolerance = 1e-8)
  expect_gt(y_2021$within_effect, 0)
})

test_that("simplify = TRUE returns only group, date, transition type and effects", {
  d <- data.frame(
    dept = "A",
    ref_date = as.Date(c("2020-01-01", "2021-01-01")),
    gross_salary_lcu = c(100000, 105000)
  )
  res <- compute_growth_decomposition(d, group_cols = "dept")
  expect_equal(names(res), c(
    "dept", "ref_date", "transition_type", "employment_effect",
    "wage_effect", "interaction_effect", "entry_effect",
    "exit_effect", "total_effect"
  ))
  expect_error(compute_wage_decomposition(res), "simplify = FALSE")
})

test_that("simplify = FALSE returns the same columns as the tbl_dbi method", {
  d <- data.frame(
    dept = "A",
    ref_date = as.Date(c("2020-01-01", "2021-01-01")),
    gross_salary_lcu = c(100000, 105000)
  )
  res <- compute_growth_decomposition(d, group_cols = "dept", simplify = FALSE)
  expect_equal(names(res), c(
    "dept", "ref_date", "transition_type", "headcount", "headcount_lag",
    "wage", "wage_lag", "employment_effect", "wage_effect",
    "interaction_effect", "entry_effect", "delta_wage", "exit_effect",
    "total_effect", "wagebill", "wagebill_lag", "is_observed", "observed_lag"
  ))
})

test_that("reference dates absent from the whole data are not added", {
  d <- data.frame(
    dept = "A",
    ref_date = as.Date(c("2020-01-01", "2023-01-01")),
    gross_salary_lcu = c(100000, 130000)
  )
  res <- compute_growth_decomposition(d, group_cols = "dept")
  expect_equal(res$ref_date, as.Date(c("2020-01-01", "2023-01-01")))
  expect_equal(res$transition_type, c("start", "continuing"))
  expect_equal(res$total_effect[2], 30000)
})

test_that("month-end reference dates do not create spurious periods", {
  d <- data.frame(
    dept = "A",
    ref_date = as.Date(c("2020-01-31", "2020-02-29", "2020-03-31")),
    gross_salary_lcu = c(1, 2, 3)
  )
  res <- compute_growth_decomposition(d, group_cols = "dept")
  expect_equal(res$transition_type, c("start", "continuing", "continuing"))
})

test_that("compute_wage_decomposition simplify = TRUE keeps only group, date and effects", {
  raw <- data.frame(
    country = rep(c("X", "Y"), each = 4),
    dept = rep(c("A", "B"), 4),
    ref_date = rep(as.Date(c("2020-01-01", "2021-01-01")), each = 2, times = 2),
    gross_salary_lcu = c(1000, 2000, 1000, 2000, 1000, 2000, 1500, 2000)
  )
  gd <- compute_growth_decomposition(raw, group_cols = c("country", "dept"), simplify = FALSE)
  wd <- compute_wage_decomposition(gd, group_cols = "country")
  expect_equal(names(wd), c(
    "country", "ref_date", "within_effect", "between_effect",
    "cross_effect", "entry_effect", "exit_effect", "total_effect"
  ))
  full <- compute_wage_decomposition(gd, group_cols = "country", simplify = FALSE)
  expect_equal(full$total_effect, wd$total_effect)
  expect_true(all(c("total_headcount_lag", "avg_wage_lag") %in% names(full)))
})

# ---- forecast data -------------------------------------------------------------
# Each scenario is a series of its own, compared with the last observed period
# in its first forecast period. forecast_people is in helper-forecast.R.

# run compute_growth_decomposition() on `data` or a duckdb copy of it, and
# return an in-memory data frame sorted by scenario (observed first), group
# and date
run_decomposition <- function(backend, data, ...) {
  if (backend == "duckdb") {
    skip_if_not_installed("duckdb")
    skip_if_not_installed("dbplyr")

    con <- suppressMessages(DBI::dbConnect(duckdb::duckdb()))
    on.exit(DBI::dbDisconnect(con, shutdown = TRUE))

    DBI::dbWriteTable(con, "people", data)
    data <- dplyr::tbl(con, "people")
  }

  result <- as.data.frame(dplyr::collect(compute_growth_decomposition(data, ...)))

  sort_cols <- intersect(c("scenario", "est_id", "ref_date"), names(result))
  result <- result[do.call(order, c(unname(result[sort_cols]), na.last = FALSE)), ]
  rownames(result) <- NULL

  result
}

for (backend in c("data.frame", "duckdb")) {
  test_that(paste0("decomposes each scenario's change from the last observed period (", backend, ")"), {
    result <- run_decomposition(backend, forecast_people, group_cols = "est_id")

    expect_equal(result$scenario, rep(c(NA, "Pay freeze", "Status quo"), c(4, 2, 2)))
    expect_equal(result$est_id, c("A", "A", "B", "B", "A", "B", "A", "B"))
    expect_equal(
      result$transition_type,
      c("start", "continuing", "start", "continuing", "continuing", "exit", "continuing", "continuing")
    )
    # Status quo A: one more person at 110, 11 more pay for each of the two
    # already there, and 11 more for the new one
    expect_equal(result$employment_effect, c(NA, 0, NA, 0, 0, NA, 110, 0))
    expect_equal(result$wage_effect, c(NA, 20, NA, 20, 0, NA, 22, 22))
    expect_equal(result$interaction_effect, c(NA, 0, NA, 0, 0, NA, 11, 0))
    # Pay freeze closes B, which had 220 in 2021
    expect_equal(result$exit_effect, c(NA, NA, NA, NA, NA, -220, NA, NA))
    expect_equal(result$total_effect, c(NA, 20, NA, 20, 0, -220, 143, 22))
  })

  test_that(paste0("leaves observed rows as they are (", backend, ")"), {
    history <- run_decomposition(backend, history_people, group_cols = "est_id")

    observed <- run_decomposition(backend, forecast_people, group_cols = "est_id")
    observed <- observed[is.na(observed$scenario), names(observed) != "scenario"]
    rownames(observed) <- NULL
    expect_equal(observed, history)

    # a scenario column that is all NA changes nothing but adds the column
    all_observed <- history_people
    all_observed$scenario <- NA_character_
    result <- run_decomposition(backend, all_observed, group_cols = "est_id")
    expect_equal(result[names(result) != "scenario"], history)
  })
}

test_that("compute_wage_decomposition decomposes each scenario as a workforce of its own", {
  gd <- compute_growth_decomposition(forecast_people, group_cols = "est_id", simplify = FALSE)
  wd <- compute_wage_decomposition(gd, simplify = FALSE)
  data.table::setorder(wd, scenario, ref_date, na.last = FALSE)

  expect_equal(wd$scenario, c(NA, NA, "Pay freeze", "Status quo"))
  # the average wage was 440 / 3 in 2021
  expect_equal(wd$avg_wage_lag, c(NA, 400 / 3, 440 / 3, 440 / 3))
  expect_equal(wd$avg_wage, c(400 / 3, 440 / 3, 110, 605 / 4))
  # Pay freeze: closing B, paid above average, lowers the average
  expect_equal(wd$exit_effect[3], -(1 / 3) * (220 - 440 / 3))
  expect_equal(wd$total_effect, c(NA, 40 / 3, 110 - 440 / 3, 605 / 4 - 440 / 3))

  # asking for scenario as a group gives the same answer
  expect_equal(compute_wage_decomposition(gd, group_cols = "scenario", simplify = FALSE), wd, ignore_attr = TRUE)
})
