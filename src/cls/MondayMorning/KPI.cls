/// Evaluates SCO Business KPI definitions (SC.Core.Analytics.KPI.KpiDefinition) with MDX,
/// returning exact values. SCO's own /kpi/values endpoint rounds percentages up to whole
/// numbers (sco-bug-reports #23), so the dashboard reads the same definitions here and
/// keeps one decimal. The definition stays the single source of truth.
Class MondayMorning.KPI
{

/// Returns {name, label, valueType, value, raw, base, thresholds, values:[{label, value, raw, base}]}
ClassMethod Value(name As %String, expandDimension As %String = "") As %DynamicObject
{
    set out = {"name": (name)}
    &sql(SELECT ID INTO :id FROM SC_Core_Analytics_KPI.KpiDefinition WHERE name = :name)
    if SQLCODE '= 0 { set out.error = "no KPI "_name quit out }
    set def = ##class(SC.Core.Analytics.KPI.KpiDefinition).%OpenId(id)
    set spec = def.deepseeKpiSpec
    set out.label = def.label, out.valueType = spec.valueType
    set out.watchingThreshold = def.watchingThreshold, out.warningThreshold = def.warningThreshold
    set measure = "[Measures].["_$select(spec.kpiMeasure="": "%COUNT", 1: spec.kpiMeasure)_"]"

    set kpiFilter = "", baseFilter = ""
    for i = 1:1:spec.baseConditions.Count() {
        set c = spec.baseConditions.GetAt(i)
        set:c'="" baseFilter = baseFilter_" %FILTER "_c
    }
    set kpiFilter = baseFilter
    for i = 1:1:spec.kpiConditions.Count() {
        set c = spec.kpiConditions.GetAt(i)
        set:c'="" kpiFilter = kpiFilter_" %FILTER "_c
    }
    set level = ""
    if expandDimension '= "" {
        for i = 1:1:spec.kpiDimensions.Count() {
            set d = spec.kpiDimensions.GetAt(i)
            set:d.name=expandDimension level = d.cubeDimension
        }
        if level = "" { set out.error = "no dimension "_expandDimension quit out }
    }
    set pct = (spec.valueType = "percentage")
    set raw = ..Run(measure, spec.cube, kpiFilter, level, .rawRows)
    set base = $select(pct: ..Run(measure, spec.cube, baseFilter, level, .baseRows), 1: "")
    set out.raw = raw
    if pct {
        set out.base = base
        set out.value = $select(base: $normalize(raw / base * 100, 1), 1: "")
    } else {
        set out.value = $normalize(raw, 2)
    }
    if level '= "" {
        set out.expandDimension = expandDimension
        set out.values = []
        // every member that appears in either query
        merge keys = baseRows
        merge keys = rawRows
        set key = ""
        for {
            set key = $order(keys(key))
            quit:key=""
            set r = +$get(rawRows(key))
            set row = {"label": (key), "raw": (r)}
            if pct {
                set b = +$get(baseRows(key))
                set row.base = b, row.value = $select(b: $normalize(r / b * 100, 1), 1: "")
            } else {
                set row.value = $normalize(r, 2)
            }
            do out.values.%Push(row)
        }
    }
    quit out
}

/// Runs one MDX query; returns the total and fills rows(member)=value when level is given.
ClassMethod Run(measure As %String, cube As %String, filter As %String, level As %String, Output rows) As %Numeric
{
    kill rows
    set mdx = "SELECT "_measure_" ON 0"_$select(level'="": ", NON EMPTY "_level_".Members ON 1", 1: "")_" FROM ["_cube_"]"_filter
    set rs = ##class(%DeepSee.ResultSet).%New()
    set sc = rs.%PrepareMDX(mdx)
    if sc { set sc = rs.%Execute() }
    if 'sc { throw ##class(%Exception.StatusException).CreateFromStatus(sc) }
    if level = "" { quit +rs.%GetOrdinalValue(1) }
    set total = 0
    for r = 1:1:rs.%GetRowCount() {
        set v = +rs.%GetOrdinalValue(1, r)
        kill lbl
        do rs.%GetOrdinalLabel(.lbl, 2, r)
        set rows($get(lbl(1), "?")) = v
        set total = total + v
    }
    quit total
}

}
