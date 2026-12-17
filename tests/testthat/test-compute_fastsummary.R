library(testthat)
library(data.table)

# Sample data
dt <- data.table(
  x = 1:6,
  y = c(2, 4, 6, 8, 10, 12),
  group = c("A", "A", "A", "B", "B", "B")
)

# Define a simple custom function
cv_fun <- function(x) sd(x) / mean(x)

test_that("compute_fastsummary returns correct structure", {
  res <- compute_fastsummary(dt, cols = c("x", "y"), group_cols = "group", fns = c("mean", "sd"))
  expect_s3_class(res, "data.table")
  expect_true(all(c("group", "indicator", "value") %in% names(res)))
})

test_that("compute_fastsummary handles long and wide outputs as expected", {
  def_fns <- c("mean", "sd")

  long_res <- compute_fastsummary(dt, 
                                  cols = c("x", "y"), 
                                  group_cols = "group", 
                                  output = "long", 
                                  fns = def_fns)
  wide_res <- compute_fastsummary(dt, 
                                  cols = c("x", "y"), 
                                  group_cols = "group", 
                                  output = "wide",
                                  fns = def_fns)
  
  x <- sum(unique(long_res$indicator) |> as.character() %in% colnames(wide_res))
  
  expect_equal(x, length(unique(long_res$indicator)))  
  
})

test_that("compute_fastsummary returns tibble if tbl = TRUE", {
  res_tbl <- compute_fastsummary(dt, cols = "x", group_cols = "group", tbl = TRUE, fns = c("sd", "mean"))
  expect_s3_class(res_tbl, "tbl_df")
})

test_that("compute_fastsummary works with both default and user-defined functions", {

  # user-defined indicator
  newind <- function(x) sd(x) * 10 / mean(x)

  res <- compute_fastsummary(
    dt,
    cols = c("x", "y"),
    fns = list("mean", newind = ~ sd(.x) * 10 / mean(.x)),
    group_cols = "group",
    output = "long"
  )

  # 1. Output should be a data.table (default)
  expect_s3_class(res, "data.table")

  # 2. Check expected indicator names
  expected_inds <- c("x_mean", "y_mean", "x_newind", "y_newind")
  expect_true(all(expected_inds %in% res$indicator))

  # 3. Row count should be: (# groups) * (# cols) * (# functions)
  expect_equal(
    nrow(res),
    length(unique(dt$group)) * length(c("x", "y")) * 2  # mean + newind
  )

  # 4. Values should be numeric for these indicators
  expect_type(res$value, "double")

  # 5. Ensure the custom function actually computes different values than mean
  expect_true(any(res[indicator == "x_newind", value] != res[indicator == "x_mean", value]))
})

# The default functions are written out as plain calls, such as
# sum(x, na.rm = TRUE), so data.table's GForce can compute them for all groups
# at once. The results must match the same statistics computed group by group
# in base R, missing values included.
test_that("compute_fastsummary defaults match base R group by group", {
  with_na <- data.table(
    x = c(1, NA, 3, 4, 5, 6, 10),
    group = c("A", "A", "A", "B", "B", "B", "B")
  )
  fns <- c("sum", "mean", "median", "min", "max", "var", "sd", "count")

  res <- compute_fastsummary(with_na, cols = "x", fns = fns, group_cols = "group", output = "wide")

  by_hand <- function(x) {
    c(
      sum = sum(x, na.rm = TRUE), mean = mean(x, na.rm = TRUE),
      median = median(x, na.rm = TRUE), min = min(x, na.rm = TRUE),
      max = max(x, na.rm = TRUE), var = var(x, na.rm = TRUE),
      sd = sd(x, na.rm = TRUE), count = length(x)
    )
  }
  for (g in c("A", "B")) {
    expected <- by_hand(with_na[group == g, x])
    got <- unlist(res[group == g, paste0("x_", fns), with = FALSE])
    expect_equal(unname(got), unname(expected[fns]))
  }
})

test_that("compute_fastsummary lets data.table's GForce compute the defaults", {
  withr::local_options(datatable.verbose = TRUE)
  log <- capture.output(
    compute_fastsummary(dt, cols = "x", fns = c("sum", "mean"), group_cols = "group", output = "wide")
  )
  expect_true(any(grepl("GForce optimized j", log)))
})

# A formula passed in still runs in its own environment, so it can use
# variables from where it was written.
test_that("compute_fastsummary user formulas can use variables from where they were written", {
  k <- 3
  res <- compute_fastsummary(
    dt,
    cols = "x",
    fns = list(scaled = ~ sum(.x) / k),
    group_cols = "group"
  )
  expect_equal(res$value, c(6, 15) / 3)
})

test_that("compute_fastsummary errors on unknown function names", {
  expect_error(
    compute_fastsummary(dt, cols = "x", fns = c("not_a_fn"), group_cols = "group"),
    "Unknown function name"
  )
})
