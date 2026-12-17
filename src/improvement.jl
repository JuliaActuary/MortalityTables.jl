function ImprovementScale(v::AbstractArray; ages = axes(v, 1), years = nothing, extrapolation = :error)
    extrapolation in (:error, :repeat_last_year) || throw(ArgumentError("unknown extrapolation rule"))
    axs = (TableAxis(:attained_age, ages),)
    if !isnothing(years)
        # repeating the last column means that its label covers every later year
        bounds = extrapolation === :repeat_last_year ? (last(years) => LabelInterval(last(years), nothing),) : ()
        axs = (axs..., TableAxis(:calendar_year, years, AxisCoverage(LabelCoverage.Exact, bounds)))
    end
    info = TableInfo(measure = :improvement, event = :none, axes = axs, basis = ProbabilityBasis.NotApplicable)
    return ImprovementScale(_store(collect(v), axs), info, TableMetaData())
end

function _projection_year(base, base_year, year, extrapolation)
    info = tableinfo(base)
    info.time_basis == TimeBasis.Cohort && throw(ArgumentError("a cohort is already a diagonal"))
    by = isnothing(base_year) ? info.base_year : base_year
    by isa Integer || throw(ArgumentError("supply base_year for an undated table"))
    isnothing(info.base_year) || by == info.base_year || throw(ArgumentError("base_year contradicts table"))
    year isa Integer && year >= by || throw(ArgumentError("expected year >= base_year"))
    extrapolation in (:source, :error) || throw(ArgumentError("unsupported extrapolation"))
    return by
end

# `improved(q, age, year)`: the rate `q` at `age` after the improvements of the years `from + 1`
# through `year`, for any `year` up to `last_year`. A scale without a year axis is one column that
# applies in every year.
function _improver(scale, from, last_year, extrapolation)
    axs = tableinfo(scale).axes
    index(axis, x) = _position(axis, _covered_label(scale, axis, x, true))
    columns = map((from + 1):last_year) do y
        length(axs) == 1 && return 1
        extrapolation === :error && y > last(axs[2].labels) && _unsupported(scale, :calendar_year, y, axs[2].labels)
        index(axs[2], y)
    end
    values = reshape(collect(scale.values), length(axs[1].labels), :)
    return function (q, age, year)
        _israte(q) || throw(DomainError(q, "invalid base rate at $age"))
        year == from && return q
        row = index(axs[1], age)
        # found here, because Julia 1.10 cannot infer the result from a type that a closure captured
        T = float(promote_type(typeof(q), nonmissingtype(eltype(values))))
        r = T(q)
        for k in 1:(year - from)
            m = values[row, columns[k]]
            !ismissing(m) && isfinite(m) && m <= 1 || throw(DomainError(m, "invalid improvement at ($age,$(from + k))"))
            r *= 1 - T(m)
        end
        0 <= r <= 1 || throw(DomainError(r, "invalid projected rate at ($age,$year)"))
        return r
    end
end

function _projection_info(base, scale, op, params; kwargs...)
    i = tableinfo(base)
    source = Derivation(op, (i.source, tableinfo(scale).source), params)
    return TableInfo(; _fields(i)..., source, notes = (), kwargs...)
end

"""
    improve(base, scale; year, base_year=nothing, last_age=nothing,
            extrapolation=:source)

Return a mortality period table for `year`. Apply the scale at fixed attained
ages from `base_year + 1` through `year`. Give `base_year` if the base is undated.
The target cannot precede it. A supplied year must agree with the recorded origin.

For an ultimate table, `last_age` is the last rate label to include. For
select tables use the full range of exact issue ages or project one cohort.
`extrapolation=:source` follows the scale's stated rule. Use `:error` to
reject every year beyond the last column.
"""
function improve(base::MortalityTable, scale::ImprovementScale; year, base_year = nothing, last_age = nothing, extrapolation = :source)
    by = _projection_year(base, base_year, year, extrapolation)
    stop = something(last_age, lastindex(base.ultimate))
    firstindex(base.ultimate) <= stop <= lastindex(base.ultimate) || throw(BoundsError(base.ultimate, stop))
    base isa SelectUltimateTable && stop != lastindex(base.ultimate) && throw(ArgumentError("truncate a single cohort instead"))
    axs = tableinfo(base).axes
    stop == lastindex(base.ultimate) || (axs = (TableAxis(:attained_age, firstindex(base.ultimate):stop),))
    info = _projection_info(
        base, scale, :improve, (; base_year = by, year, extrapolation, last_age); axes = axs,
        base_year = year, time_basis = TimeBasis.Period
    )
    improved = _improver(scale, by, year, extrapolation)
    project(q, a) = ismissing(q) ? missing : improved(q, a, year)
    ultimate = OffsetArray([project(base.ultimate[a], a) for a in firstindex(base.ultimate):stop], firstindex(base.ultimate) - 1)
    base isa UltimateTable && return UltimateTable(ultimate, info, base.metadata)
    base.select isa GroupedRows && throw(ArgumentError("grouped ages require cohort with actual issue_age"))
    rows = map(firstindex(base.select):lastindex(base.select)) do x
        ismissing(base.select[x]) && return missing
        row, tail = _row(base, x)
        # a repeated ultimate rate stays the ultimate's, whatever the two number types
        OffsetArray(
            map(firstindex(row):lastindex(row)) do a
                q = _rate(base, row, tail, x, a)
                a >= tail && checkbounds(Bool, ultimate, a) ? ultimate[a] : project(q, a)
            end, firstindex(row) - 1
        )
    end
    return SelectUltimateTable(OffsetArray(collect(rows), firstindex(base.select) - 1), ultimate, info, base.metadata)
end

"""
    cohort(base, scale; age, year, issue_age=nothing, base_year=nothing,
           last_age=nothing, extrapolation=:source, allow_open_band=false)

Return an `UltimateTable` for a life aged `age` in `year`. At age `age + k` use
the rate projected to `year + k`. Include the rate labelled `last_age`,
defaulting to the end of the row. Supply the original `issue_age` for a select
table. Other options follow [`improve`](@ref) and [`locate`](@ref).
"""
function cohort(
        base::MortalityTable, scale::ImprovementScale; age, year, issue_age = nothing,
        base_year = nothing, last_age = nothing, extrapolation = :source, allow_open_band = false
    )
    by = _projection_year(base, base_year, year, extrapolation)
    base isa SelectUltimateTable && isnothing(issue_age) && throw(ArgumentError("supply issue_age"))
    x = something(issue_age, age)
    stop = something(last_age, covered_through(base; issue_age = x) - 1)
    x <= age <= stop || throw(ArgumentError("invalid cohort ages"))
    improved = _improver(scale, by, year + stop - age, extrapolation)
    q = map(a -> improved(base[locate(base, (issue_age = x, attained_age = a); allow_open_band)], a, year + a - age), age:stop)
    info = _projection_info(
        base, scale, :cohort, (; base_year = by, age, year, issue_age, last_age = stop, extrapolation, allow_open_band);
        axes = (TableAxis(:attained_age, age:stop),), base_year = year, anchor_age = age, time_basis = TimeBasis.Cohort
    )
    return UltimateTable(OffsetArray(q, age - 1), info, base.metadata)
end

"""
    lives_to_rates(t::DataTable)

Convert survivor counts at consecutive exact ages into an ultimate table.
The count must be positive wherever it serves as the denominator and the next
count must lie between zero and the current count. The last count supplies no
rate of its own because there is no subsequent observation.
"""
function lives_to_rates(t::DataTable)
    info = tableinfo(t)
    a = only(info.axes)
    info.measure == :lives && a.name == :attained_age && a.coverage.kind == LabelCoverage.Exact &&
        isempty(a.coverage.bounds) || throw(ArgumentError("expected exact-age survivor counts"))
    v = rawvalues(t)
    length(v) > 1 && all(x -> !ismissing(x) && isfinite(x) && x >= 0, v) ||
        throw(ArgumentError("need at least two valid survivor counts"))
    ages = firstindex(v):(lastindex(v) - 1)
    q = map(ages) do x
        v[x] > 0 && v[x] >= v[x + 1] || throw(ArgumentError("invalid survivor counts at $x"))
        (v[x] - v[x + 1]) / v[x]
    end
    src = Derivation(:lives_to_rates, (info.source,), (; radix = first(v)))
    rates_info = TableInfo(;
        _fields(info)..., source = src, measure = :probability, event = :death,
        axes = (TableAxis(:attained_age, ages),), basis = ProbabilityBasis.Absolute, period = Year(1), notes = ()
    )
    return UltimateTable(OffsetArray(q, first(ages) - 1), rates_info, t.metadata)
end
