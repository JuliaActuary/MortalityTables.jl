# Survival and life expectancy

Suppose we expect 20 deaths over the next year among 100 lives aged 80. Six months later, 90 are still alive. If we spread deaths evenly over the year, what fraction of those 90 should we expect to die before age 81?

## Conditioning within a year

We expect another 10 deaths. Since 90 people remain, the probability for a survivor is ``10/90``, a little over 11%. Simply halving the annual rate gives the probability for the **first** six months.

We'll use a short illustrative table so that we can check the results by hand. `UltimateMortality` makes the first entry accessible as `q[80]`. The second and third entries apply to those who reach 81 and 82 respectively.

```@example lifetime
import MortalityTables as MT
q = MT.UltimateMortality([0.20, 0.50, 1.00]; start_age=80)
udd = MT.UniformDeaths()
first_half = MT.decrement(q, 80, 80.5, udd)
second_half = MT.decrement(q, 80.5, 81, udd)
@assert first_half ≈ 10/100 && second_half ≈ 10/90 # hide
@assert first_half + (1 - first_half) * second_half ≈ q[80] # hide
(; first_half, second_half)
```

When either age has a fractional part, pass a within-year assumption to `survival` or `decrement`. All three choices give the same annual probability, so you need information about the timing of deaths to choose among them.

| Assumption | What happens within the year | Survival from birthday to fraction ``t`` of the year, given annual death probability ``q`` |
|:---|:---|:---|
| `UniformDeaths()` | Equal numbers die in equal intervals. The force of mortality increases. | ``1-tq`` |
| `ConstantForce()` | The same proportion of those still alive dies in equal intervals. | ``(1-q)^t`` |
| `Balducci()` | The force of mortality decreases. | ``(1-q)/(1-q+tq)`` |

For annual probabilities strictly between zero and one, divide survival to the later fraction by survival to the earlier one to condition on reaching the earlier date. See also the SOA's [Experience Study Calculations](https://www.soa.org/globalassets/assets/Files/Research/2016-10-experience-study-calculations.pdf), pp. 40–44.

```@example lifetime
assumptions = (udd, MT.ConstantForce(), MT.Balducci())
for dist in assumptions # hide
    @assert MT.survival(q, 80, 80.5, dist) * MT.survival(q, 80.5, 81, dist) ≈ 0.8 # hide
end # hide
[MT.decrement(q, 80.5, 81, dist) for dist in assumptions]
```

The final rate in our example is one. Under uniform deaths half of those reaching 82 live to 82½. Under constant force and Balducci, survival from 82 to any later point in that year is zero. Conditioning on being alive at 82½ would require dividing by zero, so a positive interval starting there raises a `DomainError`.

## Complete and curtate lifetimes

Starting with 100 lives at 80, we expect 80 at 81, 40 at 82 and none at 83. The group therefore completes 120 whole years of life after 80. Its **curtate** expectation is 1.2 years per person.

For the **complete** expectation, we count the part of the year lived by those who die. Under uniform deaths the average numbers alive in the three years are ``(100+80)/2=90``, ``(80+40)/2=60`` and ``(40+0)/2=20``. That makes 170 person-years, or 1.7 per person.

```@example lifetime
whole = MT.curtate_life_expectancy(q, 80)
complete = MT.complete_life_expectancy(q, 80)
@assert whole ≈ 1.2 && complete ≈ 1.7 # hide
(whole=whole, complete=complete)
```

Under uniform deaths, everyone who dies contributes an average of half a year in the year of death. That explains the difference of 0.5 for a full lifetime starting on a birthday. The same shortcut can fail for a temporary expectation, since some people reach the endpoint alive.

## Where does the table end?

`MT.omega(q)` is 82, the last age with a rate. The rate at 82 covers the interval ending at 83. We can ask for an expectation through 82 to count only the first two years.

```@example lifetime
two_years = MT.complete_life_expectancy(q, 80; through_age=82)
two_whole = MT.curtate_life_expectancy(q, 80; through_age=82)
@assert MT.omega(q) == 82 && two_years ≈ 1.5 && two_whole ≈ 1.2 # hide
(complete=two_years, curtate=two_whole, reach_82=MT.survival(q, 80, 82))
```

We lost 20 person-years from the third year. The curtate expectation stayed the same because nobody completes that year. A fractional endpoint such as `through_age=81.5` also works. The complete calculation includes that last half-year and the curtate calculation counts only completed years.

### What if the table ends with survivors?

SOA table 2013 gives an ultimate rate of 0.99999 at 110, followed by zero rates through 124. The chance of reaching 111 from 110 is tiny. For someone **already alive at 111**, however, the published rates give certainty of surviving the next 14 years. We use `select=false` to start on the ultimate rates because the table has no new issue at 111.

```@example lifetime
t = MT.table(2013)
tail = MT.rates(t; issue_age=111, select=false)
endpoint = MT.covered_through(t; issue_age=111, select=false)
temporary = MT.complete_life_expectancy(tail, 111; through_age=endpoint)
@assert endpoint == 125 && temporary ≈ 14 # hide
(endpoint=endpoint, survival=MT.survival(tail, 111, endpoint), temporary=temporary)
```

The table tells us nothing about survival beyond 125. Omitting `through_age` asks for a full lifetime, so both expectation functions raise a `DomainError`. Choose the endpoint that answers your question, or supply a defensible continuation if you need a lifetime value. Check the source first when a tail looks like this.

For a table with a longer history, `covered_through` describes the original coverage. A vector you shortened with `years` ends earlier, at `lastindex(q) + 1`.

## Keeping small probabilities

If a calculation needs both probabilities, `survival_decrement` returns the pair in one pass. With very small rates it matters that the calculation keeps the death probability directly.

```@example lifetime
p, d = MT.survival_decrement([1e-20], 1, 2)
@assert 1 - p == 0 && d == 1e-20 # hide
(by_subtraction=1 - p, direct=d)
```

Here `p` rounds to one in floating-point arithmetic. Use `decrement` when you need only the death probability. To change the annual rates from year to year as mortality improves, see [Mortality improvement](improvement.md).
