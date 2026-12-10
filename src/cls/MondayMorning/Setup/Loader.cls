/// Loads the CrunchCo snapshot (data/contest) and the Monday Morning extra dataset
/// (data/crunchco-extra) into the SCO data model (SC_Data.*) and our own tables.
/// Idempotent: rows whose uid is already present are skipped, so it can run twice.
Class MondayMorning.Setup.Loader
{

/// Contest CSV -> SC_Data table, with header -> column mapping.
/// Order matters: parents before children (SC_Data has real foreign keys).
ClassMethod Plan() As %String [ Language = python ]
{
import json
plan = [
  ["locations.csv", "Location", {"ID":"uid","Name":"name","Type":"type","Status":"status","Street":"street","City":"city","State":"stateProvince","Country":"country","Zip":"postalCode","Coordinates":"coordinates"}],
  ["carriers.csv", "Carrier", {"ID":"uid","Name":"name","Type":"type","Status":"status"}],
  ["suppliers.csv", "Supplier", {"ID":"uid","Name":"name","Type":"type","Status":"status","PrimaryLocation":"primaryLocationId"}],
  ["customers.csv", "Customer", {"ID":"uid","Name":"name","Type":"type","Status":"status","PrimaryLocation":"primaryLocationId"}],
  ["products.csv", "Product", {"ID":"uid","Name":"name","Type":"type","Brand":"productBrand","Category":"productCategory","Family":"productFamily"}],
  ["BOM.csv", "BOM", {"bomid":"uid","ProductId":"productId","ItemId":"itemId","Parent Item Id":"parentItemId","Quantity":"quantity","Unit of Measure":"unitOfMeasure","Is Alternate":"isAlternate","SubstituteFor":"substituteFor"}],
  ["demandPlan.csv", "DemandPlan", {"ID":"uid","Product":"productId","Location":"locationId","StartDate":"startDate","PeriodLength":"timeFrameDays","Quantity":"quantity","QuantityUOM":"quantityUom"}],
  ["inventoryThresholds.csv", "InventoryThreshold", {"id":"uid","LocationId":"siteLocationId","ProductId":"productId","UpperThreshold":"quantityUpperThreshold","LowerThreshold":"quantityLowerThreshold"}],
  ["productInventory.csv", "ProductInventory", {"id":"uid","LocationId":"siteLocationId","ProductId":"productId","Quantity":"quantity","UoM":"quantityUom","ExpirationDate":"expirationDate"}],
  ["purchaseOrders.csv", "PurchaseOrder", {"ID":"uid","SupplierId":"supplierId","Status":"orderStatus","PlacedDate":"orderPlacedDate","ShipTo":"shipToLocationId","OrderValue":"orderValue","ValueCurrency":"orderCurrency","RequestShipDate":"requestedShipDate","RequestedDeliveryDate":"requestedDeliveryDate"}],
  ["purchaseOrderLines.csv", "PurchaseOrderLine", {"ID":"uid","OrderId":"purchaseOrderId","lineNumber":"lineNumber","ProductId":"productId","Quantity":"quantity","UoM":"unitOfMeasure","Status":"status","Value":"value","Currency":"valueCurrency"}],
  ["salesOrders.csv", "SalesOrder", {"ID":"uid","CustomerId":"customerId","Status":"orderStatus","PlacedDate":"orderPlacedDate","ShipTo":"shipToLocationId","OrderValue":"orderValue","ValueCurrency":"orderCurrency","RequestShipDate":"requestedShipDate","RequestedDeliveryDate":"requestedDeliveryDate","CommittedShipDate":"committedShipDate","CommittedDeliveryDate":"committedDeliveryDate"}],
  ["salesOrderLines.csv", "SalesOrderLine", {"ID":"uid","OrderId":"salesOrderId","lineNumber":"lineNumber","ProductId":"productId","Quantity":"quantity","UoM":"unitOfMeasure","Status":"status","Value":"value","Currency":"valueCurrency"}],
  ["supplyShipments.csv", "SupplyShipment", {"ID":"uid","SupplierId":"supplierId","Status":"status","CarrierID":"carrierId","OriginId":"originLocationId","DestinationId":"destinationLocationId","ShipDate":"actualShipDate","ETA":"estimatedTimeOfArrival","DeliveryDate":"actualTimeOfArrival","RequestedDeliveryDate":"requestedTimeOfArrival","CommittedDeliveryDate":"committedTimeOfArrival","TransportMode":"transportMode","LatestCoordinate":"latestCoordinate"}],
  ["supplyShipmentLines.csv", "SupplyShipmentLine", {"ID":"uid","ShipmentId":"supplyShipmentId","lineNumber":"lineNumber","OrderLineId":"purchaseOrderLineId","OrderId":"purchaseOrderId","OrderLineNumber":"purchaseOrderLineNumber","ProductId":"productId","Quantity":"quantityShipped","UoM":"unitOfMeasure"}],
  ["salesShipments.csv", "SalesShipment", {"ID":"uid","CustomerId":"customerId","Status":"status","CarrierID":"carrierId","OriginId":"originLocationId","DestinationId":"destinationLocationId","ShipDate":"actualShipDate","ETA":"estimatedTimeOfArrival","DeliveryDate":"actualTimeOfArrival","RequestedDeliveryDate":"requestedTimeOfArrival","CommittedDeliveryDate":"committedTimeOfArrival","TransportMode":"transportMode","LatestCoordinate":"latestCoordinate"}],
  ["salesShipmentLines.csv", "SalesShipmentLine", {"ID":"uid","ShipmentId":"salesShipmentId","lineNumber":"lineNumber","OrderLineId":"salesOrderLineId","OrderId":"salesOrderId","OrderLineNumber":"salesOrderLineNumber","ProductId":"productId","Quantity":"quantityShipped","UoM":"unitOfMeasure"}],
]
return json.dumps(plan)
}

/// Load everything. dir = folder that holds contest/ and crunchco-extra/.
/// Returns a JSON string with row counts per table.
ClassMethod LoadAll(dir As %String) As %String [ Language = python ]
{
import csv, json, os, iris

plan = json.loads(iris.cls(__name__).Plan())
contest = os.path.join(dir, "contest")
extra = os.path.join(dir, "crunchco-extra")
report = {}

def norm(col, val):
    if val is None:
        return None
    val = val.strip()
    if val == "":
        return None
    if col == "isAlternate":
        return 1 if val.upper() in ("YES", "Y", "TRUE", "1") else 0
    if col == "latestCoordinate":
        # SCO validates this field (the raw 15-decimal value is rejected): keep 6 decimals
        try:
            lat, lon = [float(x) for x in val.split(",")]
            return f"{lat:.6f},{lon:.6f}"
        except ValueError:
            return None
    if col.endswith("Date") or col.endswith("Arrival") or col == "startDate":
        return val if len(val) > 10 else val + " 00:00:00"
    return val

# where each lot sits (own dataset), written to ProductInventory.locationNumber
zone_of = {}
lz = os.path.join(extra, "lotZones.csv")
if os.path.exists(lz):
    with open(lz, newline="") as f:
        for r in csv.DictReader(f):
            zone_of[r["InventoryId"]] = r["ZoneId"]

for fname, table, mapping in plan:
    path = os.path.join(contest, fname)
    if not os.path.exists(path):
        report[table] = "missing " + fname
        continue
    cols = list(mapping.values())
    extra_cols = []
    if table == "ProductInventory":
        extra_cols = ["lotNumber", "locationNumber", "status"]
    if table == "Location":
        extra_cols = ["latitude", "longitude"]
    if table in ("SupplyShipment", "SalesShipment"):
        extra_cols = ["deliveredDateTime"]
    allcols = cols + extra_cols
    existing = set()
    try:
        for row in iris.sql.exec(f"SELECT uid FROM SC_Data.{table}"):
            existing.add(row[0])
    except Exception as e:
        report[table] = "cannot read existing rows: " + str(e)[:300]
        continue
    # Python None reaches IRIS as "" (not NULL), which a timestamp column rejects,
    # so each row is inserted with only its non-empty columns (statements cached per shape).
    stmts = {}
    added = skipped = rejected = 0
    first_error = None
    with open(path, newline="", encoding="utf-8-sig") as f:
        for r in csv.DictReader(f):
            vals = [norm(c, r.get(h)) for h, c in mapping.items()]
            uid = vals[0]
            if not uid or uid in existing:
                skipped += 1
                continue
            if table == "ProductInventory":
                vals += ["LOT-" + uid[:8].upper(), zone_of.get(uid), "Available"]
            if table == "Location":
                lat = lon = None
                c = (r.get("Coordinates") or "").split(",")
                if len(c) == 2:
                    lat, lon = c[0].strip(), c[1].strip()
                vals += [lat, lon]
            if table in ("SupplyShipment", "SalesShipment"):
                vals += [norm("actualTimeOfArrival", r.get("DeliveryDate"))]
            pairs = [(c, v) for c, v in zip(allcols, vals) if v is not None]
            shape = tuple(c for c, _ in pairs)
            if shape not in stmts:
                stmts[shape] = iris.sql.prepare(f"INSERT INTO SC_Data.{table} ({', '.join(shape)}) VALUES ({', '.join('?' for _ in shape)})")
            try:
                stmts[shape].execute(*[v for _, v in pairs])
            except Exception as e:
                rejected += 1
                if first_error is None:
                    first_error = f"{uid}: {str(e)[:160]} | " + json.dumps(dict(zip(allcols, vals)))[:600]
                continue
            existing.add(uid)
            added += 1
    report[table] = {"added": added, "skipped": skipped, "rejected": rejected}
    if first_error:
        report[table]["firstError"] = first_error

try:
    report["MondayMorning"] = json.loads(iris.cls("MondayMorning.Setup.Loader").LoadExtra(extra))
except Exception as e:
    report["MondayMorning"] = "error: " + str(e)[:300]
return json.dumps(report)
}

/// Own dataset: warehouse zones and hourly zone humidity readings.
ClassMethod LoadExtra(extra As %String) As %String [ Language = python ]
{
import csv, json, os, iris
out = {}
zp = os.path.join(extra, "warehouseZones.csv")
if os.path.exists(zp):
    iris.cls("MondayMorning.Data.Zone")._DeleteExtent()
    st = iris.sql.prepare("INSERT INTO MondayMorning_Data.Zone (ZoneId, LocationId, Name, DraftFactor, RhAlertPct, TypicalCategories) VALUES (?,?,?,?,?,?)")
    n = 0
    with open(zp, newline="") as f:
        for r in csv.DictReader(f):
            st.execute(r["ZoneId"], r["LocationId"], r["Name"], r["DraftFactor"], r["RhAlertPct"], r["TypicalCategories"])
            n += 1
    out["zones"] = n
rp = os.path.join(extra, "zoneHumidityReadings.csv")
if os.path.exists(rp):
    iris.cls("MondayMorning.Data.ZoneReading")._DeleteExtent()
    st = iris.sql.prepare("INSERT INTO MondayMorning_Data.ZoneReading (ZoneId, ReadingTime, IndoorRhPct, OutdoorRhPct, TempC, Source) VALUES (?,?,?,?,?,'sensor-log')")
    n = 0
    with open(rp, newline="") as f:
        for r in csv.DictReader(f):
            st.execute(r["ZoneId"], r["ReadingTime"], r["IndoorRhPct"], r["OutdoorRhPct"], r["TempC"])
            n += 1
    out["zoneReadings"] = n
return json.dumps(out)
}

}
