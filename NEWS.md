# govhr (development version)
This release makes the vocabulary consistent across functions, ahead of a glossary of govhr terms:
- A *movement* is a hire or a separation, and a *transition* is a move between groups. `estimate_movement_rates()` is renamed `estimate_transition_rates()`, and its `movement_rate` column `transition_rate`. `estimate_movement_rates()` still works, with its old column name, but is deprecated.
- `estimate_decrement_rates()` labels exits other than into a status recorded in the data, such as `"pensioner"`, as `"separation"`, matching `compute_movement()`. The old label, `"non-retirement-exit"`, is deprecated: `smooth_decrement_rates()` still accepts it, with a warning.
- **Breaking:** `compute_growth_decomposition()` counts the *workforce*, every worker together with each of their contracts, which is what makes wage bill = workforce x average wage hold exactly. Its `headcount` and `headcount_lag` columns are renamed `workforce` and `workforce_lag`, and `compute_wage_decomposition()`'s `total_headcount` and `total_headcount_lag` are renamed `total_workforce` and `total_workforce_lag`. Headcount (`compute_headcount()`) remains the number of distinct people.
- **Breaking:** `compute_growth_decomposition()`'s `transition_type` column is renamed `group_status`, since it describes groups appearing and disappearing, not people moving between groups. Its entry and exit are about groups, not hires and separations.
- A retirement now means the same thing everywhere: as in `detect_retirement()`, an exit from active status after which the person is recorded as a pensioner before being recorded as active again, however late the pension is registered, dated by the exit. `estimate_decrement_rates()` (its `"pensioner"` outcome) and `build_survival_panel()` (its `"retired"` exit type) used to count a retirement only if the person was a pensioner at the very next snapshot, so a late-registered pension was counted as another exit. Their retirements and separations now add up to those of `compute_retirement()` and `compute_movement()`.
- `compute_pension_ratio()` returns one row per retirement, found by `detect_retirement()`, so a person who retires more than once has several rows. Each retirement is paired with the last salary before it and the first pension after it; previously a person's last salary ever was paired with their first pension ever, even when the pension came first. The salary and pension are the highest pay recorded on those dates, and `keep_vars` come from the same contract.
- The documentation says that, since a pension can be registered any time after the exit, separations near the end of the data are provisional, and that a person can retire more than once.
- Documentation and the standard report write "wage bill" in prose. Function and column names, such as `compute_wagebill()` and `wagebill`, are unchanged.

# govhr 0.4.4
This release:
- Separates detecting from summarizing transitions. It also reorganizes plotting functions into scripts matching the analyses they plot.
- `compute_headcount()` and `compute_wagebill()` now accept several reference columns, and `compute_wage()` always compares against the previous `ref_date`.
- Removes unused and legacy functions, including `detect_personnel_event()` (use `detect_movement()` and `detect_retirement()` instead), and standardizes arguments across functions.

# govhr 0.4.3
This release: 
- Simplifies the lifecycle functions to remove wage bill path growth from the compute_service_table() function. 
- Includes the hazard modelling as well as plotting functions to estimate the relationship between survival/exit choice and harmonized contract and personnel variables.

# govhr 0.4.2
This release:
- Fixes inconsistencies in how separations and hires were measured. Now they correspond to the same time period and the rates are consistent.
- Makes compute transitions more flexible, where transitions are considered as general changes in group membership of a given entity.

# govhr 0.4.1
This release:
- Standardizes an architecture for workforce and wage bill analytics.
- Increases computational performance by implementing backend duckplyr and data.table APIs.
- Cleans up the repository, including removing spielplatz folder.
- Updates and streamlines documentation.
- Introduces breaking changes to function argument and usage. Please refer to the updated documentation.

# govhr 0.4.0
This release:
- Introduces novel wage bill modelling and demographic analysis.
- Renames the function arguments, ensuring consistency.
- Warns on deprecated argument names, to be removed in the next relase.
- Fixes documentation and their rendering.
- Fixes invalid and unused imports.

# govhr 0.3.5
This release:
- Ports data transformation and plotting functions from govhrapp to govhr.
- Introduces additional tests.

# govhr 0.3.4
This release:
- Improves the documentation of functions and articles associated with `govhr`.
- Adds more indicators to `wwbi`, including the wagebill as a share of GDP.

# govhr 0.3.3
This release:
- Ports a set of functionalities from `govhrapp` into `govhr`. This include functions that project retirements, compute compression ratios, among others.

# govhr 0.3.2
This release: 
- Further updates and additions to the movement functions and unit tests to support indicator generation for the govhrapp

# govhr 0.3.1
This release: 
- Updates the movement functions and unit tests to be more robust to changes in the harmonization dictionary and
lazy-loaded objects.

# govhr 0.3.0
This release:

- Updates the standard dictionary by including a new allowance module.
- Adds a new function, `classify_text`, to classify a vector of characters against a taxonomy. Built for COFOG but generalizable to other taxonomies.
- Update lazy-loaded data for the harmonized data, using the updated dictionary.

# govhr 0.2.2

This release: 

- Adds a new function to compute deflated wages.
- Updates the `macro_indicators` dataset.

# govhr 0.2.1

This release:

- Adds functions compute tenure. In particular, tenure at the personnel level for an entire panel dataset.

# govhr 0.2.0

This release:

- Updates the dictionary, creating a novel convention for the establishment module. For example, modules are now classified according to their level, such as `adm1` for ministries.
