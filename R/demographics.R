#' Estimate empirical decrement rates from a personnel panel
#'
#' @description
#' Estimates, for each age (and any grouping columns you supply), the
#' empirical probability that a person active in one snapshot ends up in
#' each possible employment status by the next snapshot -- retirement,
#' another kind of exit, or simply staying active. These are the raw
#' ingredients (\code{qx}-style decrement rates) for building an actuarial
#' life table, e.g. with a life-table function that chains them across age.
#'
#' The function covers every consecutive pair of snapshots in
#' \code{personnel}, tracks the same individuals from one snapshot to the
#' next, and pools the results into one stable rate per age/group/outcome
#' using all of the data available, rather than relying on any single pair
#' of snapshots (which can be noisy for ages with few people).
#'
#' @param personnel A data frame (data.table, data.frame or tibble) or a
#'   remote database table (\code{tbl_dbi}, e.g. DuckDB) containing the
#'   personnel panel: multiple snapshots of the same population over time,
#'   identified by \code{ref_date_col}. Must contain at least two distinct,
#'   non-missing reference dates.
#' @param duration_col A single string naming the duration column the rates
#'   are indexed by, in whole years (integer, or coercible to integer):
#'   usually age (the default, `"age"`), or years of service for rates by
#'   tenure.
#' @param status_col A single string naming the employment status column,
#'   e.g. \code{"employment_status"}. The value \code{"active"} identifies
#'   who is exposed to risk in each snapshot; every other value your data
#'   uses (e.g. \code{"pensioner"}, \code{"deceased"}) is picked up
#'   automatically as its own outcome type -- nothing needs to be
#'   hardcoded or registered in advance.
#' @param personnel_id_col A single string naming the personnel identifier
#'   column, used to track the same person across snapshots.
#' @param ref_date_col A single string naming the reference date column that
#'   identifies each snapshot.
#' @param group_cols A character vector of additional columns (e.g. gender,
#'   occupation, service type) to estimate separate rates by, alongside age.
#' @param ... Arguments passed to methods.
#' @param personnel_dt Deprecated. Use `personnel` instead.
#'
#' @returns A table with one row per age / \code{group_cols} / outcome
#'   type, pooled across every consecutive snapshot pair in
#'   \code{personnel} -- a data.table for data frame input, or a lazy table
#'   for \code{tbl_dbi} input (use \code{dplyr::collect()} to bring it into
#'   memory):
#'   \describe{
#'     \item{duration_col, group_cols}{The duration (e.g. age) and grouping columns, as supplied.}
#'     \item{status_col}{The outcome type this row's rate applies to --
#'       \code{"active"} (stayed), \code{"pensioner"} (retired, as in
#'       [detect_retirement()]), another exit status observed in the data
#'       (e.g. \code{"deceased"}), or the synthetic \code{"separation"}
#'       (someone who dropped out of the panel without an explicit exit
#'       status). For a given age/group, these rows sum to 1. Before govhr
#'       0.4.5, \code{"separation"} was labelled \code{"non-retirement-exit"}.}
#'     \item{pop}{Total exposure: the number of person-periods active at the
#'       start of a snapshot pair, summed across every pair that contributed
#'       to this age/group.}
#'     \item{exits}{Total number of people in that exposure who had this
#'       outcome by the next snapshot, summed the same way.}
#'     \item{decrement_rate}{The pooled rate, \code{exits / pop}. This is the
#'       empirical \code{qx} (or \code{px}, for the \code{"active"} row) to
#'       feed into a life table.}
#'     \item{n_periods}{Number of distinct snapshot pairs in which this
#'       age/group had anyone at risk (the same for every outcome row of the
#'       age/group) -- a quick way to spot ages resting on very little data.}
#'   }
#'
#' @details
#' This section is for readers who want to know exactly how the rate is
#' computed, not just what it means.
#'
#' \strong{Two collapsing steps.} Estimating a life-table-ready rate means
#' collapsing two different axes, and this function only ever does the
#' first one:
#' \itemize{
#'   \item \emph{Time}, here: every consecutive snapshot pair in
#'     \code{personnel} (2015-2016, 2016-2017, ...) contributes its
#'     exposure/outcome counts, and these are pooled into one age-indexed
#'     rate. This function never chains
#'     anything across \emph{age} -- that is a separate step (a life-table
#'     function operating purely on this function's output).
#' }
#'
#' \strong{Pooling is exposure-weighted, not a mean of rates.} For a given
#' age/group/outcome, \code{pop} and \code{exits} are summed across every
#' contributing snapshot pair \emph{before} dividing. A period-pair with 500
#' people at risk therefore contributes proportionally more than one with 2
#' people at risk. A plain average of the per-period rates would let a
#' noisy, thin period swing the estimate just as much as a large one --
#' this deliberately avoids that.
#'
#' \strong{Cohort tracking, not independent aggregation.} Exposure and
#' outcomes follow the same individuals from T0 to T1 by
#' \code{personnel_id_col}, rather than aggregating each snapshot separately
#' and matching on age afterward. This matters: someone who was already a
#' pensioner at T0 and remains one at T1 is never miscounted as a newly
#' observed exit, and each person's age/group is taken from T0, so ages
#' never need shifting between snapshots.
#'
#' \strong{A rate per interval between snapshots.} Each rate is the share
#' who had that outcome by the \emph{next} snapshot, however far away it
#' is. With annual snapshots it is a yearly rate, the \code{qx} of a life
#' table, which is what \code{compute_service_table()} assumes. With
#' monthly snapshots it is a monthly rate, and chaining it as a yearly one
#' greatly overstates years of service; keep one snapshot a year (e.g.
#' December) first. For exits over irregular intervals, see
#' \code{build_survival_panel()}, which measures exposure in years.
#'
#' \strong{How each person's T1 status is found.} All snapshot pairs are
#' handled in one pass rather than one pair at a time. The panel is sorted
#' once by person and snapshot, so each person's next record is simply the
#' row below. A person active at T0 who is still active at T1 stayed. A
#' person who exits retired if, as in [detect_retirement()], their first
#' pensioner record after T0 comes before (or with) their next active record,
#' however many snapshots later. Pension registration can lag the exit, so
#' the retirement still counts in the T0-T1 interval, the one in which the
#' person left. Any other exit takes the status at T1 as its outcome (e.g.
#' \code{"deceased"}), or \code{"separation"} when there is no record at T1
#' or its status is \code{NA}. This avoids joining every snapshot pair on
#' \code{personnel_id_col}, which dominates the run time on large panels
#' with character IDs.
#'
#' \strong{The outcome vocabulary is derived from the data.} Aside from the
#' synthetic \code{"separation"} (assigned to anyone who drops out
#' of the panel between snapshots without an explicit status change), every
#' outcome type reported is simply whatever value \code{status_col} takes on
#' in your data -- including \code{"active"} itself, so you get a stay
#' probability alongside every exit-type probability. This means the
#' function keeps working unmodified if your data's status vocabulary
#' differs from what was used to build or test it (e.g. adding a
#' \code{"deceased"} status requires no code change). The vocabulary is
#' shared by all snapshot pairs: a status observed in only some years still
#' gets a (zero-count) row in every age/group, so all outcome rows of an
#' age/group pool over the same exposure and sum to 1.
#'
#' \strong{Exits here and in [compute_movement()].} The \code{"pensioner"}
#' exits are the retirements of [compute_retirement()], and the
#' \code{"pensioner"} rate is the retirement rate. Every other exit is a
#' separation in [compute_movement()], but here each status recorded at the
#' next snapshot, such as \code{"deceased"}, is its own outcome, so
#' \code{"separation"} holds only the people who are missing (or have no
#' status) at the next snapshot. The separations of [compute_movement()] are
#' therefore all the outcomes other than \code{"active"} and
#' \code{"pensioner"} added together. If `status_col` itself records a
#' \code{"separation"} status, those exits and the drop-outs are counted
#' together in one \code{"separation"} row.
#'
#' \strong{Provisional separations.} Because a pension can be registered
#' any time after the exit, a person who left shortly before the last
#' snapshot and has no pensioner record yet counts as a separation. If the
#' panel were extended with later snapshots, some of these separations could
#' become retirements.
#'
#' \strong{Database tables.} For a \code{tbl_dbi}, the same steps run inside
#' the database as SQL: each person's next record comes from a
#' \code{LEAD()} window over their snapshots, and only the pooled table is
#' returned, lazily. Nothing the size of the panel is brought into R, so
#' panels too large for memory can be processed (DuckDB spills to disk). A
#' few small queries do run straight away: the snapshot dates and statuses
#' (for the checks and the outcome vocabulary) and the duplicate count.
#'
#' \strong{Duplicates.} \code{personnel} is expected to be unique at the
#' \code{personnel_id_col}/\code{ref_date_col} level. If it is not, a
#' warning reports the number of duplicate rows and one row per person and
#' snapshot is kept: the first by status in alphabetical order, with a
#' missing status last. Both methods keep the same row, whatever the order
#' of the input rows.
#'
#' \strong{Caveat.} Two values of \code{status_col} are assumed rather than
#' derived: \code{"active"}, which defines who is exposed to risk, and
#' \code{"pensioner"}, which marks a retirement, as in [detect_retirement()].
#'
#' @examples
#' \dontrun{
#' library(data.table)
#'
#' personnel_dt <- data.table(
#'   personnel_id = c("P1", "P2", "P1", "P2"),
#'   ref_date = as.Date(c("2020-01-01", "2020-01-01", "2021-01-01", "2021-01-01")),
#'   age = c(60L, 45L, 61L, 46L),
#'   employment_status = c("active", "active", "pensioner", "active"),
#'   gender = c("M", "F", "M", "F")
#' )
#'
#' estimate_decrement_rates(
#'   personnel_dt = personnel_dt,
#'   duration_col = "age",
#'   status_col = "employment_status",
#'   personnel_id_col = "personnel_id",
#'   ref_date_col = "ref_date",
#'   group_cols = "gender"
#' )
#' }
#'
#' @seealso \code{\link{smooth_decrement_rates}}
#' @export
estimate_decrement_rates <- function(personnel, ..., personnel_dt = NULL) {
  ### the deprecated name has to be resolved before dispatch, since
  ### dispatch looks at the class of `personnel`
  if (!is.null(personnel_dt)) {
    personnel <- resolve_renamed_arg(personnel, personnel_dt, "personnel_dt", "personnel")
    return(estimate_decrement_rates(personnel, ...))
  }

  UseMethod("estimate_decrement_rates")
}

#' @rdname estimate_decrement_rates
#' @importFrom data.table := as.data.table setnames setorderv shift fifelse setcolorder
#' @importFrom rlang check_dots_empty
#' @export
estimate_decrement_rates.data.frame <- function(personnel,
                                                duration_col = "age",
                                                status_col = "employment_status",
                                                personnel_id_col = "personnel_id",
                                                ref_date_col = "ref_date",
                                                group_cols = NULL,
                                                ...) {
  rlang::check_dots_empty()

  by_cols <- c(duration_col, group_cols)

  ### work on a subset copy holding only the columns we need, so the
  ### caller's table is never re-keyed or re-ordered by the sort below
  panel <- as.data.table(personnel)[
    !is.na(get(ref_date_col)),
    c(personnel_id_col, ref_date_col, status_col, by_cols),
    with = FALSE
  ]

  all_dates <- sort(unique(panel[[ref_date_col]]))
  .check_panel_snapshots(length(all_dates), arg = "personnel", ref_date_col = ref_date_col)

  ### number the snapshots 1, 2, 3, ... so "the next snapshot" is simply
  ### .snap + 1, whatever the actual spacing between reference dates
  data.table::setnames(panel, c(personnel_id_col, status_col), c(".pid", ".status"))
  panel[, .snap := match(get(ref_date_col), all_dates)] ## dates become integers
  panel[, (ref_date_col) := NULL] ##gets rid of the dates
  panel[, .status := as.character(.status)]

  ### sort once by person and snapshot: each person's records now sit
  ### together in date order, so their next record is just the row below.
  ### shift() copies the row below up one row -- a single linear pass, with
  ### none of the id matching a join would need (which is what makes this
  ### much faster than joining each snapshot pair on personnel_id_col).
  ### .next_gap is the number of snapshots to that row: 1 is the very next
  ### snapshot, 0 a duplicate, NA a different person (or no row at all).
  ### status is the last sort key, missing last, so duplicates of a person
  ### and snapshot are ordered by status (see below)
  setorderv(panel, c(".pid", ".snap", ".status"), na.last = TRUE)
  add_next_gap <- function(dt) {
    dt[, .next_gap := data.table::fifelse(
      .pid == data.table::shift(.pid, type = "lead"),
      data.table::shift(.snap, type = "lead") - .snap,
      NA_integer_
    )]
  }
  add_next_gap(panel)

  ### the panel should be unique at personnel_id/ref_date level (enforced by
  ### QC upstream). once sorted, a duplicate is a row whose previous row is
  ### the same person at the same snapshot -- detectable for free here. left
  ### in, a duplicate would be miscounted as a separation, so keep
  ### one row per person and snapshot: the first by status, as the database
  ### method and build_survival_panel() do, so the result does not depend on
  ### the order of the input rows
  dup_rows <- panel[, which(data.table::shift(.next_gap) == 0L)]
  if (length(dup_rows) > 0L) {
    .warn_duplicates(length(dup_rows), personnel_id_col, ref_date_col)
    panel <- panel[-dup_rows]
    add_next_gap(panel)
  }

  ### each row's outcome is the status on the row below if that row is the
  ### same person at the very next snapshot. an exit is a retirement as in
  ### detect_retirement(), however late the pension is registered, so that
  ### the two count the same retirements. any other exit with no status at
  ### the next snapshot is a separation
  .flag_retirement_ahead(panel)
  panel[, .next_status := data.table::shift(.status, type = "lead")]
  panel[, .outcome := data.table::fcase(
    .next_gap %in% 1L & .next_status %in% "active", "active",
    .retires, "pensioner",
    .next_gap %in% 1L & !is.na(.next_status), .next_status,
    default = "separation"
  )]

  ### the exposure cohort: everyone active in any snapshot but the last,
  ### keeping only the columns the counts below need
  cohort <- panel[
    .status == "active" & .snap < length(all_dates),
    c(".snap", by_cols, ".outcome"),
    with = FALSE
  ]
  cohort[, (duration_col) := as.integer(get(duration_col))]

  outcome_types <- .decrement_outcome_types(panel[.snap > 1L, .status])

  ### pool across every period-pair into one stable rate per
  ### age/group/outcome: sum exposure and events first, then divide --
  ### NOT a mean of the per-period rates. A mean would weight a period-pair
  ### with tiny exposure (e.g. pop = 2) the same as one with pop = 500;
  ### summing first lets each period-pair contribute in proportion to its
  ### actual exposure, which is the standard actuarial pooling approach
  pop_dt <- cohort[, .(pop = .N), by = c(".snap", by_cols)][
    , .(pop = sum(pop), n_periods = .N), by = by_cols
  ]
  exits_dt <- cohort[, .(exits = .N), by = c(by_cols, ".outcome")]
  data.table::setnames(exits_dt, ".outcome", status_col)

  ### every exposed age/group reports a rate for every outcome type, with
  ### explicit zeros where nobody had that outcome
  pooled_dt <- pop_dt[rep(seq_len(nrow(pop_dt)), each = length(outcome_types))]
  pooled_dt[, (status_col) := rep(outcome_types, times = nrow(pop_dt))]
  pooled_dt[, exits := 0L]
  pooled_dt[exits_dt, exits := i.exits, on = c(by_cols, status_col)]
  pooled_dt[, decrement_rate := exits / pop]

  data.table::setcolorder(
    pooled_dt,
    c(by_cols, status_col, "pop", "exits", "n_periods", "decrement_rate")
  )
  setorderv(pooled_dt, c(by_cols, status_col))

  return(pooled_dt[])
}

#' @rdname estimate_decrement_rates
#' @importFrom dplyr across all_of arrange case_when collect count cross_join
#'   distinct filter group_by if_else inner_join lead mutate n n_distinct pull
#'   rename row_number select summarise ungroup
#' @importFrom rlang .data !!! check_dots_empty
#' @export
estimate_decrement_rates.tbl_dbi <- function(personnel,
                                             duration_col = "age",
                                             status_col = "employment_status",
                                             personnel_id_col = "personnel_id",
                                             ref_date_col = "ref_date",
                                             group_cols = NULL,
                                             ...) {
  rlang::check_dots_empty()

  by_cols <- c(duration_col, group_cols)

  ### the same steps as the data.frame method, written as dplyr verbs that
  ### dbplyr turns into SQL -- the panel itself never leaves the database
  panel <- personnel |>
    filter(!is.na(.data[[ref_date_col]])) |>
    select(all_of(c(personnel_id_col, ref_date_col, status_col, by_cols))) |>
    rename(all_of(c(.pid = personnel_id_col, .ref = ref_date_col, .status = status_col)))

  ### one row per person and snapshot, the first by status (as the
  ### data.frame method keeps)
  panel <- .dedupe_person_snapshot_dbi(panel, personnel_id_col, ref_date_col)

  ### the snapshot dates and the statuses seen on each: a small table
  ### (dates x statuses), brought into R for the checks below
  snap_status <- collect(distinct(panel, .ref, .status))
  all_dates <- sort(unique(snap_status$.ref))
  .check_panel_snapshots(length(all_dates), arg = "personnel", ref_date_col = ref_date_col)

  outcome_types <- .decrement_outcome_types(
    snap_status$.status[snap_status$.ref > all_dates[1L]]
  )

  ### small lookup tables go to the database inline (copy_inline()), so no
  ### write access is needed: the snapshot number of each date, and the
  ### outcome vocabulary
  con <- dbplyr::remote_con(personnel)
  snaps <- dbplyr::copy_inline(
    con, data.frame(.ref = all_dates, .snap = seq_along(all_dates))
  )
  outcomes <- dbplyr::copy_inline(
    con, stats::setNames(data.frame(outcome_types), status_col)
  )

  ### number the snapshots, then read each person's next record with a
  ### LEAD() window ordered by snapshot -- the SQL counterpart of sorting by
  ### person and snapshot and looking at the row below. retirements follow
  ### detect_retirement(), as in the data.frame method. ages are floored
  ### before casting, matching as.integer() in R (a bare SQL cast rounds)
  n_snaps <- length(all_dates)
  cohort <- panel |>
    inner_join(snaps, by = ".ref") |>
    .flag_retirement_ahead_dbi(".snap") |>
    group_by(.pid) |>
    dbplyr::window_order(.snap) |>
    mutate(.next_snap = lead(.snap), .next_status = lead(.status)) |>
    ungroup() |>
    filter(.status == "active", .snap < !!n_snaps) |>
    mutate(
      !!duration_col := as.integer(floor(.data[[duration_col]])),
      .outcome = case_when(
        .next_snap == .snap + 1L & .next_status == "active" ~ "active",
        .retires ~ "pensioner",
        .next_snap == .snap + 1L & !is.na(.next_status) ~ .next_status,
        TRUE ~ "separation"
      )
    )

  ### aggregate the cohort once, to one row per age/group with its exposure
  ### and one exit count per outcome type (.exits_1, .exits_2, ...). the
  ### window above is expensive, and referencing `cohort` twice (once for
  ### exposure, once for exits) would make the database compute it twice.
  ### exposure is pooled across period-pairs before dividing (see the
  ### data.frame method)
  exit_cols <- paste0(".exits_", seq_along(outcome_types))
  count_exits <- stats::setNames(
    lapply(outcome_types, function(type) {
      rlang::expr(sum(if_else(.outcome == !!type, 1L, 0L), na.rm = TRUE))
    }),
    exit_cols
  )
  pooled <- cohort |>
    group_by(across(all_of(by_cols))) |>
    summarise(
      pop = as.integer(n()),
      n_periods = as.integer(n_distinct(.snap)),
      !!!count_exits,
      .groups = "drop"
    )

  ### one row per outcome type for every exposed age/group, taking that
  ### outcome's exit count (zero where nobody had it)
  pick_exits <- lapply(seq_along(outcome_types), function(i) {
    rlang::expr(.data[[!!status_col]] == !!outcome_types[i] ~ !!rlang::sym(exit_cols[i]))
  })

  pooled |>
    cross_join(outcomes) |>
    mutate(exits = as.integer(case_when(!!!pick_exits))) |>
    mutate(decrement_rate = as.double(exits) / pop) |>
    select(all_of(c(by_cols, status_col, "pop", "exits", "n_periods", "decrement_rate"))) |>
    arrange(across(all_of(c(by_cols, status_col))))
}

#' @rdname estimate_decrement_rates
#' @export
estimate_decrement_rates.default <- function(personnel, ...) {
  stop_unsupported_data(personnel, "personnel")
}

### a rule shared by the data.frame and tbl_dbi methods, so the two cannot
### drift apart (the duplicate warning, .warn_duplicates(), is in utils.R).
### the outcome vocabulary is every status observed at any snapshot that can
### be a t1 (i.e. all but the first), plus the synthetic
### "separation". it is shared by all snapshot pairs, so every
### outcome row of an age/group pools over the same exposure and the rates
### sum to 1 -- even for a status that only shows up in some years
#' @noRd
.decrement_outcome_types <- function(t1_statuses) {
  union(
    sort(unique(as.character(t1_statuses[!is.na(t1_statuses)]))),
    "separation"
  )
}

#' Relabel the deprecated "non-retirement-exit" outcome as "separation"
#'
#' Decrement tables built before govhr 0.4.5 label separations
#' `"non-retirement-exit"`. They are relabelled, with a deprecation warning,
#' so that they still smooth like tables built now.
#'
#' @param decrements A data.table shaped like the output of
#'   [estimate_decrement_rates()].
#' @param status_col The outcome-type column of `decrements`.
#'
#' @returns `decrements`, with `"non-retirement-exit"` in `status_col` replaced
#'   by `"separation"`. A copy when anything is replaced, so the caller's
#'   table is never modified.
#'
#' @keywords internal
#' @noRd
.recode_legacy_separation <- function(decrements, status_col) {
  legacy <- decrements[[status_col]] %in% "non-retirement-exit"
  if (!any(legacy)) {
    return(decrements)
  }

  lifecycle::deprecate_warn(
    when = "0.4.5",
    what = I('The `"non-retirement-exit"` outcome of `estimate_decrement_rates()`'),
    with = I('`"separation"`')
  )

  ### as.data.table() returns a data.table input as is, so set() on it would
  ### edit the caller's table
  decrements <- data.table::copy(decrements)
  data.table::set(decrements, i = which(legacy), j = status_col, value = "separation")
  decrements
}



#' Graduate a single age curve onto a complete age grid
#'
#' @description
#' Internal single-curve workhorse called by \code{smooth_decrement_rates()}
#' once per \code{(group_cols, status_col)} combination. Given raw
#' \code{(age, rate)} observations for one specific outcome curve (e.g. "male
#' pensioner rate by age"), returns a smoothed rate for \emph{every} age in
#' \code{full_ages} -- including ages that had zero raw observations at all.
#'
#' The method used depends on how much data is actually available, since a
#' local regression needs enough support to be stable:
#' \itemize{
#'   \item Exactly one distinct age observed: there is no trend to fit from a
#'     single point, so that one rate is repeated flat across the whole grid.
#'   \item Two or three distinct ages: too few for a stable \code{loess} fit,
#'     so falls back to \code{stats::approx()} (piecewise linear
#'     interpolation). Ages in \code{full_ages} outside the observed range get
#'     the nearest boundary value (\code{rule = 2}) rather than \code{NA}.
#'   \item Four or more distinct ages: fits
#'     \code{stats::loess(rate ~ age, weights = weight, span = span, degree = 2)}
#'     and predicts it onto \code{full_ages}. \code{weight} (exposure) means an
#'     age with many people at risk pulls the local curve toward its raw rate
#'     harder than a thin, noisy age.
#' }
#'
#' @param age Numeric vector. Ages with an observed rate.
#' @param rate Numeric vector. The observed rate at each \code{age} (same
#'   length as \code{age}).
#' @param weight Numeric vector. Exposure weight at each \code{age} (same
#'   length as \code{age}), used as \code{loess()} weights.
#' @param full_ages Integer vector. The complete, gapless target age grid to
#'   return a smoothed rate for.
#' @param span Numeric. The \code{loess()} smoothing span (only used when
#'   there are at least 4 distinct ages); larger values produce a smoother,
#'   more global fit, smaller values track local features more closely.
#'
#' @returns A numeric vector of smoothed rates, one per element of
#'   \code{full_ages}, in the same order. Not clipped to \code{[0, 1]} --
#'   callers (e.g. \code{smooth_decrement_rates()}) are responsible for that.
#'
#' @seealso \code{\link{smooth_decrement_rates}}
#' @keywords internal
.smooth_rate_curve <- function(age, rate, weight, full_ages, span) {
  n_unique <- length(unique(age))

  if (n_unique == 1L) {
    return(rep(rate[1L], length(full_ages)))
  }

  if (n_unique < 4L) {
    return(stats::approx(x = age, y = rate, xout = full_ages, rule = 2)$y)
  }

  fit <- stats::loess(rate ~ age, weights = weight, span = span, degree = 2)
  as.numeric(stats::predict(fit, newdata = data.frame(age = full_ages)))
}

#' Graduate (smooth and gap-fill) empirical decrement rates
#'
#' @description
#' Takes the pooled output of \code{estimate_decrement_rates()} and returns a
#' version with no age gaps and much less small-cell noise -- both
#' prerequisites for \code{compute_service_table()}'s age-chaining recursion,
#' which needs a complete, stable \code{qx} curve to run at all.
#'
#' Each exit cause (every \code{status_col} value other than
#' \code{active_value}) is graduated independently via
#' \code{.smooth_rate_curve()}, weighted by exposure (\code{pop}) so ages with
#' more data pull their local curve harder than thin, noisy ages.
#' \code{active_value} (the "stayed" outcome) is deliberately never smoothed
#' on its own -- it is derived afterward as \code{1 - } the sum of the
#' smoothed exit rates, which is what guarantees every age/group's rates
#' still sum to exactly 1 after smoothing (independently smoothing every
#' outcome type would not preserve that).
#'
#' @param decrements A data frame or lazy database table (\code{tbl_dbi})
#'   shaped like the output of \code{estimate_decrement_rates()}: one row per
#'   age / \code{group_cols} / \code{status_col}, with a \code{pop}
#'   (exposure) and \code{decrement_rate} column. A lazy table is collected
#'   into memory first; it is small, and the smoothing runs in R.
#' @param duration_col A single string naming the duration column (e.g. age).
#' @param status_col A single string naming the outcome-type column.
#' @param group_cols A character vector of stratifying columns (e.g. gender),
#'   or \code{NULL} for no stratification.
#' @param active_value A single string giving the \code{status_col} value that
#'   represents "stayed" rather than an exit. Defaults to \code{"active"}.
#' @param span Numeric. The \code{loess()} smoothing span passed through to
#'   \code{.smooth_rate_curve()}. Defaults to \code{0.75}.
#' @param decrement_dt Deprecated. Use `decrements` instead.
#'
#' @returns A data.table (also for \code{tbl_dbi} input) with one row per
#'   age / \code{group_cols} / \code{status_col}, spanning the full observed
#'   age range within each group with no gaps:
#'   \describe{
#'     \item{duration_col, group_cols}{As supplied.}
#'     \item{status_col}{The outcome type, including \code{active_value}.}
#'     \item{decrement_rate}{The graduated rate, clipped to \code{[0, 1]}.
#'       Sums to 1 across outcome types for a given age/group (up to the
#'       clamping caveat below).}
#'   }
#'   \code{pop}, \code{exits}, and \code{n_periods} from \code{decrement_dt}
#'   are not carried forward: an interpolated age never had a real headcount,
#'   so those columns would be fabricated rather than meaningful.
#'
#' @details
#' \strong{Age grid.} Each group's target age grid (\code{min(age)} to
#' \code{max(age)}) is computed once across \emph{all} outcome types in
#' \code{decrement_dt}, not separately per \code{status_col}, so every exit
#' cause ends up graduated onto exactly the same set of ages within a group.
#'
#' \strong{Clamping caveat.} If the smoothed exit rates for a given age/group
#' happen to sum to slightly more than 1 (possible when several causes are
#' each pushed up near a sparse edge), the derived \code{active_value} rate is
#' clamped to 0 rather than going negative. In that edge case the row then
#' sums to slightly less than 1 rather than exactly 1 -- a known imperfection
#' that is not further corrected.
#'
#' @seealso \code{\link{.smooth_rate_curve}}, \code{\link{estimate_decrement_rates}},
#'   \code{\link{compute_service_table}}
#' @export
smooth_decrement_rates <- function(decrements,
                                   duration_col,
                                   status_col,
                                   group_cols,
                                   active_value = "active",
                                   span = 0.75, decrement_dt = NULL) {
  decrements <- resolve_renamed_arg(decrements, decrement_dt, "decrement_dt", "decrements")

  ### a lazy database table (e.g. the tbl_dbi output of
  ### estimate_decrement_rates()) is collected first: it is small (one row
  ### per age/group/status), and loess has to run in R anyway. collect() is
  ### a no-op for data frames
  decrements <- as.data.table(collect(decrements))
  decrements <- .recode_legacy_separation(decrements, status_col)

  ### the age grid to graduate onto: the full observed age range within
  ### each group, computed once across all outcome types (not per-status)
  ### so every exit cause ends up on exactly the same age sequence
  age_range_dt <- decrements[,
    .(min_age = min(get(duration_col)), max_age = max(get(duration_col))),
    by = group_cols
  ]

  exit_dt <- decrements[get(status_col) != active_value]

  ### when there are no group_cols, age_range_dt is a single global row --
  ### a join has no columns to match on in that case (data.table's `on =`
  ### requires a non-empty column vector), so broadcast it directly instead
  if (length(group_cols) > 0L) {
    exit_dt <- age_range_dt[exit_dt, on = group_cols]
  } else {
    exit_dt[, c("min_age", "max_age") := age_range_dt[, .(min_age, max_age)]]
  }

  smoothed_dt <- exit_dt[,
    {
      full_ages <- seq.int(min_age[1L], max_age[1L])
      smoothed_rate <- .smooth_rate_curve(
        age = get(duration_col),
        rate = decrement_rate,
        weight = pop,
        full_ages = full_ages,
        span = span
      )
      ### clip to a valid probability range -- loess/linear interpolation
      ### can overshoot slightly, especially near sparse edges
      smoothed_rate <- pmin(pmax(smoothed_rate, 0), 1)
      stats::setNames(list(full_ages, smoothed_rate), c(duration_col, "decrement_rate"))
    },
    by = c(group_cols, status_col)
  ]

  ### "active" is never smoothed directly -- it's derived as the complement
  ### of the smoothed exit rates, which is what guarantees every age/group's
  ### rates still sum to exactly 1 after smoothing (independently smoothing
  ### every outcome type, "active" included, would not preserve that)
  active_dt <- smoothed_dt[,
    .(decrement_rate = pmax(1 - sum(decrement_rate), 0)),
    by = c(duration_col, group_cols)
  ]
  active_dt[, (status_col) := active_value]

  out_dt <- data.table::rbindlist(list(smoothed_dt, active_dt), use.names = TRUE)
  setorderv(out_dt, c(group_cols, duration_col, status_col))

  return(out_dt[])
}


#' Compute a service table: expected years of service left
#'
#' @description
#' For each value of a duration, such as age or years of service, estimates
#' how many more years an employee in service at that duration stays, on
#' average (`ex`).
#'
#' It works like a life table. From [estimate_decrement_rates()] it takes the
#' share of employees still in service a year later (`px`). It then follows an
#' imaginary group of employees from the lowest duration to the highest,
#' keeping a share `px` of them each year, and adds up the years they serve.
#'
#' @param personnel A data frame, or a database table (`tbl_dbi`), with one
#'   row per person and snapshot.
#' @param duration_col The column of `personnel` to build the table on, in
#'   years: e.g. `"age"`, or years of service from [compute_tenure_panel()].
#'   Cut to whole years (2.9 counts as 2).
#' @param status_col The employment status column. `"active"` means in
#'   service; any other value is a way of leaving.
#' @param personnel_id_col,ref_date_col The person and snapshot date columns.
#' @param group_cols Columns to build a separate table for, e.g. `"gender"`,
#'   or `NULL` (the default) for one table.
#' @param include_all `TRUE` (the default) for every column; `FALSE` for only
#'   the duration, the groups, `px` and `ex`.
#' @param ... Rarely needed settings:
#'   * `smooth`: `TRUE` to smooth the stay rates across durations first,
#'     which evens out durations with few people. Default `FALSE`.
#'   * `span`: how much to smooth; larger is smoother. Default `0.75`.
#'   * `radix`: the size of the imaginary group. Default `100000`. It only
#'     scales `lx`, `Lx` and `Tx`.
#'
#' @returns A `service_table`: a data.table with one row per group and
#'   duration, from the lowest to the highest seen. [plot()][plot.service_table()]
#'   draws it.
#'   \describe{
#'     \item{pop}{People in service at that duration, whom `px` is measured
#'       on. `NA` where smoothing filled in a missing duration.}
#'     \item{px}{The share of them still in service a year later.}
#'     \item{lx, lx_next}{How many of the imaginary group are in service at
#'       that duration, and a year later.}
#'     \item{Lx}{Years they serve in that year (someone who leaves counts
#'       half).}
#'     \item{Tx}{Years they serve from that duration to the end of the
#'       table.}
#'     \item{ex}{Expected years of service left: `Tx / lx`.}
#'   }
#'
#' @details
#' **Not a forecast.** The table assumes someone meets, at every later
#' duration, the stay rates seen at that duration in your data. To project
#' your own workforce, apply [estimate_decrement_rates()] to it year by year.
#'
#' **One snapshot a year.** `px` is read as the chance of staying a year, so
#' with monthly data, keep one month a year first.
#'
#' **Missing durations.** People with no `duration_col` are left out, with a
#' warning. If a whole duration is missing in a group (no one in service at
#' it), every group's rates are smoothed to fill the gap, with a warning.
#'
#' **Where it ends.** The table stops at the highest duration seen, so `ex`
#' counts no service after it. If everyone at some duration left, no one is
#' left after it: `ex` is `NA` from there, with a warning.
#'
#' @examples
#' st <- compute_service_table(bra_hrmis_personnel, "age", smooth = TRUE)
#' subset(st, age %in% c(25, 40, 55), select = c(age, px, ex))
#' plot(st)
#'
#' @seealso [estimate_decrement_rates()] for the rates of each way of leaving.
#' @export
compute_service_table <- function(personnel, ...) {
  UseMethod("compute_service_table")
}

#' @rdname compute_service_table
#' @export
compute_service_table.data.frame <- function(personnel,
                                             duration_col,
                                             status_col = "employment_status",
                                             personnel_id_col = "personnel_id",
                                             ref_date_col = "ref_date",
                                             group_cols = NULL,
                                             include_all = TRUE,
                                             ...) {
  rlang::check_required(duration_col)
  settings <- .service_table_settings(...)

  ### the rates of each outcome by duration and group, pooled over every
  ### snapshot pair
  decrement_dt <- estimate_decrement_rates(
    personnel,
    duration_col = duration_col,
    status_col = status_col,
    personnel_id_col = personnel_id_col,
    ref_date_col = ref_date_col,
    group_cols = group_cols
  )

  .service_table_from_rates(decrement_dt, 
                            duration_col, 
                            status_col, 
                            group_cols, 
                            include_all, 
                            settings)
}

#' @rdname compute_service_table
#' @export
compute_service_table.tbl_dbi <- function(personnel,
                                          duration_col,
                                          status_col = "employment_status",
                                          personnel_id_col = "personnel_id",
                                          ref_date_col = "ref_date",
                                          group_cols = NULL,
                                          include_all = TRUE,
                                          ...) {
  rlang::check_required(duration_col)
  settings <- .service_table_settings(...)

  ### the rates are pooled in the database; the result is small (one row per
  ### duration, group and outcome), so it is collected and the table is built
  ### in R
  decrement_dt <- estimate_decrement_rates(
    personnel,
    duration_col = duration_col,
    status_col = status_col,
    personnel_id_col = personnel_id_col,
    ref_date_col = ref_date_col,
    group_cols = group_cols
  ) |>
    collect() |>
    as.data.table()

  .service_table_from_rates(decrement_dt, 
                            duration_col, 
                            status_col, 
                            group_cols, 
                            include_all, 
                            settings)
}

#' @rdname compute_service_table
#' @export
compute_service_table.default <- function(personnel, ...) {
  stop_unsupported_data(personnel, "personnel")
}

#' Plot a service table
#'
#' Draws the expected years of service left (`ex`) at each duration, one line
#' per group. Dots show how many people each duration's stay rate rests on, so
#' thin durations stand out.
#'
#' @param x A service table from [compute_service_table()].
#' @param show_n `TRUE` (the default) to draw the dots. They need the `pop`
#'   column, which `include_all = FALSE` leaves out.
#' @param ... Not used.
#'
#' @returns A ggplot. Add to it as usual, e.g.
#'   `+ ggplot2::labs(x = "Years of service")`.
#'
#' @examples
#' st <- compute_service_table(
#'   bra_hrmis_personnel, "age", group_cols = "gender", smooth = TRUE
#' )
#' plot(st)
#'
#' @seealso [compute_service_table()] for the table.
#' @importFrom data.table data.table
#' @export
plot.service_table <- function(x, show_n = TRUE, ...) {
  duration_col <- attr(x, "duration_col")
  group_cols <- attr(x, "group_cols")
  has_pop <- "pop" %in% names(x)

  ### one line per group, in the order of the table
  group <- if (length(group_cols) > 0L) {
    do.call(paste, c(lapply(group_cols, function(col) x[[col]]), sep = " / "))
  } else {
    rep("All", nrow(x))
  }
  plot_dt <- data.table(
    duration = x[[duration_col]],
    ex = x$ex,
    group = factor(group, levels = unique(group)),
    pop = if (has_pop) as.numeric(x$pop) else NA_real_
  )

  p <- ggplot2::ggplot(
    plot_dt,
    ggplot2::aes(x = .data$duration, y = .data$ex, colour = .data$group)
  ) +
    ggplot2::geom_line(linewidth = 0.8, na.rm = TRUE)
  if (isTRUE(show_n) && has_pop) {
    p <- p +
      ggplot2::geom_point(ggplot2::aes(size = .data$pop), alpha = 0.6, na.rm = TRUE) +
      ggplot2::scale_size_area(max_size = 4, labels = scales::label_comma())
  }
  if (length(group_cols) == 0L) {
    p <- p + ggplot2::guides(colour = "none")
  }

  p +
    ggplot2::labs(
      x = duration_col, y = "Expected years of service left", colour = NULL,
      size = "People in service"
    ) +
    ggplot2::theme_bw() +
    ggplot2::theme(
      panel.border = ggplot2::element_rect(colour = "black", linewidth = 0.5, fill = NA),
      axis.ticks = ggplot2::element_line(colour = "black", linewidth = 0.25),
      axis.ticks.length = ggplot2::unit(0.4, "lines"),
      panel.grid.major = ggplot2::element_line(linewidth = 0.25),
      legend.position = "top"
    )
}
