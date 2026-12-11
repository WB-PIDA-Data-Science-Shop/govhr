# ---- "no grouping" convention ------------------------------------------------
# Module sidebars pass input$group_filter straight through, and its "All" option
# is the string "ref_date", never NULL. Every plot helper must therefore treat
# "ref_date" as "no grouping" -- a helper that only checks for NULL tries to
# facet or colour by a column the summary frames need not carry.

binned <- tibble::tibble(
  bin = c(0, 100, 200, 0, 100, 200),
  count = c(3L, 5L, 2L, 1L, 4L, 6L),
  pct = c(0.3, 0.5, 0.2, 0.1, 0.4, 0.6),
  cum_pct = c(0.3, 0.8, 1.0, 0.1, 0.5, 1.0),
  paygrade = rep(c("G1", "G2"), each = 3)
)

test_that("plot_histogram treats ref_date as no grouping", {
  # the cached percentile frame carries no ref_date column at all, so faceting
  # by it errored on the equity panel's first paint
  ungrouped <- binned[binned$paygrade == "G1", c("bin", "count", "pct", "cum_pct")]

  expect_no_error(plot_histogram(ungrouped, "histogram", group_col = "ref_date"))
  expect_no_error(plot_histogram(ungrouped, "cumulative", group_col = NULL))
})

test_that("plot_histogram facets when a real group is supplied", {
  built <- ggplot2::ggplot_build(
    ggplot2::ggplot(binned, ggplot2::aes(x = .data[["bin"]], y = .data[["pct"]])) +
      ggplot2::geom_col() +
      ggplot2::facet_wrap(ggplot2::vars(.data[["paygrade"]]))
  )
  expect_equal(nrow(built$layout$layout), 2L)

  expect_no_error(plot_histogram(binned, "histogram", group_col = "paygrade"))
})

# ---- forecast data -------------------------------------------------------------
# With a `scenario` column, each decile, bin or group gets one bar or range per
# scenario, side by side: observed data in dark grey, each scenario in its own
# colour. Without one, the plots are as before.

forecast_deciles <- data.frame(
  decile = rep(1:2, 3),
  scenario = rep(c(NA, "Status quo", "Policy A"), each = 2),
  mean_value = c(10, 20, 11, 22, 9, 18),
  stringsAsFactors = FALSE
)

test_that("plot_decile draws one bar per scenario, side by side", {
  p <- plot_decile(forecast_deciles, group_col = "ref_date")

  expect_s3_class(p$layers[[1]]$position, "PositionDodge")
  expect_equal(p$labels$fill, "Scenario")
  expect_setequal(ggplot2::layer_data(p, 1)$fill, c("grey30", "#C34729", "#F5C6A0"))

  # without scenarios: one orange bar per decile, as before
  plain <- plot_decile(forecast_deciles[is.na(forecast_deciles$scenario), c("decile", "mean_value")], group_col = "ref_date")
  expect_equal(plain$layers[[1]]$aes_params$fill, "#C34729")
})

test_that("plot_histogram draws one bar per scenario, side by side", {
  forecast_bins <- data.frame(
    bin = rep(c(0, 100), 3),
    scenario = rep(c(NA, "Status quo", "Policy A"), each = 2),
    pct = c(0.4, 0.6, 0.5, 0.5, 0.3, 0.7),
    cum_pct = c(0.4, 1, 0.5, 1, 0.3, 1),
    stringsAsFactors = FALSE
  )

  p <- plot_histogram(forecast_bins, "histogram")
  expect_s3_class(p$layers[[1]]$position, "PositionDodge")
  expect_equal(p$labels$fill, "Scenario")
  expect_setequal(ggplot2::layer_data(p, 1)$fill, c("grey30", "#C34729", "#F5C6A0"))

  # without scenarios: stacked, as before
  plain <- plot_histogram(binned, "histogram", group_col = "paygrade")
  expect_s3_class(plain$layers[[1]]$position, "PositionStack")
})

test_that("plot_compression_ratio draws one range per scenario, side by side", {
  ratios <- data.frame(
    ref_date = as.Date(c("2020-01-01", "2021-01-01", "2022-01-01", "2022-01-01")),
    scenario = c(NA, NA, "Status quo", "Policy A"),
    percentile_lower = c(1, 2, 3, 4),
    percentile_50 = c(5, 6, 7, 8),
    percentile_upper = c(9, 10, 11, 12),
    stringsAsFactors = FALSE
  )

  p <- plot_compression_ratio(ratios, group_col = "ref_date")

  # dates become categories, so the two 2022 ranges sit side by side
  expect_s3_class(p$data$ref_date, "factor")
  expect_s3_class(p$layers[[1]]$position, "PositionDodge")
  points <- ggplot2::layer_data(p, 1)
  expect_equal(points$colour[order(points$x)], c("grey30", "grey30", "#F5C6A0", "#C34729"))
  expect_equal(p$labels$colour, "Scenario")
  # the two 2022 ranges are offset from each other
  expect_false(points$y[points$x == 7] == points$y[points$x == 8])

  # without scenarios: a date axis and orange ranges, as before
  plain <- plot_compression_ratio(ratios[1:2, names(ratios) != "scenario"], group_col = "ref_date")
  expect_s3_class(plain$data$ref_date, "Date")
  expect_equal(plain$layers[[1]]$aes_params$colour, "#C34729")
})

test_that("plot_compression_ratio draws every group in orange without scenarios", {
  ratios <- data.frame(
    paygrade = c("G1", "G2", "G3"),
    percentile_lower = c(1, 2, 3),
    percentile_50 = c(5, 6, 7),
    percentile_upper = c(9, 10, 11)
  )
  p <- plot_compression_ratio(ratios, group_col = "paygrade")

  expect_equal(unique(ggplot2::layer_data(p, 1)$colour), "#C34729")
  expect_equal(unique(ggplot2::layer_data(p, 2)$colour), "#C34729")
  expect_null(p$labels$colour)
})
