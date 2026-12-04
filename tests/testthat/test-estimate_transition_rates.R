library(testthat)
library(data.table)

# ---------------------------------------------------------------------------
# Helper: build a minimal panel data.table
#   personnel_id | ref_date | group (paygrade) | start_date | end_date | contract_type_code
# ---------------------------------------------------------------------------
make_panel <- function(personnel_id,
                       ref_date,
                       paygrade,
                       start_date  = "2010-01-01",
                       end_date    = NA_character_,
                       ctype       = "permanent") {
  data.table::data.table(
    personnel_id  = personnel_id,
    ref_date      = as.Date(ref_date),
    paygrade      = paygrade,
    start_date    = as.Date(start_date),
    end_date      = as.Date(end_date),
    contract_type = ctype
  )
}

# A minimal two-snapshot panel where P1 moves G1 → G2
two_snap_mover <- function() {
  data.table::rbindlist(list(
    make_panel("P1", "2015-01-01", "G1"),
    make_panel("P2", "2015-01-01", "G2"),
    make_panel("P1", "2016-01-01", "G2"),  # P1 moved
    make_panel("P2", "2016-01-01", "G2")   # P2 stayed
  ))
}

# ---------------------------------------------------------------------------
# estimate_transition_rates — input validation
# ---------------------------------------------------------------------------
test_that("data.frame and tibble input give the same result as a data.table", {
  dt_out <- estimate_transition_rates(two_snap_mover(), group_cols = "paygrade")
  expect_equal(estimate_transition_rates(as.data.frame(two_snap_mover()), group_cols = "paygrade"), dt_out)
  expect_equal(estimate_transition_rates(tibble::as_tibble(two_snap_mover()), group_cols = "paygrade"), dt_out)
})

test_that("unsupported input errors naming the argument", {
  expect_error(
    estimate_transition_rates(list(a = 1), group_cols = "paygrade"),
    "`contracts` must be a data frame or a lazy database table"
  )
})

test_that("missing group_cols raises error", {
  dt <- two_snap_mover()
  expect_error(
    estimate_transition_rates(dt, group_cols = character(0)),
    "group_cols"
  )
})

test_that("missing columns raises error", {
  dt <- two_snap_mover()
  expect_error(
    estimate_transition_rates(dt, group_cols = "nonexistent_col"),
    "not found"
  )
})

test_that("fewer than 2 snapshots raises error", {
  dt <- make_panel("P1", "2015-01-01", "G1")
  expect_error(
    estimate_transition_rates(dt, group_cols = "paygrade"),
    "`contracts` must contain at least 2 snapshots"
  )
})

# ---------------------------------------------------------------------------
# estimate_transition_rates — output structure
# ---------------------------------------------------------------------------
test_that("output has expected columns", {
  out <- estimate_transition_rates(two_snap_mover(), group_cols = "paygrade")
  expect_named(out, c("from_group", "to_group", "transition_rate", "from_period", "to_period", "n_pop", "n_moves"))
})

test_that("output is a data.table", {
  out <- estimate_transition_rates(two_snap_mover(), group_cols = "paygrade")
  expect_s3_class(out, "data.table")
})

# ---------------------------------------------------------------------------
# estimate_transition_rates — correctness
# ---------------------------------------------------------------------------
test_that("one mover out of two: transition_rate is 1.0 for G1 -> G2 (P1 is sole G1 occupant)", {
  out <- estimate_transition_rates(two_snap_mover(), group_cols = "paygrade")
  row <- out[from_group == "G1" & to_group == "G2"]
  expect_equal(nrow(row), 1L)
  # P1 is the only person at G1 at T0 and moves to G2 → rate = 1/1 = 1.0
  expect_equal(row$transition_rate, 1.0)
})

test_that("stay rows (from_group == to_group) are excluded", {
  out <- estimate_transition_rates(two_snap_mover(), group_cols = "paygrade")
  expect_true(all(out$from_group != out$to_group))
})

test_that("from_period and to_period are Date columns", {
  out <- estimate_transition_rates(two_snap_mover(), group_cols = "paygrade")
  expect_s3_class(out$from_period, "Date")
  expect_s3_class(out$to_period,   "Date")
})

test_that("from_period < to_period for all rows", {
  out <- estimate_transition_rates(two_snap_mover(), group_cols = "paygrade")
  expect_true(all(out$from_period < out$to_period))
})

test_that("three snapshots: transition rates and period columns are correct", {
  # P1: G1 → G2 → G1 across three snapshots
  # P2: G2 → G2 → G2 (stays)
  dt <- data.table::rbindlist(list(
    make_panel("P1", "2015-01-01", "G1"),
    make_panel("P2", "2015-01-01", "G2"),
    make_panel("P1", "2016-01-01", "G2"),
    make_panel("P2", "2016-01-01", "G2"),
    make_panel("P1", "2017-01-01", "G1"),
    make_panel("P2", "2017-01-01", "G2")
  ))
  out <- estimate_transition_rates(dt, group_cols = "paygrade")
  # G1->G2 occurs in period 2015->2016 only
  g1_g2 <- out[from_group == "G1" & to_group == "G2"]
  expect_equal(nrow(g1_g2), 1L)
  expect_equal(g1_g2$transition_rate, 1.0)
  expect_equal(g1_g2$from_period, as.Date("2015-01-01"))
  expect_equal(g1_g2$to_period,   as.Date("2016-01-01"))
  # G2->G1 occurs in period 2016->2017 only
  g2_g1 <- out[from_group == "G2" & to_group == "G1"]
  expect_equal(nrow(g2_g1), 1L)
  expect_equal(g2_g1$transition_rate, 0.5)  # P1 out of {P1, P2} at G2
  expect_equal(g2_g1$from_period, as.Date("2016-01-01"))
  expect_equal(g2_g1$to_period,   as.Date("2017-01-01"))
})

test_that("NA in group col rows are excluded and do not appear in output", {
  dt <- data.table::rbindlist(list(
    make_panel("P1", "2015-01-01", NA_character_),  # NA group → dropped
    make_panel("P2", "2015-01-01", "G2"),
    make_panel("P1", "2016-01-01", "G1"),
    make_panel("P2", "2016-01-01", "G2")
  ))
  out <- estimate_transition_rates(dt, group_cols = "paygrade")
  expect_true(!any(is.na(out$from_group)))
  expect_true(!any(is.na(out$to_group)))
  expect_true(!any(out$from_group == "NA"))
  expect_true(!any(out$to_group  == "NA"))
})

test_that("all persons stay → output is empty (no actual transitions)", {
  dt <- data.table::rbindlist(list(
    make_panel("P1", "2015-01-01", "G1"),
    make_panel("P2", "2015-01-01", "G2"),
    make_panel("P1", "2016-01-01", "G1"),
    make_panel("P2", "2016-01-01", "G2")
  ))
  out <- estimate_transition_rates(dt, group_cols = "paygrade")
  expect_equal(nrow(out), 0L)
})

test_that("person exits at T1: not counted as a transition", {
  # P1 exits (absent at T1), P2 stays
  dt <- data.table::rbindlist(list(
    make_panel("P1", "2015-01-01", "G1"),
    make_panel("P2", "2015-01-01", "G2"),
    make_panel("P2", "2016-01-01", "G2")   # P1 not present at T1
  ))
  out <- estimate_transition_rates(dt, group_cols = "paygrade")
  # No actual movers
  expect_equal(nrow(out), 0L)
})

test_that("person enters at T1: not counted (no T0 state)", {
  # P2 enters at T1, P1 stays
  dt <- data.table::rbindlist(list(
    make_panel("P1", "2015-01-01", "G1"),
    make_panel("P1", "2016-01-01", "G1"),
    make_panel("P2", "2016-01-01", "G2")   # new entrant at T1
  ))
  out <- estimate_transition_rates(dt, group_cols = "paygrade")
  expect_equal(nrow(out), 0L)
})

test_that("multi-column group_cols concatenated with ||", {
  dt <- data.table::rbindlist(list(
    make_panel("P1", "2015-01-01", "G1"),
    make_panel("P2", "2015-01-01", "G2"),
    make_panel("P1", "2016-01-01", "G2"),
    make_panel("P2", "2016-01-01", "G2")
  ))
  dt[, est_id := ifelse(ref_date == as.Date("2015-01-01"), "E1", "E1")]
  out <- estimate_transition_rates(dt, group_cols = c("est_id", "paygrade"))
  # Groups should be "E1||G1", "E1||G2" etc.
  expect_true(all(grepl("\\|\\|", out$from_group)))
})

test_that("inactive contracts at snapshot are excluded from active pool", {
  dt <- data.table::rbindlist(list(
    make_panel("P1", "2015-01-01", "G1", ctype = "inactive"),
    make_panel("P2", "2015-01-01", "G2"),
    make_panel("P1", "2016-01-01", "G2"),
    make_panel("P2", "2016-01-01", "G2")
  ))
  out <- estimate_transition_rates(dt, group_cols = "paygrade")
  # P1 inactive at T0 → not in active pool → no G1 transitions
  expect_equal(nrow(out[from_group == "G1"]), 0L)
})

# ---------------------------------------------------------------------------
# Helper: panel with salary column
# ---------------------------------------------------------------------------
make_panel_sal <- function(personnel_id,
                           ref_date,
                           paygrade,
                           salary,
                           start_date = "2010-01-01",
                           end_date   = NA_character_,
                           ctype      = "permanent") {
  data.table::data.table(
    personnel_id  = personnel_id,
    ref_date      = as.Date(ref_date),
    paygrade      = paygrade,
    salary        = salary,
    start_date    = as.Date(start_date),
    end_date      = as.Date(end_date),
    contract_type = ctype
  )
}

# One mover (P1: G1→G2, salary 1000→1200), one stayer (P2: G2, salary 2000→2000)
two_snap_salary <- function() {
  data.table::rbindlist(list(
    make_panel_sal("P1", "2015-01-01", "G1", salary = 1000),
    make_panel_sal("P2", "2015-01-01", "G2", salary = 2000),
    make_panel_sal("P1", "2016-01-01", "G2", salary = 1200),
    make_panel_sal("P2", "2016-01-01", "G2", salary = 2000)
  ))
}

# ---------------------------------------------------------------------------
# salary_col — output structure
# ---------------------------------------------------------------------------
test_that("salary_col: output contains all expected columns", {
  out <- estimate_transition_rates(two_snap_salary(), group_cols = "paygrade",
                                 salary_col = "salary")
  expected_cols <- c("from_group", "to_group", "transition_rate",
                     "from_period", "to_period", "n_pop", "n_moves",
                     "mean_salary_t0", "mean_salary_t1",
                     "mean_salary_change", "median_salary_change",
                     "mean_salary_pct_change")
  expect_named(out, expected_cols, ignore.order = TRUE)
})

test_that("salary_col = NULL: salary columns are absent from output", {
  out <- estimate_transition_rates(two_snap_salary(), group_cols = "paygrade",
                                 salary_col = NULL)
  salary_cols <- c("mean_salary_t0", "mean_salary_t1", "mean_salary_change",
                   "median_salary_change", "mean_salary_pct_change")
  expect_false(any(salary_cols %in% names(out)))
})

test_that("salary_col not in data raises error", {
  dt <- two_snap_mover()  # no salary column
  expect_error(
    estimate_transition_rates(dt, group_cols = "paygrade", salary_col = "salary"),
    "salary_col"
  )
})

# ---------------------------------------------------------------------------
# salary_col — arithmetic correctness (single mover)
# ---------------------------------------------------------------------------
test_that("salary: mean_salary_t0 reflects T0 salary of mover only", {
  # P1 is the sole mover from G1. P2 stays at G2.
  # mean_salary_t0 for G1->G2 should be P1's T0 salary = 1000
  out <- estimate_transition_rates(two_snap_salary(), group_cols = "paygrade",
                                 salary_col = "salary")
  row <- out[from_group == "G1" & to_group == "G2"]
  expect_equal(row$mean_salary_t0, 1000)
})

test_that("salary: mean_salary_t1 reflects T1 salary of mover only", {
  # P1 moves to G2 with salary 1200 at T1
  out <- estimate_transition_rates(two_snap_salary(), group_cols = "paygrade",
                                 salary_col = "salary")
  row <- out[from_group == "G1" & to_group == "G2"]
  expect_equal(row$mean_salary_t1, 1200)
})

test_that("salary: mean_salary_change = T1 - T0 for mover", {
  out <- estimate_transition_rates(two_snap_salary(), group_cols = "paygrade",
                                 salary_col = "salary")
  row <- out[from_group == "G1" & to_group == "G2"]
  expect_equal(row$mean_salary_change, 200)
})

test_that("salary: median_salary_change = T1 - T0 for single mover", {
  out <- estimate_transition_rates(two_snap_salary(), group_cols = "paygrade",
                                 salary_col = "salary")
  row <- out[from_group == "G1" & to_group == "G2"]
  expect_equal(row$median_salary_change, 200)
})

test_that("salary: mean_salary_pct_change = (T1 - T0) / T0 for mover", {
  # (1200 - 1000) / 1000 = 0.2
  out <- estimate_transition_rates(two_snap_salary(), group_cols = "paygrade",
                                 salary_col = "salary")
  row <- out[from_group == "G1" & to_group == "G2"]
  expect_equal(row$mean_salary_pct_change, 0.2)
})

# ---------------------------------------------------------------------------
# salary_col — computed over movers only, not full T0 population
# ---------------------------------------------------------------------------
test_that("salary: stats reflect movers only, not full T0 from_group population", {
  # P1 and P3 are both in G1 at T0. Only P1 moves to G2. P3 stays at G1.
  # mean_salary_t0 for G1->G2 should be 1000 (P1 only), NOT mean(1000, 3000)
  dt <- data.table::rbindlist(list(
    make_panel_sal("P1", "2015-01-01", "G1", salary = 1000),
    make_panel_sal("P3", "2015-01-01", "G1", salary = 3000),  # stayer, should not affect salary stats
    make_panel_sal("P2", "2015-01-01", "G2", salary = 2000),
    make_panel_sal("P1", "2016-01-01", "G2", salary = 1200),  # P1 moved
    make_panel_sal("P3", "2016-01-01", "G1", salary = 3000),  # P3 stayed
    make_panel_sal("P2", "2016-01-01", "G2", salary = 2000)
  ))
  out <- estimate_transition_rates(dt, group_cols = "paygrade", salary_col = "salary")
  row <- out[from_group == "G1" & to_group == "G2"]
  # Only P1 is a mover → mean_salary_t0 should be 1000, not (1000+3000)/2 = 2000
  expect_equal(row$mean_salary_t0, 1000)
})

# ---------------------------------------------------------------------------
# salary_col — multiple movers, aggregation correctness
# ---------------------------------------------------------------------------
test_that("salary: mean and median computed correctly across multiple movers", {
  # P1: G1→G2, salary 1000→1200, change = +200, pct = 0.20
  # P3: G1→G2, salary 2000→2200, change = +200, pct = 0.10
  # mean_salary_t0        = (1000 + 2000) / 2 = 1500
  # mean_salary_t1        = (1200 + 2200) / 2 = 1700
  # mean_salary_change    = (200 + 200) / 2   = 200
  # median_salary_change  = median(200, 200)   = 200
  # mean_salary_pct_change= (0.20 + 0.10) / 2 = 0.15
  dt <- data.table::rbindlist(list(
    make_panel_sal("P1", "2015-01-01", "G1", salary = 1000),
    make_panel_sal("P3", "2015-01-01", "G1", salary = 2000),
    make_panel_sal("P2", "2015-01-01", "G2", salary = 5000),
    make_panel_sal("P1", "2016-01-01", "G2", salary = 1200),
    make_panel_sal("P3", "2016-01-01", "G2", salary = 2200),
    make_panel_sal("P2", "2016-01-01", "G2", salary = 5000)
  ))
  out <- estimate_transition_rates(dt, group_cols = "paygrade", salary_col = "salary")
  row <- out[from_group == "G1" & to_group == "G2"]
  expect_equal(row$mean_salary_t0,         1500)
  expect_equal(row$mean_salary_t1,         1700)
  expect_equal(row$mean_salary_change,      200)
  expect_equal(row$median_salary_change,    200)
  expect_equal(row$mean_salary_pct_change,  0.15)
})

test_that("salary: asymmetric pct changes aggregated correctly", {
  # P1: G1→G2, salary 1000→1500, change = +500, pct = 0.50
  # P3: G1→G2, salary 4000→4400, change = +400, pct = 0.10
  # mean_salary_pct_change = (0.50 + 0.10) / 2 = 0.30
  # median_salary_change   = median(500, 400)   = 450
  dt <- data.table::rbindlist(list(
    make_panel_sal("P1", "2015-01-01", "G1", salary = 1000),
    make_panel_sal("P3", "2015-01-01", "G1", salary = 4000),
    make_panel_sal("P2", "2015-01-01", "G2", salary = 9000),
    make_panel_sal("P1", "2016-01-01", "G2", salary = 1500),
    make_panel_sal("P3", "2016-01-01", "G2", salary = 4400),
    make_panel_sal("P2", "2016-01-01", "G2", salary = 9000)
  ))
  out <- estimate_transition_rates(dt, group_cols = "paygrade", salary_col = "salary")
  row <- out[from_group == "G1" & to_group == "G2"]
  expect_equal(row$mean_salary_pct_change, 0.30)
  expect_equal(row$median_salary_change,   450)
})

# ---------------------------------------------------------------------------
# salary_col — multi-contract summation within person-group
# ---------------------------------------------------------------------------
test_that("salary: multi-contract person has salary summed before state construction", {
  # P1 has two active contracts at T0 in G1 (salary 600 + 400 = 1000 effective)
  # P1 moves to G2 at T1 with salary 1200
  dt <- data.table::rbindlist(list(
    make_panel_sal("P1", "2015-01-01", "G1", salary = 600),
    make_panel_sal("P1", "2015-01-01", "G1", salary = 400),  # second contract, same person/group/date
    make_panel_sal("P2", "2015-01-01", "G2", salary = 2000),
    make_panel_sal("P1", "2016-01-01", "G2", salary = 1200),
    make_panel_sal("P2", "2016-01-01", "G2", salary = 2000)
  ))
  out <- estimate_transition_rates(dt, group_cols = "paygrade", salary_col = "salary")
  row <- out[from_group == "G1" & to_group == "G2"]
  # sum of P1's T0 contracts = 1000; mean over one mover = 1000
  expect_equal(row$mean_salary_t0, 1000)
  expect_equal(row$mean_salary_change, 200)
})

# ---------------------------------------------------------------------------
# salary_col — exiting persons do not contribute to salary stats
# ---------------------------------------------------------------------------
test_that("salary: person who exits at T1 does not appear in salary calculations", {
  # P1 exits (not at T1), P2 moves G1→G2
  # salary stats should reflect P2 only
  dt <- data.table::rbindlist(list(
    make_panel_sal("P1", "2015-01-01", "G1", salary = 9999),  # exits — should not affect stats
    make_panel_sal("P2", "2015-01-01", "G1", salary = 1000),
    make_panel_sal("P3", "2015-01-01", "G2", salary = 5000),
    make_panel_sal("P2", "2016-01-01", "G2", salary = 1200),  # P2 moved; P1 absent
    make_panel_sal("P3", "2016-01-01", "G2", salary = 5000)
  ))
  out <- estimate_transition_rates(dt, group_cols = "paygrade", salary_col = "salary")
  row <- out[from_group == "G1" & to_group == "G2"]
  # Only P2 is a mover; P1 exits before T1 and should not factor into salary
  expect_equal(row$mean_salary_t0, 1000)
  expect_equal(row$n_moves, 1L)
})

# ---------------------------------------------------------------------------
# estimate_transition_rates() on both backends: a hand-calculated table, and
# the data.frame and tbl_dbi (duckdb) methods agreeing on a messy panel
# ---------------------------------------------------------------------------

# a deliberately messy contracts panel: people missing from some snapshots,
# ~15% holding a second contract (often in another paygrade), NA paygrades,
# inactive / expired / not-yet-started contracts, NA contract types, and
# zero or missing salaries
messy_contracts <- function(n_people = 120, seed = 11) {
  set.seed(seed)
  dates <- as.Date(sprintf("%d-01-01", 2015:2019))
  panel <- data.table::rbindlist(lapply(dates, function(d) {
    present <- sample(n_people, round(0.85 * n_people))
    snap <- data.table::data.table(personnel_id = sprintf("P%03d", present), ref_date = d)
    rbind(snap, snap[sample(.N, round(0.15 * .N))])
  }))
  n <- nrow(panel)
  panel[, `:=`(
    paygrade = sample(c("G1", "G2", "G3", NA), n, TRUE, prob = c(0.35, 0.3, 0.3, 0.05)),
    est_id = sample(c("E1", "E2"), n, TRUE),
    salary = round(stats::runif(n, 500, 5000)),
    start_date = ref_date - sample(c(-30L, 1:3000), n, TRUE, prob = c(0.05, rep(0.95 / 3000, 3000))),
    end_date = ref_date + sample(c(NA, -10L, 400L), n, TRUE, prob = c(0.85, 0.07, 0.08)),
    contract_type = sample(c("permanent", "fixed-term", "inactive", NA), n, TRUE,
                           prob = c(0.6, 0.3, 0.07, 0.03))
  )]
  panel[sample(n, round(0.05 * n)), salary := 0]
  panel[sample(n, round(0.05 * n)), salary := NA]
  panel[]
}

transition_backends <- c("data.frame", "duckdb")

# run estimate_transition_rates() on `data` or a duckdb copy of it, returning a
# keyed data.table like the data.frame method's
run_transition_rates <- function(backend, data, ...) {
  if (backend == "duckdb") {
    skip_if_not_installed("duckdb")
    skip_if_not_installed("dbplyr")
    con <- suppressMessages(DBI::dbConnect(duckdb::duckdb()))
    on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
    DBI::dbWriteTable(con, "contracts", as.data.frame(data))
    data <- dplyr::tbl(con, "contracts")
  }
  out <- data.table::as.data.table(dplyr::collect(estimate_transition_rates(data, ...)))
  data.table::setkeyv(out, c("from_group", "to_group", "from_period", "to_period"))
  out[]
}

# three snapshots covering every rule, with the expected table worked out by
# hand below:
#   2015 -> 2016
#     G1 at risk: P1, P2, P3 (P4's contract is inactive)        n_pop 3
#     G2 at risk: P3, P8 (P5's contract has ended, P6's has not
#                 started, P7's paygrade is NA)                 n_pop 2
#     P1 G1 -> G2 (1000 -> 1500); P3 G1 -> G2 (500 -> 1300), and
#     P3 G2 -> G2 is a stay; P2 stays in G1; P8 leaves
#   2016 -> 2017
#     G2 at risk: P1, P3, P4, P5, P6, P7                        n_pop 6
#     P1 G2 -> G3 (1500 -> 2000); P2 leaves G1; P8 is back in 2017
#     after a gap, which is not a move
hand_transition_panel <- function() {
  d1 <- "2015-01-01"; d2 <- "2016-01-01"; d3 <- "2017-01-01"
  data.table::rbindlist(list(
    make_panel_sal("P1", d1, "G1", 1000),
    make_panel_sal("P2", d1, "G1", 2000),
    make_panel_sal("P3", d1, "G1", 500),
    make_panel_sal("P3", d1, "G2", 700),
    make_panel_sal("P4", d1, "G1", 900, ctype = "inactive"),
    make_panel_sal("P5", d1, "G2", 900, end_date = "2014-12-31"),
    make_panel_sal("P6", d1, "G2", 900, start_date = "2015-06-01"),
    make_panel_sal("P7", d1, NA_character_, 900),
    make_panel_sal("P8", d1, "G2", 3000),
    make_panel_sal("P1", d2, "G2", 1500),
    make_panel_sal("P2", d2, "G1", 2000),
    make_panel_sal("P3", d2, "G2", 1300),
    make_panel_sal("P4", d2, "G2", 900),
    make_panel_sal("P5", d2, "G2", 900),
    make_panel_sal("P6", d2, "G2", 900),
    make_panel_sal("P7", d2, "G2", 900),
    make_panel_sal("P1", d3, "G3", 2000),
    make_panel_sal("P3", d3, "G2", 1300),
    make_panel_sal("P4", d3, "G2", 900),
    make_panel_sal("P5", d3, "G2", 900),
    make_panel_sal("P6", d3, "G2", 900),
    make_panel_sal("P7", d3, "G2", 900),
    make_panel_sal("P8", d3, "G3", 3000)
  ))
}

hand_transition_expected <- function(salary = FALSE) {
  out <- data.table::data.table(
    from_group = c("G1", "G2"),
    to_group = c("G2", "G3"),
    transition_rate = c(2 / 3, 1 / 6),
    from_period = as.Date(c("2015-01-01", "2016-01-01")),
    to_period = as.Date(c("2016-01-01", "2017-01-01")),
    n_pop = c(3L, 6L),
    n_moves = c(2L, 1L)
  )
  if (salary) {
    out[, `:=`(
      mean_salary_t0 = c((1000 + 500) / 2, 1500),
      mean_salary_t1 = c((1500 + 1300) / 2, 2000),
      mean_salary_change = c((500 + 800) / 2, 500),
      median_salary_change = c((500 + 800) / 2, 500),
      mean_salary_pct_change = c((0.5 + 1.6) / 2, 1 / 3)
    )]
  }
  data.table::setkeyv(out, c("from_group", "to_group", "from_period", "to_period"))
  out[]
}

for (backend in transition_backends) {
  test_that(paste0("matches a hand-calculated table on a panel covering every rule (", backend, ")"), {
    panel <- hand_transition_panel()
    expect_equal(
      run_transition_rates(backend, panel, group_cols = "paygrade"),
      hand_transition_expected()
    )
    expect_equal(
      run_transition_rates(backend, panel, group_cols = "paygrade", salary_col = "salary"),
      hand_transition_expected(salary = TRUE)
    )
  })

  test_that(paste0("a person holding two positions at T0 counts in both (", backend, ")"), {
    # P1 holds G1 and G2 in 2015 and only G2 in 2016: G1 -> G2 is a move,
    # and P1 is at risk in both G1 and G2
    dt <- data.table::rbindlist(list(
      make_panel("P1", "2015-01-01", "G1"),
      make_panel("P1", "2015-01-01", "G2"),
      make_panel("P2", "2015-01-01", "G1"),
      make_panel("P1", "2016-01-01", "G2"),
      make_panel("P2", "2016-01-01", "G1")
    ))
    out <- run_transition_rates(backend, dt, group_cols = "paygrade")
    expect_equal(out$from_group, "G1")
    expect_equal(out$to_group, "G2")
    expect_equal(out$n_pop, 2L)
    expect_equal(out$n_moves, 1L)
  })

  test_that(paste0("a gap in a person's records is not a move (", backend, ")"), {
    # P1 is in G1 in 2015, missing in 2016, in G2 in 2017
    dt <- data.table::rbindlist(list(
      make_panel("P1", "2015-01-01", "G1"),
      make_panel("P2", "2015-01-01", "G1"),
      make_panel("P2", "2016-01-01", "G1"),
      make_panel("P1", "2017-01-01", "G2"),
      make_panel("P2", "2017-01-01", "G1")
    ))
    expect_equal(nrow(run_transition_rates(backend, dt, group_cols = "paygrade")), 0L)
  })

  test_that(paste0("zero and missing salaries follow R's rules (", backend, ")"), {
    # P1 0 -> 0 gives a NaN % change, which mean(na.rm = TRUE) drops; P3
    # 0 -> 50 gives Inf, which it keeps. P4's T0 salary is missing, so its
    # sum is 0, as sum(na.rm = TRUE) gives
    dt <- data.table::rbindlist(list(
      make_panel_sal("P1", "2015-01-01", "G1", salary = 0),
      make_panel_sal("P3", "2015-01-01", "G1", salary = 0),
      make_panel_sal("P4", "2015-01-01", "G3", salary = NA_real_),
      make_panel_sal("P1", "2016-01-01", "G2", salary = 0),
      make_panel_sal("P3", "2016-01-01", "G2", salary = 50),
      make_panel_sal("P4", "2016-01-01", "G2", salary = 100)
    ))
    out <- run_transition_rates(backend, dt, group_cols = "paygrade", salary_col = "salary")
    # G1 -> G2: P1 (0 -> 0) and P3 (0 -> 50); G3 -> G2: P4 (NA -> 100)
    expect_equal(out$from_group, c("G1", "G3"))
    expect_equal(out$n_moves, c(2L, 1L))
    expect_equal(out$mean_salary_t0, c(0, 0))
    expect_equal(out$mean_salary_t1, c(25, 100))
    expect_equal(out$mean_salary_change, c(25, 100))
    expect_equal(out$median_salary_change, c(25, 100))
    expect_equal(out$mean_salary_pct_change, c(Inf, Inf))
  })
}

test_that("the data.frame and duckdb methods agree on a messy panel", {
  panel <- messy_contracts()
  for (group_cols in list("paygrade", c("est_id", "paygrade"))) {
    for (salary_col in list(NULL, "salary")) {
      expect_equal(
        run_transition_rates("duckdb", panel, group_cols = group_cols, salary_col = salary_col),
        run_transition_rates("data.frame", panel, group_cols = group_cols, salary_col = salary_col)
      )
    }
  }
})

test_that("tbl_dbi input returns a lazy table", {
  skip_if_not_installed("duckdb")
  skip_if_not_installed("dbplyr")
  con <- suppressMessages(DBI::dbConnect(duckdb::duckdb()))
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  DBI::dbWriteTable(con, "contracts", as.data.frame(two_snap_mover()))
  out <- estimate_transition_rates(dplyr::tbl(con, "contracts"), group_cols = "paygrade")
  expect_s3_class(out, "tbl_lazy")
})

test_that("the caller's data.table is not modified", {
  panel <- messy_contracts()
  before <- data.table::copy(panel)
  estimate_transition_rates(panel, group_cols = "paygrade", salary_col = "salary")
  expect_equal(panel, before)
  expect_null(data.table::key(panel))
})

test_that("estimate_movement_rates() is deprecated but keeps its movement_rate column", {
  lifecycle::expect_deprecated(
    old <- estimate_movement_rates(two_snap_mover(), group_cols = "paygrade")
  )
  new <- estimate_transition_rates(two_snap_mover(), group_cols = "paygrade")

  expect_equal(old[["movement_rate"]], new[["transition_rate"]])
  expect_false("transition_rate" %in% names(old))
  expect_equal(data.table::key(old), data.table::key(new))
})
