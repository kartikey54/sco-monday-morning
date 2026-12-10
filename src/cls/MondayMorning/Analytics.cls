/// Embedded Python analytics for Sam's Monday morning.
Class MondayMorning.Analytics
{

/// Supplier scorecard and call list (Embedded Python).
/// For each supplier: on-time rate (delivered shipments vs committed arrival, 8 h grace),
/// average and p90 days late, transit lead time (ship -> arrival) median and p90,
/// last 14 days vs before (trend), and in-transit shipments whose ETA is already past
/// the committed arrival: the ones Sam should call about.
ClassMethod SupplierScorecard(asOf As %String = "") As %String [ Language = python ]
{
import iris, json, statistics
from datetime import datetime, timedelta

cfg = iris.cls("MondayMorning.Config")
if not asOf:
    asOf = cfg.AsOf()
as_of = datetime.strptime(asOf, "%Y-%m-%d")
grace = timedelta(hours=float(cfg._GetParameter("LATEGRACEHOURS")))
recent_from = as_of - timedelta(days=14)

def ts(v):
    if not v:
        return None
    return datetime.strptime(str(v)[:19], "%Y-%m-%d %H:%M:%S")

def pct(values, p):
    if not values:
        return None
    v = sorted(values)
    k = (len(v) - 1) * p
    f = int(k)
    c = min(f + 1, len(v) - 1)
    return v[f] + (v[c] - v[f]) * (k - f)

names = {uid: name for uid, name in iris.sql.exec("SELECT uid, name FROM SC_Data.Supplier")}
rows = iris.sql.exec(
    "SELECT s.uid, s.supplierId, s.actualShipDate, s.actualTimeOfArrival, s.committedTimeOfArrival, "
    "s.estimatedTimeOfArrival, s.requestedTimeOfArrival FROM SC_Data.SupplyShipment s")
sup = {}
for uid, sid, shipped, arrived, committed, eta, requested in rows:
    d = sup.setdefault(sid, {"delivered": 0, "onTime": 0, "late": [], "transit": [],
                             "recent": [0, 0], "before": [0, 0], "callList": [], "inTransit": 0})
    shipped, arrived, committed, eta = ts(shipped), ts(arrived), ts(committed), ts(eta)
    if arrived:
        if arrived > as_of + timedelta(days=1):
            continue  # not yet happened at the snapshot date
        d["delivered"] += 1
        late_by = (arrived - committed) if committed else timedelta(0)
        on_time = late_by <= grace
        d["onTime"] += on_time
        d["late"].append(max(late_by.total_seconds() / 86400, 0) if not on_time else 0)
        if shipped:
            d["transit"].append((arrived - shipped).total_seconds() / 86400)
        bucket = d["recent"] if arrived >= recent_from else d["before"]
        bucket[0] += 1
        bucket[1] += on_time
    else:
        d["inTransit"] += 1
        if eta and committed and eta - committed > grace:
            d["callList"].append({"shipmentId": uid, "eta": str(eta), "committed": str(committed),
                                  "daysLate": round((eta - committed).total_seconds() / 86400, 1)})

out = []
for sid, d in sup.items():
    late_only = [x for x in d["late"] if x > 0]
    rate = d["onTime"] / d["delivered"] if d["delivered"] else None
    r_rate = d["recent"][1] / d["recent"][0] if d["recent"][0] else None
    b_rate = d["before"][1] / d["before"][0] if d["before"][0] else None
    d["callList"].sort(key=lambda x: -x["daysLate"])
    out.append({
        "supplierId": sid, "supplier": names.get(sid, sid),
        "delivered": d["delivered"], "onTime": d["onTime"],
        "onTimePct": round(rate * 100, 1) if rate is not None else None,
        "avgDaysLateWhenLate": round(statistics.mean(late_only), 1) if late_only else 0,
        "p90DaysLate": round(pct(d["late"], 0.9), 1) if d["late"] else None,
        "transitDaysMedian": round(statistics.median(d["transit"]), 1) if d["transit"] else None,
        "transitDaysP90": round(pct(d["transit"], 0.9), 1) if d["transit"] else None,
        "last14dOnTimePct": round(r_rate * 100, 1) if r_rate is not None else None,
        "before14dOnTimePct": round(b_rate * 100, 1) if b_rate is not None else None,
        "trend": (None if r_rate is None or b_rate is None else
                  "improving" if r_rate - b_rate > 0.05 else "worse" if b_rate - r_rate > 0.05 else "flat"),
        "inTransit": d["inTransit"],
        "predictedLate": len(d["callList"]),
        "callList": d["callList"][:10],
    })
out.sort(key=lambda x: (x["onTimePct"] if x["onTimePct"] is not None else 101))
return json.dumps({"asOf": asOf, "graceHours": grace.total_seconds() / 3600, "suppliers": out})
}

}
