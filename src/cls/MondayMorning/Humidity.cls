/// Task 3: humidity alerts.
/// 1. Ingest: hourly outdoor humidity for the warehouse coordinates from Open-Meteo
///    (Embedded Python, no API key), stored in MondayMorning.Data.WeatherObservation.
/// 2. Model: indoor humidity per zone = 38 + DraftFactor * (outdoor - 38), the same
///    model the zone sensor log (own dataset) follows, stored as ZoneReading(weather-model).
/// 3. Alert: when any zone is over its limit, open (or update) one SCO Issue per zone
///    per day, listing the soft-goods lots stored in that zone.
Class MondayMorning.Humidity
{

/// Where the dashboard and issues say an alert came from.
Parameter ISSUESOURCE = "MondayMorning";

Parameter ISSUECATEGORY = "Humidity";

/// Fetch the forecast for the warehouse (past 2 days + next 3 days).
/// Returns JSON {ok, source, rows, error}. Falls back to the newest sensor-log
/// outdoor values when the internet is not reachable, so the demo still works offline.
ClassMethod IngestWeather(locationId As %String = "") As %String [ Language = python ]
{
import json, urllib.request, urllib.error, iris
cfg = iris.cls("MondayMorning.Config")
if not locationId:
    locationId = cfg._GetParameter("WAREHOUSE")
lat = lon = None
for row in iris.sql.exec("SELECT latitude, longitude, coordinates FROM SC_Data.Location WHERE uid = ?", locationId):
    lat, lon, coords = row
    if (not lat or not lon) and coords and "," in coords:
        lat, lon = [c.strip() for c in coords.split(",")[:2]]
if not lat:
    return json.dumps({"ok": False, "error": "location " + locationId + " has no coordinates"})

url = ("https://api.open-meteo.com/v1/forecast?latitude=%s&longitude=%s"
       "&hourly=relative_humidity_2m,temperature_2m,precipitation&past_days=2&forecast_days=3&timezone=GMT") % (lat, lon)
rows = []
kind = "forecast"
err = None
try:
    with urllib.request.urlopen(url, timeout=15) as r:
        data = json.loads(r.read().decode())
    h = data["hourly"]
    for t, rh, tc, pr in zip(h["time"], h["relative_humidity_2m"], h["temperature_2m"], h["precipitation"]):
        if rh is None:
            continue
        rows.append((t.replace("T", " ") + ":00", rh, tc, pr))
except Exception as e:  # offline: replay the sensor log's outdoor readings
    err = str(e)[:200]
    kind = "fixture"
    for t, rh, tc in iris.sql.exec("SELECT TOP 72 ReadingTime, OutdoorRhPct, TempC FROM MondayMorning_Data.ZoneReading WHERE ZoneId = 'Z-DOCK' AND Source = 'sensor-log' ORDER BY ReadingTime DESC"):
        rows.append((t, rh, tc, None))

obs = iris.cls("MondayMorning.Data.WeatherObservation")
n = 0
for t, rh, tc, pr in rows:
    o = None
    for (oid,) in iris.sql.exec("SELECT ID FROM MondayMorning_Data.WeatherObservation WHERE LocationId = ? AND ObservedAt = ?", locationId, t):
        o = obs._OpenId(oid)
    if o is None:
        o = obs._New()
        o.LocationId = locationId
        o.ObservedAt = t
    o.RelativeHumidityPct = rh
    o.TemperatureC = tc
    if pr is not None:
        o.PrecipitationMm = pr
    o.Kind = kind
    st = o._Save()
    n += 1
return json.dumps({"ok": True, "source": "open-meteo" if kind == "forecast" else "sensor-log fallback", "rows": n, "error": err, "latitude": lat, "longitude": lon})
}

/// Rebuild the weather-model zone readings from the stored weather observations.
ClassMethod ModelZones(locationId As %String = "") As %Integer
{
    set:locationId="" locationId = ##class(MondayMorning.Config).#WAREHOUSE
    &sql(DELETE FROM MondayMorning_Data.ZoneReading WHERE Source = 'weather-model')
    set n = 0
    set zs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ZoneId, DraftFactor FROM MondayMorning_Data.Zone WHERE LocationId = ?", locationId)
    while zs.%Next() {
        set ws = ##class(%SQL.Statement).%ExecDirect(, "SELECT ObservedAt, RelativeHumidityPct, TemperatureC FROM MondayMorning_Data.WeatherObservation WHERE LocationId = ?", locationId)
        while ws.%Next() {
            set r = ##class(MondayMorning.Data.ZoneReading).%New()
            set r.ZoneId = zs.ZoneId, r.ReadingTime = ws.ObservedAt, r.Source = "weather-model"
            set r.OutdoorRhPct = ws.RelativeHumidityPct
            set r.IndoorRhPct = $normalize(38 + (zs.DraftFactor * (ws.RelativeHumidityPct - 38)), 1)
            set r.TempC = ws.TemperatureC
            do r.%Save()
            set n = n + 1
        }
    }
    quit n
}

/// Check every zone and open/update SCO issues. Two windows are checked:
///  - the snapshot: sensor-log readings in the 24 h before the end of AsOf() day
///  - live: weather-model readings from now to +48 h (the coming storm)
/// Returns {checkedAt, zones:[...], issues:[...]}.
ClassMethod Check(ingest As %Boolean = 1) As %DynamicObject
{
    set out = {"checkedAt": ($zdatetime($ztimestamp, 3, 1, 0)_" UTC"), "asOf": (##class(MondayMorning.Config).AsOf()), "zones": [], "issues": []}
    if ingest {
        set out.weather = {}.%FromJSON(..IngestWeather())
        set out.modelled = ..ModelZones()
    }
    set asOf = ##class(MondayMorning.Config).AsOf()
    set snapFrom = $zdate($zdateh(asOf, 3) - 1, 3)_" 00:00:00", snapTo = asOf_" 23:59:59"
    set now = $zdatetime($ztimestamp, 3, 1, 0), liveTo = $system.SQL.Functions.DATEADD("hh", 48, now)

    set zs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ZoneId, Name, RhAlertPct, TypicalCategories FROM MondayMorning_Data.Zone ORDER BY ZoneId")
    while zs.%Next() {
        set z = {"zoneId": (zs.ZoneId), "name": (zs.Name), "limitPct": (+zs.RhAlertPct)}
        set z.snapshot = ..Window(zs.ZoneId, "sensor-log", snapFrom, snapTo, zs.RhAlertPct)
        set z.next48h = ..Window(zs.ZoneId, "weather-model", now, liveTo, zs.RhAlertPct)
        do out.zones.%Push(z)
        if z.snapshot.hoursOver > 0 {
            do out.issues.%Push(..RaiseIssue(z, z.snapshot, "sensor log", asOf))
        }
        if z.next48h.hoursOver > 0 {
            do out.issues.%Push(..RaiseIssue(z, z.next48h, "forecast", $piece(now, " ")))
        }
    }
    quit out
}

/// Readings summary for one zone in [from, to].
ClassMethod Window(zoneId As %String, source As %String, from As %String, to As %String, limit As %Numeric) As %DynamicObject
{
    set w = {"from": (from), "to": (to), "readings": 0, "hoursOver": 0, "maxRhPct": null, "peakAt": null, "firstOverAt": null}
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ReadingTime, IndoorRhPct FROM MondayMorning_Data.ZoneReading WHERE ZoneId = ? AND Source = ? AND ReadingTime BETWEEN ? AND ? ORDER BY ReadingTime", zoneId, source, from, to)
    while rs.%Next() {
        set w.readings = w.readings + 1
        if (w.maxRhPct = "") || (rs.IndoorRhPct > w.maxRhPct) { set w.maxRhPct = +rs.IndoorRhPct, w.peakAt = rs.ReadingTime }
        if rs.IndoorRhPct > limit {
            set w.hoursOver = w.hoursOver + 1
            set:w.firstOverAt="" w.firstOverAt = rs.ReadingTime
        }
    }
    quit w
}

/// Lots stored in a zone, soft goods (cookies, chocolate, snacks) first, most quantity first.
ClassMethod LotsAtRisk(zoneId As %String) As %DynamicArray
{
    set arr = []
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT i.uid, i.lotNumber, i.productId, p.name, p.productCategory, i.quantity, i.expirationDate FROM SC_Data.ProductInventory i LEFT JOIN SC_Data.Product p ON p.uid = i.productId WHERE i.locationNumber = ? AND i.quantity > 0 ORDER BY CASE WHEN p.productCategory IN ('Cookies','Chocolate','Snacks') THEN 0 ELSE 1 END, i.quantity DESC", zoneId)
    while rs.%Next() {
        do arr.%Push({"inventoryId": (rs.uid), "lotNumber": (rs.lotNumber), "productId": (rs.productId), "product": (rs.name), "category": (rs.productCategory), "quantity": (+rs.quantity), "expirationDate": (rs.expirationDate)})
    }
    quit arr
}

/// Open or update the SCO issue for this zone and day. Idempotent (uid per zone/day/source).
ClassMethod RaiseIssue(zone As %DynamicObject, window As %DynamicObject, basis As %String, day As %String) As %DynamicObject
{
    set uid = "MM-HUM-"_zone.zoneId_"-"_$translate(day, "-")_"-"_$select(basis="forecast": "F", 1: "S")
    set lots = ..LotsAtRisk(zone.zoneId)
    set over = window.maxRhPct - zone.limitPct
    // severity: 1 = highest in SCO; urgency higher when the problem is still ahead of us
    set severity = $select(over >= 10: 1, over >= 5: 2, 1: 3)
    set urgency = $select(basis="forecast": 1, 1: 2)
    // SCO drops issues whose description is longer than 128 characters, so keep it short
    set desc = $extract(zone.name_": RH "_window.maxRhPct_"% (limit "_zone.limitPct_"%), "_window.hoursOver_" h over, "_basis, 1, 128)
    set data = {"zone": (zone), "window": (window), "basis": (basis), "lotsAtRisk": (lots),
                "action": ("Move soft goods ("_lots.%Size()_" lots) from "_zone.name_" to Aisle B centre racks; close dock doors; run dehumidifier.")}

    set id = ""
    &sql(SELECT ID INTO :id FROM SC_Data.Issue WHERE uid = :uid)
    set issue = $select(SQLCODE=0: ##class(SC.Data.Issue).%OpenId(id), 1: "")
    set new = '$isobject(issue)
    if new {
        set issue = ##class(SC.Data.Issue).%New()
        set issue.uid = uid
        set issue.status = "open"
        set issue.triggerType = "externalEvent"
        set issue.source = ..#ISSUESOURCE
        set issue.issueCategory = ..#ISSUECATEGORY
    }
    set issue.description = desc
    set issue.severity = severity
    set issue.urgency = urgency
    set issue.triggerObjectId = zone.zoneId
    set issue.issueRegion = ##class(MondayMorning.Config).#WAREHOUSE
    if lots.%Size() {
        set issue.impactedObjectType = "ProductInventory"
        set issue.impactedObjectId = lots.%Get(0).inventoryId
    }
    // issueData holds at most 512 characters: keep a compact summary there and the
    // full detail (every lot at risk) in ^MondayMorning("issue", uid) for the dashboard
    set ^MondayMorning("issue", uid) = data.%ToJSON()
    set lotList = ""
    for i = 0:1:lots.%Size()-1 { set lotList = lotList_$select(i: ",", 1: "")_lots.%Get(i).lotNumber }
    set compact = {"zone": (zone.zoneId), "maxRh": (window.maxRhPct), "limit": (zone.limitPct), "hoursOver": (window.hoursOver), "peakAt": (window.peakAt), "basis": (basis), "lots": (lots.%Size()), "lotNumbers": ($extract(lotList, 1, 200))}
    set issue.issueData = $extract(compact.%ToJSON(), 1, 512)
    set sc = issue.%Save()
    quit {"uid": (uid), "created": (''new), "saved": ($select(sc: 1, 1: $system.Status.GetErrorText(sc))), "severity": (severity), "description": (desc), "lotsAtRisk": (lots.%Size())}
}

}
