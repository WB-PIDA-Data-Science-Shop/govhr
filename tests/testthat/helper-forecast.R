# A forecast in the shape govhrcast produces: observed rows (scenario = NA) up
# to 2021, then two scenarios for 2022. "Status quo" hires one more person in
# establishment A and raises pay 10%; "Pay freeze" keeps A as it was and
# closes B.
forecast_people <- data.frame(
  ref_date = as.Date(rep(
    c("2020-01-01", "2021-01-01", "2022-01-01", "2022-01-01"),
    c(3, 3, 4, 2)
  )),
  scenario = rep(c(NA, NA, "Status quo", "Pay freeze"), c(3, 3, 4, 2)),
  est_id = c("A", "A", "B", "A", "A", "B", "A", "A", "A", "B", "A", "A"),
  gross_salary_lcu = c(100, 100, 200, 110, 110, 220, 121, 121, 121, 242, 110, 110)
)

# the same rows without the forecast
history_people <- forecast_people[
  is.na(forecast_people$scenario),
  names(forecast_people) != "scenario"
]
