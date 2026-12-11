#' Plot Height for a Grouped Bar Chart
#'
#' Scales chart height with the number of bars so category labels stay legible.
#'
#' @param data Data frame in which each row becomes one bar.
#'
#' @returns Numeric height in pixels, never below 350.
#'
#' @export
scale_plot_height <- function(data) {
  max(350, nrow(data) * 35 + 100)
}

#' Plot changes as bars above or below zero
#'
#' Draws a proportional change, such as a growth rate, as one bar per value of
#' `x_col`, blue when it is zero or above and orange when it is below.
#'
#' @param data Data frame with the columns named in `x_col`, `y_col` and
#'   `group_cols`.
#' @param x_col Character. Column for the x-axis, usually `"ref_date"`.
#' @param y_col Character. Column holding the change as a proportion, so
#'   `0.1` means 10%.
#' @param group_cols Character vector of columns to split the plot into one
#'   panel per group, or `NULL` (default) for a single panel.
#' @param x_lab,y_lab Character. Axis labels, or `NULL` (default) for none.
#'
#' @returns A ggplot2 object.
#'
#' @details Rows with a missing change, such as the first date, which has no
#'   earlier value to change from, are left out. When `x_col` is `"ref_date"`,
#'   it must be a Date, and the axis is labelled by year.
#'
#'   A `scenario` column marks a forecast, as in govhrcast's simulated data:
#'   missing on observed rows, and naming the scenario on simulated ones. Bars
#'   are then coloured by scenario instead of by sign: observed data in dark
#'   grey and each scenario in its own colour, side by side on the dates they
#'   share. The sign still shows in each bar's direction from zero. To show
#'   only some scenarios, filter `data` first.
#'
#' @examples
#' growth <- data.frame(
#'   ref_date = as.Date(c("2020-01-01", "2021-01-01", "2022-01-01")),
#'   wage_growth = c(NA, 0.05, -0.02)
#' )
#' plot_change(growth, x_col = "ref_date", y_col = "wage_growth", y_lab = "Wage growth")
#'
#' @export
plot_change <- function(
  data,
  x_col,
  y_col,
  group_cols = NULL,
  x_lab = NULL,
  y_lab = NULL
) {
  change_data <- data |>
    # the first period has no prior value to change from, and its NA sign
    # would otherwise fall outside the fill scale
    dplyr::filter(
      !is.na(.data[[y_col]])
    ) |>
    dplyr::mutate(
      change_sign = dplyr::if_else(.data[[y_col]] >= 0, "positive", "negative")
    ) |>
    .label_scenarios()

  plot <- change_data |>
    ggplot2::ggplot(
      ggplot2::aes(x = .data[[x_col]], y = .data[[y_col]])
    )

  # with scenarios: one bar per scenario on each date, side by side, in
  # scenario colours, and the sign shows in the bar's direction. Otherwise
  # blue for growth, orange for decline, as in plot_movement()
  if (is.factor(change_data[["scenario"]])) {
    plot <- plot +
      ggplot2::geom_col(position = "dodge") +
      .scenario_scale(change_data)
  } else {
    plot <- plot +
      ggplot2::geom_col(ggplot2::aes(fill = .data[["change_sign"]])) +
      ggplot2::scale_fill_manual(
        values = c(
          "positive" = "#202d85",
          "negative" = "#de4500"
        )
      ) +
      ggplot2::theme(
        legend.position = "none"
      )
  }

  plot <- plot +
    ggplot2::geom_hline(
      yintercept = 0,
      linetype = "dashed",
      colour = "gray"
    ) +
    ggplot2::labs(
      x = x_lab,
      y = y_lab
    ) +
    ggplot2::scale_y_continuous(
      labels = scales::percent_format(accuracy = 0.1)
    )

  if (x_col == "ref_date") {
    plot <- plot +
      ggplot2::scale_x_date(
        date_breaks = "1 year",
        date_labels = "%Y"
      )
  }

  if (!is.null(group_cols)) {
    plot <- facet_by_group(
      plot,
      change_data,
      group_cols
    )
  }

  plot
}

#' Plot stacked areas over time
#'
#' Draws `y_col` over time as stacked areas, one per value of `fill_col`, such
#' as headcount by contract type.
#'
#' @param data Data frame with the columns named in `x_col`, `y_col` and
#'   `fill_col`.
#' @param x_col Character. Date column for the x-axis. Default `"ref_date"`.
#' @param y_col Character. Column to stack.
#' @param fill_col Character. Column whose values each get their own area, or
#'   `NULL` (default) for a single area.
#' @param x_lab,y_lab Character. Axis labels, or `NULL` (default) for none.
#'
#' @returns A ggplot2 object.
#'
#' @details The x-axis is labelled by year, so `x_col` must be a Date.
#'
#' @examples
#' headcount <- data.frame(
#'   ref_date = as.Date(rep(c("2020-01-01", "2021-01-01"), each = 2)),
#'   contract_type = rep(c("permanent", "temporary"), times = 2),
#'   headcount = c(80, 20, 85, 25)
#' )
#' plot_area(headcount, y_col = "headcount", fill_col = "contract_type", y_lab = "Headcount")
#'
#' @export
plot_area <- function(
  data,
  x_col = "ref_date",
  y_col,
  fill_col = NULL,
  x_lab = NULL,
  y_lab = NULL
) {
  area_aes <- if (is.null(fill_col)) {
    ggplot2::aes(x = .data[[x_col]], y = .data[[y_col]])
  } else {
    ggplot2::aes(x = .data[[x_col]], y = .data[[y_col]], fill = .data[[fill_col]])
  }

  data |>
    ggplot2::ggplot() +
    ggplot2::geom_area(
      area_aes,
      position = "stack"
    ) +
    ggplot2::scale_x_date(
      date_breaks = "1 year",
      date_labels = "%Y"
    ) +
    ggplot2::labs(
      x = x_lab,
      y = y_lab,
      fill = NULL
    ) +
    ggplot2::theme(
      legend.position = "bottom",
      legend.key.width = ggplot2::unit(1, "lines"),
      legend.key.height = ggplot2::unit(1, "lines")
    ) +
    ggplot2::guides(
      fill = ggplot2::guide_legend(
        title.position = "top",
        ncol = 3,
        override.aes = list(linewidth = 6)
      )
    )
}

#' Split a plot into one panel per group
#'
#' Adds a [ggplot2::facet_wrap()] by `group_cols` to `plot`, after checking that
#' `data` has those columns. Used by [plot_change()] and [plot_trend()].
#'
#' @param plot A ggplot2 object.
#' @param data The data drawn in `plot`, checked for `group_cols`.
#' @param group_cols Character vector of the columns to split by.
#'
#' @returns `plot` with the facets added.
#'
#' @keywords internal
facet_by_group <- function(plot, data, group_cols) {
  missing_cols <- setdiff(group_cols, names(data))

  if (length(missing_cols) > 0) {
    rlang::abort(
      paste0("`group_cols` not found in data: ", paste(missing_cols, collapse = ", "))
    )
  }

  plot +
    ggplot2::facet_wrap(
      ggplot2::vars(!!!rlang::syms(group_cols)),
      # occupation group names run long enough to overlap neighbouring strips
      labeller = ggplot2::label_wrap_gen(width = 30)
    )
}

#' Split forecast data into observed and simulated rows
#'
#' Splits data marked with a `scenario` column for plotting: observed rows
#' have a missing scenario, simulated rows name theirs. The last observed point
#' is copied into each scenario, so each scenario's line starts where the
#' history line ends. Used by [plot_trend()].
#'
#' @param data Data frame with `ref_date` and `scenario`, with at least one
#'   observed and one simulated row.
#'
#' @returns A list: `observed`, the observed rows; `simulated`, the simulated
#'   rows with the copied start points; and `forecast_start`, the last observed
#'   date.
#'
#' @importFrom dplyr bind_rows cross_join distinct filter select
#' @importFrom rlang !!
#' @keywords internal
.split_forecast <- function(data) {
  observed <- dplyr::filter(data, is.na(.data[["scenario"]]))
  simulated <- dplyr::filter(data, !is.na(.data[["scenario"]]))

  # the forecast starts at the last observed date
  forecast_start <- max(observed[["ref_date"]])

  # every scenario starts from the last observed point
  start_points <- observed |>
    dplyr::filter(.data[["ref_date"]] == !!forecast_start) |>
    dplyr::select(-"scenario") |>
    dplyr::cross_join(dplyr::distinct(dplyr::select(simulated, "scenario")))

  list(
    observed = observed,
    simulated = dplyr::bind_rows(start_points, simulated),
    forecast_start = forecast_start
  )
}

#' Colours for observed data and each scenario
#'
#' Gives observed data dark grey and each scenario its own colour from the
#' package's orange ramp, in alphabetical order of scenario. Used by
#' [.label_scenarios()] and [.scenario_scale()].
#'
#' @param scenario The `scenario` column: missing on observed rows, naming the
#'   scenario on simulated ones.
#'
#' @returns A named character vector of colours: `Observed` first, then one per
#'   scenario, named by the scenario.
#'
#' @importFrom grDevices colorRampPalette
#' @importFrom stats setNames
#' @keywords internal
.scenario_colours <- function(scenario) {
  scenarios <- sort(unique(scenario[!is.na(scenario)]))
  colours <- grDevices::colorRampPalette(c("#C34729", "#F5C6A0"))(length(scenarios))

  c(Observed = "grey30", stats::setNames(colours, scenarios))
}

#' Label observed rows and order the scenarios for plotting
#'
#' The data step of a one-date plot with scenarios: observed rows, whose
#' `scenario` is missing, become `"Observed"`, and `scenario` becomes a factor
#' with `"Observed"` first and then each scenario in alphabetical order, the
#' order of the legend. Used with [.scenario_scale()].
#'
#' @param data Data frame to plot.
#'
#' @returns `data` with `scenario` as a factor; or `data` unchanged when it has
#'   no `scenario` column, or one missing on every row.
#'
#' @importFrom dplyr coalesce
#' @keywords internal
.label_scenarios <- function(data) {
  # simulated rows name their scenario; observed rows leave it missing
  if (!"scenario" %in% names(data) || all(is.na(data[["scenario"]]))) {
    return(data)
  }

  data[["scenario"]] <- factor(
    dplyr::coalesce(data[["scenario"]], "Observed"),
    levels = names(.scenario_colours(data[["scenario"]]))
  )

  data
}

#' Colour a plot by scenario
#'
#' The plot step of a one-date plot with scenarios: maps `scenario` to `fill`
#' or `colour`, with observed data in dark grey and each scenario in its own
#' colour, and titles the legend "Scenario". Add it to a plot with `+`.
#'
#' @param data Data frame being plotted, after [.label_scenarios()].
#' @param aesthetics Character. `"fill"` (default) or `"colour"`.
#'
#' @returns A list of ggplot2 components; or `NULL`, which adds nothing to a
#'   plot, when `data` has no scenarios.
#'
#' @importFrom ggplot2 aes labs scale_discrete_manual
#' @importFrom stats setNames
#' @keywords internal
.scenario_scale <- function(data, aesthetics = "fill") {
  # .label_scenarios() makes scenario a factor only when there are scenarios
  if (!is.factor(data[["scenario"]])) {
    return(NULL)
  }

  scenarios <- setdiff(levels(data[["scenario"]]), "Observed")

  list(
    # aes() takes aesthetic names as written, so the name is set this way
    do.call(
      ggplot2::aes,
      stats::setNames(list(quote(.data[["scenario"]])), aesthetics)
    ),
    ggplot2::scale_discrete_manual(
      aesthetics = aesthetics,
      values = .scenario_colours(scenarios)
    ),
    ggplot2::labs(!!aesthetics := "Scenario")
  )
}
