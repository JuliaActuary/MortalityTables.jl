# The point-in-scale rate (issue age `issue_age`, now `attained_age`) and the
# select rate for a life newly selected at `attained_age`, read from a table.
_point_in_scale_and_select(table, issue_age, attained_age) =
    (table.select[issue_age][attained_age], table.select[attained_age][attained_age])

"""
    dukes_macdonald1(point_in_scale, select_rate, base_lapses, total_lapses, effectiveness)
    dukes_macdonald1(table, issue_age, attained_age, base_lapses, total_lapses, effectiveness)

Estimate mortality after excess lapses. Method 1 spreads the mortality shortfall
over the policies that stay in force.

Give the current cohort rate and the newly selected rate at the same attained
age. Alternatively supply a select table with exact rows for both issue ages.
The denominator is one minus total lapses.
Check that it is positive before applying the formula.
"""
function dukes_macdonald1(point_in_scale, select_rate, base_lapses, total_lapses, effectiveness)
  excess_lapses = total_lapses - base_lapses
  select_excess_lapses = effectiveness * excess_lapses
  not_lapses = 1 - total_lapses
  deteriorated_rate = (point_in_scale * (select_excess_lapses + not_lapses) - select_excess_lapses * select_rate) / not_lapses
  return deteriorated_rate
end

dukes_macdonald1(table, issue_age, attained_age, base_lapses, total_lapses, effectiveness) =
  dukes_macdonald1(_point_in_scale_and_select(table, issue_age, attained_age)..., base_lapses, total_lapses, effectiveness)

"""
    dukes_macdonald2(point_in_scale, select_rate, base_lapses, total_lapses, effectiveness)
    dukes_macdonald2(table, issue_age, attained_age, base_lapses, total_lapses, effectiveness)

Estimate mortality after excess lapses. Method 2 spreads the mortality shortfall
over continuing policies and excess lapses outside the select group.

Give the current cohort rate and the newly selected rate at the same attained
age. Alternatively supply a select table with exact rows for both issue ages.
The denominator is one minus base lapses and the select share of excess lapses.
Check that it is positive before applying the formula.
"""
function dukes_macdonald2(point_in_scale, select_rate, base_lapses, total_lapses, effectiveness)
  excess_lapses = total_lapses - base_lapses
  select_excess_lapses = effectiveness * excess_lapses
  nonselect_excess_lapses = excess_lapses - select_excess_lapses
  not_lapses = 1 - total_lapses
  deteriorated_rate = (point_in_scale * (not_lapses + excess_lapses) - select_excess_lapses * select_rate) / (nonselect_excess_lapses + not_lapses)
  return deteriorated_rate
end

dukes_macdonald2(table, issue_age, attained_age, base_lapses, total_lapses, effectiveness) =
  dukes_macdonald2(_point_in_scale_and_select(table, issue_age, attained_age)..., base_lapses, total_lapses, effectiveness)

"""
    dukes_macdonald3(point_in_scale, select_rate, base_lapses, total_lapses, effectiveness)
    dukes_macdonald3(table, issue_age, attained_age, base_lapses, total_lapses, effectiveness)

Estimate mortality after excess lapses. Method 3 spreads the mortality shortfall
over all policies outside the select lapse group.

Give the current cohort rate and the newly selected rate at the same attained
age. Alternatively supply a select table with exact rows for both issue ages.
The denominator is one minus the select share of excess lapses.
Check that it is positive before applying the formula.
"""
function dukes_macdonald3(point_in_scale, select_rate, base_lapses, total_lapses, effectiveness)
  excess_lapses = total_lapses - base_lapses
  select_excess_lapses = effectiveness * excess_lapses
  deteriorated_rate = (point_in_scale - select_excess_lapses * select_rate) / (1 - select_excess_lapses)
  return deteriorated_rate
end

dukes_macdonald3(table, issue_age, attained_age, base_lapses, total_lapses, effectiveness) =
  dukes_macdonald3(_point_in_scale_and_select(table, issue_age, attained_age)..., base_lapses, total_lapses, effectiveness)