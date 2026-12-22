using Printf: @sprintf

# Documenter renders these in both themes. All labels and points use the examples' data.
function improvement_figure(years, ages, period_rates)
    io = IOBuffer()
    print(io, """
    <div style="overflow-x:auto">
    <svg viewBox="0 0 640 266" style="display:block;min-width:500px;width:100%" role="img"
         aria-labelledby="cohort-title cohort-desc" xmlns="http://www.w3.org/2000/svg">
    <title id="cohort-title">Period and cohort mortality rates</title>
    <desc id="cohort-desc">The first column holds rates in $(first(years)). The diagonal follows someone aged $(first(ages)) in $(first(years)), adding one to age and year each step.</desc>
    <g fill="currentColor" text-anchor="middle" font-size="16">
    <text x="52" y="23">Age</text>
    """)
    for (j, year) in enumerate(years)
        x = 166 + 130 * (j - 1)
        println(io, """<text x="$x" y="23" font-weight="600">$year</text>""")
        for (i, age) in enumerate(ages)
            y = 55 + 46 * (i - 1)
            j == 1 && println(io, """<text x="52" y="$(y + 6)">$age</text>""")
            if j == 1
                println(io, """<rect x="$(x - 62)" y="$(y - 21)" width="124" height="42" rx="6" fill="#3985ca" fill-opacity=".2"/>""")
            end
            if i == j
                println(io, """<rect x="$(x - 62)" y="$(y - 21)" width="124" height="42" rx="6" fill="none" stroke="#dc852a" stroke-width="3"/>""")
            end
            rate = @sprintf("%.4f", 100 * period_rates[j][age])
            println(io, """<text x="$x" y="$(y + 6)" font-variant-numeric="tabular-nums">$rate%</text>""")
        end
    end
    print(io, """
    <rect x="65" y="235" width="23" height="18" fill="#3985ca" fill-opacity=".3"/>
    <text x="100" y="250" text-anchor="start">Period · first column</text>
    <rect x="336" y="235" width="23" height="18" fill="none" stroke="#dc852a" stroke-width="3"/>
    <text x="371" y="250" text-anchor="start">Cohort · diagonal</text>
    </g></svg></div>""")
    return Base.HTML(String(take!(io)))
end

function comparison_figure(ages, earlier, later)
    io = IOBuffer()
    x(a) = 65 + 535 * (a - first(ages)) / (last(ages) - first(ages))
    top_percent = 12
    y(q) = 250 - 200 * (100 * q / top_percent)
    print(io, """
    <div style="overflow-x:auto">
    <svg viewBox="0 0 640 324" style="display:block;min-width:460px;width:100%" role="img"
         aria-labelledby="rates-title rates-desc" xmlns="http://www.w3.org/2000/svg">
    <title id="rates-title">Annual death probabilities for issue age 80</title>
    <desc id="rates-desc">The 2017 table starts below the 2001 table, crosses it between ages 86 and 87 and ends above it at 89.</desc>
    <g fill="currentColor" font-size="15" text-anchor="middle">
    """)
    for percent in 0:2:top_percent
        h = y(percent / 100)
        print(io, """<path d="M65 $h H600" stroke="currentColor" opacity=".2"/>
        <text x="52" y="$(h+5)" text-anchor="end">$percent%</text>""")
    end
    for a in ages
        println(io, """<text x="$(x(a))" y="274">$a</text>""")
    end
    for (series, label, color, dash, key) in
            ((earlier, "2001 CSO", "#3884c6", "none", 160),
             (later, "2017 CSO", "#d27a19", "8 4", 366))
        points = join(("$(x(a)),$(y(series[a]))" for a in ages), " ")
        print(io, """<polyline points="$points" fill="none" stroke="$color" stroke-width="3" stroke-dasharray="$dash"/>
        <path d="M$key 19 h44" stroke="$color" stroke-width="3" stroke-dasharray="$dash"/>
        <text x="$(key+54)" y="24" text-anchor="start">$label</text>""")
    end
    print(io, """<text x="330" y="306">Attained age at the start of the year</text></g></svg></div>""")
    return Base.HTML(String(take!(io)))
end
