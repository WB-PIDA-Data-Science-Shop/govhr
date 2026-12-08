test_data <- data.frame(
  ref_date = as.Date(c(
    "2020-01-01", "2020-01-01", "2021-01-01", "2021-01-01",
    "2022-01-01", "2022-01-01"
  )),
  group = c("A", "B", "A", "B", "A", "B"),
  salary = c(100, 200, 150, 250, 120, 300),
  stringsAsFactors = FALSE
)

# ---- plot_trend --------------------------------------------------------------

test_that("plot_trend returns a ggplot object", {
  summary <- compute_trend_summary(test_data, group_col = "ref_date")
  expect_s3_class(plot_trend(summary, group_col = "ref_date"), "ggplot")
})

test_that("plot_trend toggle_growth adds a hline layer", {
  summary <- compute_trend_summary(test_data, group_col = "ref_date")
  p <- plot_trend(summary, group_col = "ref_date", toggle_growth = TRUE)
  layer_geoms <- sapply(p$layers, \(l) class(l$geom)[1])
  expect_true("GeomHline" %in% layer_geoms)
})

# A `forecast_start` column marks the forecast: solid line up to the date,
# dashed line from it, and a vertical line at it. 2021 is the start date, so it
# is in both lines and they join.

forecast_trend <- data.frame(
  ref_date = as.Date(rep(c("2020-01-01", "2021-01-01", "2022-01-01", "2023-01-01"), 2)),
  group = rep(c("A", "B"), each = 4),
  value = c(10, 12, 13, 15, 20, 21, 23, 24),
  forecast_start = as.Date("2021-01-01"),
  stringsAsFactors = FALSE
)

test_that("plot_trend without forecast_start draws a single line layer", {
  unmarked <- forecast_trend[names(forecast_trend) != "forecast_start"]
  p <- plot_trend(unmarked, group_col = "group")

  expect_length(p$layers, 1)
  expect_equal(p$labels$x, "Time")
  expect_equal(p$data, unmarked)
})

test_that("plot_trend marks the forecast when forecast_start exists", {
  p <- plot_trend(forecast_trend, group_col = "group")

  layer_geoms <- sapply(p$layers, \(l) class(l$geom)[1])
  expect_equal(unname(layer_geoms), c("GeomLine", "GeomLine", "GeomVline"))

  # solid line up to the start date, dashed line from it
  expect_equal(
    range(p$data[["ref_date"]]),
    as.Date(c("2020-01-01", "2021-01-01"))
  )
  expect_equal(
    range(p$layers[[2]]$data[["ref_date"]]),
    as.Date(c("2021-01-01", "2023-01-01"))
  )
  expect_equal(p$layers[[2]]$aes_params$linetype, "dashed")

  # the dashed lines add no legend entries
  expect_false(p$layers[[2]]$show.legend)

  expect_equal(p$layers[[3]]$data[["xintercept"]], as.Date("2021-01-01"))
  expect_equal(p$labels$x, "Time (dashed: forecast from Jan 2021)")
})

test_that("plot_trend forecast marking converts to plotly", {
  skip_if_not_installed("plotly")

  built <- plotly::plotly_build(
    plotly::ggplotly(plot_trend(forecast_trend, group_col = "group"))
  )
  dashes <- sapply(built$x$data, \(trace) trace$line$dash)
  in_legend <- sapply(built$x$data, \(trace) isTRUE(trace$showlegend))

  # one solid and one dashed line per group, then the vertical line
  expect_equal(dashes, c("solid", "solid", "dash", "dash", "dash"))
  expect_equal(in_legend, c(TRUE, TRUE, FALSE, FALSE, FALSE))

  ungrouped <- forecast_trend[forecast_trend[["group"]] == "A", ]
  expect_no_error(
    plotly::ggplotly(plot_trend(ungrouped, group_col = "ref_date", toggle_growth = TRUE))
  )
})

# ---- plot_bar_total ----------------------------------------------------------

test_that("plot_bar_total returns a ggplot with a GeomCol layer", {
  cs <- compute_cross_section_summary(test_data, group_col = "group")
  p <- plot_bar_total(cs, group_col = "group", x_label = "Headcount")
  layer_geoms <- sapply(p$layers, \(l) class(l$geom)[1])
  expect_s3_class(p, "ggplot")
  expect_true("GeomCol" %in% layer_geoms)
})

# ---- plot_bar_growth ---------------------------------------------------------

test_that("plot_bar_growth returns a ggplot with a GeomVline layer at 0", {
  growth <- compute_growth(test_data, group_col = "group", measure_col = "salary")
  p <- plot_bar_growth(growth, group_col = "group")
  expect_s3_class(p, "ggplot")
  layer_geoms <- sapply(p$layers, \(l) class(l$geom)[1])
  expect_true("GeomVline" %in% layer_geoms)
})

