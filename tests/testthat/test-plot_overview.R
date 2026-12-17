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

# A `scenario` column marks the forecast: missing on observed rows, naming the
# scenario on simulated ones. History is a solid black line and each scenario
# a dashed line in its own colour, starting from the last observed point (2021)
# so it joins the history line at the vertical line.

forecast_trend <- data.frame(
  ref_date = as.Date(rep(
    c("2020-01-01", "2021-01-01", "2022-01-01", "2023-01-01", "2022-01-01", "2023-01-01"),
    2
  )),
  group = rep(c("A", "B"), each = 6),
  scenario = rep(c(NA, NA, "Status quo", "Status quo", "Policy A", "Policy A"), 2),
  value = c(10, 12, 13, 15, 14, 17, 20, 21, 23, 24, 22, 20),
  stringsAsFactors = FALSE
)

observed_trend <- forecast_trend[is.na(forecast_trend[["scenario"]]), ]

test_that("plot_trend without scenario draws a single line layer", {
  unmarked <- observed_trend[names(observed_trend) != "scenario"]
  p <- plot_trend(unmarked, group_col = "group")

  expect_length(p$layers, 1)
  expect_equal(p$labels$x, "Time")
  expect_equal(p$data, unmarked)
})

test_that("plot_trend draws a scenario column missing on every row as if absent", {
  p <- plot_trend(observed_trend, group_col = "group")

  expect_length(p$layers, 1)
  expect_equal(p$labels$x, "Time")
})

test_that("plot_trend draws history solid and each scenario dashed from the last observed point", {
  group_a <- forecast_trend[forecast_trend[["group"]] == "A", ]
  p <- plot_trend(group_a, group_col = "ref_date")

  layer_geoms <- sapply(p$layers, \(l) class(l$geom)[1])
  expect_equal(unname(layer_geoms), c("GeomLine", "GeomLine", "GeomVline"))

  # history: observed rows only, in black
  expect_true(all(is.na(p$data[["scenario"]])))
  expect_equal(range(p$data[["ref_date"]]), as.Date(c("2020-01-01", "2021-01-01")))
  expect_equal(unique(ggplot2::layer_data(p, 1)[["colour"]]), "black")

  # each scenario starts at the last observed point, 2021 at 12
  simulated <- p$layers[[2]]$data
  simulated <- simulated[order(simulated[["scenario"]], simulated[["ref_date"]]), ]
  expect_equal(
    simulated[["ref_date"]],
    as.Date(rep(c("2021-01-01", "2022-01-01", "2023-01-01"), 2))
  )
  expect_equal(simulated[["scenario"]], rep(c("Policy A", "Status quo"), each = 3))
  expect_equal(simulated[["value"]], c(12, 14, 17, 12, 13, 15))

  # dashed, one colour per scenario
  expect_equal(p$layers[[2]]$aes_params$linetype, "dashed")
  expect_length(unique(ggplot2::layer_data(p, 2)[["colour"]]), 2)

  expect_equal(p$layers[[3]]$data[["xintercept"]], as.Date("2021-01-01"))
  expect_equal(p$labels$x, "Projection Start Date: Jan 2021")
  expect_equal(p$labels$colour, "Scenario")
})

test_that("plot_trend gives each group its own panel when there are scenarios", {
  p <- plot_trend(forecast_trend, group_col = "group")

  expect_s3_class(p$facet, "FacetWrap")
  expect_equal(nrow(ggplot2::ggplot_build(p)$layout$layout), 2)

  # colour shows the scenario, so history stays black in every panel
  history <- ggplot2::layer_data(p, 1)
  expect_equal(unique(history[["colour"]]), "black")
  expect_setequal(unique(history[["PANEL"]]), factor(1:2))

  # every group gets a starting point for every scenario: 2 x 2 copies
  simulated <- p$layers[[2]]$data
  expect_equal(sum(simulated[["ref_date"]] == as.Date("2021-01-01")), 4)
})

test_that("plot_trend forecast marking converts to plotly", {
  skip_if_not_installed("plotly")

  group_a <- forecast_trend[forecast_trend[["group"]] == "A", ]
  built <- plotly::plotly_build(
    plotly::ggplotly(plot_trend(group_a, group_col = "ref_date"))
  )
  dashes <- sapply(built$x$data, \(trace) trace$line$dash)
  in_legend <- sapply(built$x$data, \(trace) isTRUE(trace$showlegend))

  # history solid without a legend entry, one dashed trace per scenario with
  # one, then the vertical line
  expect_equal(dashes, c("solid", "dash", "dash", "dash"))
  expect_equal(in_legend, c(FALSE, TRUE, TRUE, FALSE))

  expect_no_error(
    plotly::ggplotly(plot_trend(forecast_trend, group_col = "group", toggle_growth = TRUE))
  )
  expect_no_error(
    plotly::ggplotly(plot_trend(group_a, group_col = "ref_date", toggle_growth = TRUE))
  )
})

# ---- plot_bar_total ----------------------------------------------------------

test_that("plot_bar_total returns a ggplot with a GeomCol layer", {
  cs <- compute_cross_section_summary(test_data, group_col = "group")
  p <- plot_bar_total(cs, group_col = "group", x_label = "Headcount")
  layer_geoms <- sapply(p$layers, \(l) class(l$geom)[1])
  expect_s3_class(p, "ggplot")
  expect_true("GeomCol" %in% layer_geoms)

  # without scenarios: one plain bar per group, full width, as before
  expect_length(p$layers, 1)
  expect_null(p$mapping$fill)
  bars <- ggplot2::layer_data(p, 1)
  expect_equal(nrow(bars), 2)
  expect_length(unique(bars$fill), 1)
  expect_equal(bars$ymax - bars$ymin, c(0.9, 0.9))
})

# Each group gets one bar per scenario, side by side: observed data in dark
# grey, each scenario in its own colour. The row with a missing group is
# dropped, as before.
test_that("plot_bar_total draws one bar per scenario, side by side", {
  totals <- data.frame(
    group = c("A", "A", "A", "B", NA),
    scenario = c(NA, "Status quo", "Policy A", NA, "Status quo"),
    value = c(5, 6, 4, 3, 9),
    stringsAsFactors = FALSE
  )

  p <- plot_bar_total(totals, group_col = "group")

  expect_equal(
    as.character(p$data[["scenario"]]),
    c("Observed", "Status quo", "Policy A", "Observed")
  )
  expect_s3_class(p$layers[[1]]$position, "PositionDodge")
  expect_equal(p$labels$fill, "Scenario")

  # group A's bars read top down as in the legend: Observed, Policy A,
  # Status quo
  # (group B is the single bar of value 3)
  bars <- ggplot2::layer_data(p, 1)
  group_a <- bars[bars$xmax != 3, ]
  group_a <- group_a[order(group_a$y, decreasing = TRUE), ]
  expect_equal(group_a$fill, c("grey30", "#C34729", "#F5C6A0"))

  # a scenario column missing on every row draws as if it were absent
  observed <- totals[is.na(totals[["scenario"]]), ]
  expect_null(plot_bar_total(observed, group_col = "group")$mapping$fill)
})

test_that(".scenario_colours gives observed grey and each scenario its own colour", {
  expect_equal(
    .scenario_colours(c(NA, "Status quo", "Policy A", "Status quo")),
    c(Observed = "grey30", `Policy A` = "#C34729", `Status quo` = "#F5C6A0")
  )
})

test_that(".label_scenarios orders observed first, then each scenario", {
  labelled <- .label_scenarios(
    data.frame(scenario = c("Status quo", NA, "Policy A"), stringsAsFactors = FALSE)
  )
  expect_equal(as.character(labelled$scenario), c("Status quo", "Observed", "Policy A"))
  expect_equal(levels(labelled$scenario), c("Observed", "Policy A", "Status quo"))

  # no scenarios: data unchanged, and nothing added to a plot
  plain <- data.frame(value = 1:2)
  expect_identical(.label_scenarios(plain), plain)
  all_missing <- data.frame(scenario = c(NA, NA))
  expect_identical(.label_scenarios(all_missing), all_missing)
  expect_null(.scenario_scale(plain))
  expect_null(.scenario_scale(all_missing))
})

test_that(".scenario_scale maps scenario to fill or colour", {
  labelled <- .label_scenarios(
    data.frame(x = 1:3, y = 1:3, scenario = c(NA, "Policy A", "Status quo"))
  )
  p <- ggplot2::ggplot(labelled, ggplot2::aes(.data$x, .data$y)) +
    ggplot2::geom_point() +
    .scenario_scale(labelled, "colour")

  expect_equal(p$labels$colour, "Scenario")
  expect_equal(ggplot2::layer_data(p, 1)$colour, c("grey30", "#C34729", "#F5C6A0"))
})

# ---- plot_bar_growth ---------------------------------------------------------

test_that("plot_bar_growth returns a ggplot with a GeomVline layer at 0", {
  growth <- compute_growth(test_data, group_col = "group", measure_col = "salary")
  p <- plot_bar_growth(growth, group_col = "group")
  expect_s3_class(p, "ggplot")
  layer_geoms <- sapply(p$layers, \(l) class(l$geom)[1])
  expect_true("GeomVline" %in% layer_geoms)

  # without scenarios: one bar per group in one colour, no legend
  expect_length(unique(ggplot2::layer_data(p, 1)$fill), 1)
  expect_null(p$labels$fill)
})

test_that("plot_bar_growth draws one bar per scenario, side by side", {
  growth <- data.frame(
    group = rep(c("A", "B"), 3),
    scenario = rep(c(NA, "Status quo", "Policy A"), each = 2),
    growth_rate = c(10, 5, 20, 8, -3, 0)
  )
  p <- plot_bar_growth(growth, group_col = "group")

  expect_s3_class(p$layers[[1]]$position, "PositionDodge")
  expect_equal(p$labels$fill, "Scenario")
  expect_setequal(ggplot2::layer_data(p, 1)$fill, c("grey30", "#C34729", "#F5C6A0"))
})

