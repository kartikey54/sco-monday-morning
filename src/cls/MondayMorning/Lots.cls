/// Task 2: which lot should the warehouse team pick next?
/// First-expiry-first-out over SC_Data.ProductInventory, skipping lots that are
/// empty, already expired, or expire too soon to ship (default: within 3 weeks).
Class MondayMorning.Lots
{

/// Returns {item, itemName, asOf, minShipDays, shipCutoff, lot, skipped[], message}
/// item     product id (e.g. PART003) or exact product name
/// asOf     YYYY-MM-DD, default MondayMorning.Config.AsOf()
/// minDays  shelf life a lot must still have, default 21
ClassMethod NextLot(item As %String, asOf As %String = "", minDays As %Integer = "", site As %String = "") As %DynamicObject
{
    set:asOf="" asOf = ##class(MondayMorning.Config).AsOf()
    set:minDays="" minDays = ##class(MondayMorning.Config).#MINSHIPDAYS
    set:site="" site = ##class(MondayMorning.Config).#WAREHOUSE
    set result = {"item": (item), "asOf": (asOf), "minShipDays": (+minDays), "site": (site), "lot": null, "skipped": []}

    set asOfH = $zdateh(asOf, 3, , , , , , , "")
    if asOfH = "" { set result.error = "asOf must be YYYY-MM-DD" quit result }
    set cutoff = $zdate(asOfH + minDays, 3)_" 00:00:00"
    set asOfTs = asOf_" 00:00:00"
    set result.shipCutoff = cutoff

    // accept an id or a product name
    set productId = "", name = ""
    &sql(SELECT uid, name INTO :productId, :name FROM SC_Data.Product WHERE uid = :item OR name = :item)
    if SQLCODE '= 0 { set result.error = "unknown item "_item quit result }
    set result.item = productId, result.itemName = name

    // Lots without an expiration date never expire: they sort last.
    set sql = "SELECT uid, lotNumber, quantity, quantityReserved, expirationDate, locationNumber, storageDate "_
              "FROM SC_Data.ProductInventory WHERE productId = ? AND siteLocationId = ? "_
              "ORDER BY CASE WHEN expirationDate IS NULL THEN 1 ELSE 0 END, expirationDate, storageDate, uid"
    set rs = ##class(%SQL.Statement).%ExecDirect(, sql, productId, site)
    while rs.%Next() {
        set exp = rs.expirationDate
        set free = rs.quantity - rs.quantityReserved
        set lot = {"inventoryId": (rs.uid), "lotNumber": (rs.lotNumber), "quantityAvailable": (+free),
                   "expirationDate": (exp), "zone": (rs.locationNumber),
                   "zoneName": (##class(MondayMorning.Lookup).ZoneName(rs.locationNumber))}
        if exp '= "" { set lot.daysOfShelfLife = $zdateh($piece(exp, " "), 3) - asOfH }
        set reason = ""
        if free <= 0 { set reason = "no stock" }
        // string comparison of ODBC timestamps (]  = "sorts after"); < would compare numbers
        elseif (exp '= "") && (asOfTs ] exp) { set reason = "expired" }
        elseif (exp '= "") && (cutoff ] exp) { set reason = "expires within "_minDays_" days" }
        if reason '= "" {
            set lot.reason = reason
            do result.skipped.%Push(lot)
            continue
        }
        set result.lot = lot
        quit
    }
    if result.lot = "" {
        set result.message = "No lot of "_name_" has "_minDays_"+ days of shelf life left. Reorder or substitute."
    } else {
        set result.message = "Pick "_result.lot.lotNumber_" ("_result.lot.quantityAvailable_" available, expires "_$piece(result.lot.expirationDate, " ")_") from "_result.lot.zoneName_"."
    }
    quit result
}

/// SQL entry point: SELECT MondayMorning.Lots_NextLotJson('PART003')
ClassMethod NextLotJson(item As %String, asOf As %String = "") As %String(MAXLEN = "") [ SqlProc ]
{
    quit ..NextLot(item, asOf).%ToJSON()
}

/// Cycle count correction: set the on-hand quantity of one lot (inventory uid or lot number).
/// The change goes through SQL, so the field audit records who changed it, from what, to what.
/// Returns {inventoryId, lotNumber, before, after} or {error}.
ClassMethod Count(lot As %String, quantity As %String) As %DynamicObject
{
    quit:(quantity="")||(quantity'?1.N) {"error": "quantity must be a whole number, 0 or more"}
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, lotNumber, quantity, quantityReserved FROM SC_Data.ProductInventory WHERE uid = ? OR lotNumber = ?", lot, lot)
    quit:'rs.%Next() {"error": ("unknown lot "_lot)}
    set out = {"inventoryId": (rs.uid), "lotNumber": (rs.lotNumber), "before": (+rs.quantity), "after": (+quantity)}
    quit:+quantity<rs.quantityReserved {"error": ("quantity "_quantity_" is below the "_(+rs.quantityReserved)_" units already reserved")}
    set r = ##class(%SQL.Statement).%ExecDirect(, "UPDATE SC_Data.ProductInventory SET quantity = ? WHERE uid = ?", +quantity, out.inventoryId)
    quit:r.%SQLCODE<0 {"error": (r.%Message)}
    quit out
}

}
