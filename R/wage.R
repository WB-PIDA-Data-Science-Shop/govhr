#' Compute the average wage
#'
#' Computes the average wage for each group on each reference date, and how
#' much it grew since the previous reference date.
#'
#' @param data Data frame or remote database table (`tbl_dbi`) with a
#'   `ref_date` column and the pay column named in `measure_col`.
#' @param measure_col Character. Name of the pay column to average. Default
#'   `"gross_salary_lcu"`.
#' @param group_cols Character vector of columns to group by, or `NULL` to
#'   average over everyone. Must not include `ref_date`.
#' @param ... Arguments passed to methods.
#'
#' @returns A table with the grouping columns, `ref_date`, `wage` (the average
#'   of `measure_col`) and `wage_growth` (the change from the previous
#'   reference date as a proportion, so `0.1` means 10% growth). A data.table
#'   for data frame input; a lazy table for `tbl_dbi` input (use
#'   [dplyr::collect()] to bring it into memory).
#'
#' @details
#' The average is taken over rows, so with contract data it is the average
#' pay per contract. Missing wage values are skipped. If every wage value for
#' a group on a reference date is missing, its wage is `NA`.
#'
#' As in [compute_wagebill()], every group appears on every reference date in
#' `data`. A group with no records on a date gets `wage = NA`, so gaps stay
#' visible and growth is never measured across a gap.
#'
#' `wage_growth` is `NA` on the first reference date, and whenever the current
#' or previous wage is `NA`.
#'
#' A `scenario` column marks a forecast, as in govhrcast's simulated data:
#' missing on observed rows, and naming the scenario on simulated ones. The
#' forecast starts at the last observed reference date. Observed rows give one
#' series up to that date, and each scenario a series of its own after it. A
#' scenario's first growth rate is measured from the last observed wage, in
#' the same groups. `data` must then hold observed rows.
#'
#' @examples
#' compute_wage(
#'   bra_hrmis_contract,
#'   group_cols = "contract_type"
#' )
#'
#' @export
compute_wage <- function(data, ...) {
  UseMethod("compute_wage")
}

#' @rdname compute_wage
#' @importFrom data.table := as.data.table setorderv shift
#' @importFrom rlang check_dots_empty
#' @export
compute_wage.data.frame <- function(
  data,
  measure_col = "gross_salary_lcu",
  group_cols = NULL,
  ...
) {
  rlang::check_dots_empty()

  if ("ref_date" %in% group_cols) {
    stop("`ref_date` should not be included in `group_cols`")
  }

  # each scenario is a series of its own, starting from the last observed
  # wage
  if ("scenario" %in% colnames(data)) {
    forecast_start <- .forecast_start(data)
    data <- .lend_baseline(data, forecast_start)
    group_cols <- c(group_cols, "scenario")
  }

  by_cols <- c(group_cols, "ref_date")
  dt <- data.table::as.data.table(data)

  # leave out missing pay, so a group whose pay is all missing in a period has
  # no average here and gets wage = NA from the panel below
  wage <- dt[
    !is.na(get(measure_col)),
    .(wage = mean(get(measure_col))),
    by = by_cols
  ]

  # complete the group x period panel, as in the tbl_dbi method, so a group
  # absent in a period gets wage = NA instead of being dropped
  dates <- unique(dt[, "ref_date", with = FALSE])
  panel <- dates

  if (!is.null(group_cols)) {
    # repeat every date for every group
    panel <- unique(dt[, ..group_cols])[,
      as.list(dates),
      by = group_cols
    ]
  }

  wage <- wage[panel, on = by_cols]

  data.table::setorderv(wage, by_cols)

  wage[,
    wage_lag := data.table::shift(wage, type = "lag"),
    by = group_cols
  ]
  wage[, wage_growth := (wage - wage_lag) / wage_lag]
  wage[, wage_lag := NULL]

  if ("scenario" %in% colnames(data)) {
    # keep each series on its own dates: history up to the start, each
    # scenario after it
    wage <- wage[
      (is.na(scenario) & ref_date <= forecast_start) |
        (!is.na(scenario) & ref_date > forecast_start)
    ]
  }

  wage[]
}

#' @rdname compute_wage
#' @importFrom dplyr across all_of distinct everything filter inner_join lag
#'   left_join mutate select summarise
#' @importFrom rlang check_dots_empty .data
#' @export
compute_wage.tbl_dbi <- function(
  data,
  measure_col = "gross_salary_lcu",
  group_cols = NULL,
  ...
) {
  rlang::check_dots_empty()

  if ("ref_date" %in% group_cols) {
    stop("`ref_date` should not be included in `group_cols`")
  }

  # each scenario is a series of its own, starting from the last observed
  # wage
  if ("scenario" %in% colnames(data)) {
    forecast_start <- .forecast_start(data)
    data <- .lend_baseline(data, forecast_start)
    group_cols <- c(group_cols, "scenario")
  }

  by_cols <- c(group_cols, "ref_date")

  wage <- data |>
    summarise(
      # SQL's AVG() skips missing pay, and is NULL (NA) when all pay is missing
      wage = mean(.data[[measure_col]], na.rm = TRUE),
      .by = all_of(by_cols)
    )

  if (!is.null(group_cols)) {
    # complete the group x period panel, crossing through a constant key, so
    # a group absent in a period gets wage = NA instead of being dropped
    dates <- data |>
      distinct(ref_date)

    group_values <- data |>
      select(all_of(group_cols)) |>
      distinct()

    wage <- dates |>
      mutate(key = 1) |>
      inner_join(
        group_values |> mutate(key = 1),
        by = "key"
      ) |>
      select(-key) |>
      # keep missing groups: sql joins do not match NA keys by default
      left_join(
        wage,
        by = by_cols,
        na_matches = "na"
      )
  }

  wage <- wage |>
    mutate(
      wage_lag = lag(wage, order_by = ref_date),
      wage_growth = (wage - wage_lag) / wage_lag,
      .by = all_of(group_cols)
    ) |>
    select(
      all_of(by_cols),
      everything(),
      -wage_lag
    )

  if ("scenario" %in% colnames(data)) {
    # keep each series on its own dates: history up to the start, each
    # scenario after it
    wage <- wage |>
      filter(
        (is.na(.data[["scenario"]]) & .data[["ref_date"]] <= !!forecast_start) |
          (!is.na(.data[["scenario"]]) & .data[["ref_date"]] > !!forecast_start)
      )
  }

  wage
}
