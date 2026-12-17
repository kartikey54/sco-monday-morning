/// Monday Morning REST API, mounted at /mondaymorning/api (namespace SC).
///   GET  /lots/next/:item          next lot to pick (Task 2); ?asOf=YYYY-MM-DD&minDays=21
///   GET  /lots/next?item=PART003    same, query-string form
///   GET  /suppliers                 supplier scorecard + call list (Embedded Python)
///   GET  /kpi/:name                 exact value of an SCO Business KPI; ?expand=<dimension>
///   GET  /humidity                  zone humidity now and next 48 h, without ingesting
///   POST /humidity/check            ingest weather, model zones, open/update SCO issues (Task 3)
///   GET  /issues                    open SCO issues raised by Monday Morning
///   POST /issues/:uid/close         close one (SCO issue status -> closed)
///   GET  /dashboard                 everything Sam's screen needs in one call (Task 4)
///   POST /lots/:lot/count           cycle count: set a lot's on-hand quantity (audited)
///   GET  /audit/fields              audited fields (Ideas Portal DPI-I-978) with change counts
///   POST /audit/fields              start auditing {table, field}
///   DELETE /audit/fields/:table/:field  stop auditing a field
///   GET  /audit/tables              SCO tables and columns that can be audited
///   GET  /audit/history             who changed what; ?table=&field=&key=&by=&limit=
///   GET  /items                     item list for the lot picker
///   GET  /health                    liveness and data counts
Class MondayMorning.API.REST Extends %CSP.REST
{

Parameter CONTENTTYPE = "application/json";

Parameter CHARSET = "utf-8";

Parameter HandleCorsRequest = 1;

XData UrlMap [ XMLNamespace = "http://www.intersystems.com/urlmap" ]
{
<Routes>
  <Route Url="/health" Method="GET" Call="Health"/>
  <Route Url="/items" Method="GET" Call="Items"/>
  <Route Url="/lots/next" Method="GET" Call="NextLotQuery"/>
  <Route Url="/lots/next/:item" Method="GET" Call="NextLot"/>
  <Route Url="/lots/:lot/count" Method="POST" Call="CountLot"/>
  <Route Url="/audit/fields" Method="GET" Call="AuditFields"/>
  <Route Url="/audit/fields" Method="POST" Call="AuditWatch"/>
  <Route Url="/audit/fields/:table/:field" Method="DELETE" Call="AuditUnwatch"/>
  <Route Url="/audit/tables" Method="GET" Call="AuditTables"/>
  <Route Url="/audit/history" Method="GET" Call="AuditHistory"/>
  <Route Url="/suppliers" Method="GET" Call="Suppliers"/>
  <Route Url="/kpi/:name" Method="GET" Call="Kpi"/>
  <Route Url="/humidity" Method="GET" Call="Humidity"/>
  <Route Url="/humidity/check" Method="POST" Call="HumidityCheck"/>
  <Route Url="/issues" Method="GET" Call="Issues"/>
  <Route Url="/issues/:uid/close" Method="POST" Call="CloseIssue"/>
  <Route Url="/dashboard" Method="GET" Call="Dashboard"/>
</Routes>
}

ClassMethod Reply(obj As %DynamicAbstractObject, status As %String = "") As %Status
{
    set:status'="" %response.Status = status
    write obj.%ToJSON()
    quit $$$OK
}

ClassMethod Fail(msg As %String, status As %String = "400 Bad Request") As %Status
{
    quit ..Reply({"error": (msg)}, status)
}

ClassMethod Health() As %Status
{
    &sql(SELECT COUNT(*) INTO :lots FROM SC_Data.ProductInventory)
    &sql(SELECT COUNT(*) INTO :ships FROM SC_Data.SupplyShipment)
    &sql(SELECT COUNT(*) INTO :zones FROM MondayMorning_Data.Zone)
    quit ..Reply({"ok": true, "asOf": (##class(MondayMorning.Config).AsOf()), "lots": (lots), "supplyShipments": (ships), "zones": (zones), "version": "1.0.2"})
}

ClassMethod Items() As %Status
{
    set arr = []
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT DISTINCT p.uid, p.name, p.productCategory FROM SC_Data.Product p JOIN SC_Data.ProductInventory i ON i.productId = p.uid ORDER BY p.uid")
    while rs.%Next() { do arr.%Push({"id": (rs.uid), "name": (rs.name), "category": (rs.productCategory)}) }
    quit ..Reply(arr)
}

ClassMethod NextLotQuery() As %Status
{
    quit ..NextLot($get(%request.Data("item", 1)))
}

ClassMethod NextLot(item As %String) As %Status
{
    quit:item="" ..Fail("item is required, e.g. /lots/next/PART003")
    set r = ##class(MondayMorning.Lots).NextLot(item, $get(%request.Data("asOf", 1)), $get(%request.Data("minDays", 1)))
    if r.error '= "" { quit ..Reply(r, $select(r.error["unknown item": "404 Not Found", 1: "400 Bad Request")) }
    quit ..Reply(r)
}

ClassMethod Suppliers() As %Status
{
    quit ..Reply({}.%FromJSON(##class(MondayMorning.Analytics).SupplierScorecard($get(%request.Data("asOf", 1)))))
}

ClassMethod Kpi(name As %String) As %Status
{
    set r = "", err = ""
    try { set r = ##class(MondayMorning.KPI).Value(name, $get(%request.Data("expand", 1))) } catch ex { set err = ex.DisplayString() }
    quit:err'="" ..Fail("KPI query failed: "_err, "500 Internal Server Error")
    quit:r.error'="" ..Reply(r, "404 Not Found")
    quit ..Reply(r)
}

ClassMethod Humidity() As %Status
{
    quit ..Reply(##class(MondayMorning.Humidity).Check(0))
}

ClassMethod HumidityCheck() As %Status
{
    quit ..Reply(##class(MondayMorning.Humidity).Check(1))
}

ClassMethod OpenIssues() As %DynamicArray
{
    set arr = []
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid, description, severity, urgency, status, issueCategory, triggerObjectId, impactedObjectType, impactedObjectId, recordCreatedTime, lastUpdatedTime FROM SC_Data.Issue WHERE source = ? AND status <> 'closed' ORDER BY severity, urgency, uid", ##class(MondayMorning.Humidity).#ISSUESOURCE)
    while rs.%Next() {
        set i = {"uid": (rs.uid), "description": (rs.description), "severity": (rs.severity), "urgency": (rs.urgency), "status": (rs.status), "category": (rs.issueCategory), "zone": (rs.triggerObjectId), "impactedObjectType": (rs.impactedObjectType), "impactedObjectId": (rs.impactedObjectId), "created": (rs.recordCreatedTime), "updated": (rs.lastUpdatedTime)}
        set detail = $get(^MondayMorning("issue", rs.uid))
        if detail '= "" {
            set d = {}.%FromJSON(detail)
            set i.action = d.action, i.basis = d.basis, i.window = d.window, i.lotsAtRisk = d.lotsAtRisk
        }
        do arr.%Push(i)
    }
    quit arr
}

ClassMethod Issues() As %Status
{
    quit ..Reply(..OpenIssues())
}

ClassMethod CloseIssue(uid As %String) As %Status
{
    &sql(SELECT ID INTO :id FROM SC_Data.Issue WHERE uid = :uid)
    quit:SQLCODE'=0 ..Fail("no issue "_uid, "404 Not Found")
    set issue = ##class(SC.Data.Issue).%OpenId(id)
    set body = {}
    try { set body = {}.%FromJSON(%request.Content) } catch {}
    set issue.status = "closed", issue.resolutionType = "manual"
    set issue.resolutionNote = $extract($select(body.note'="": body.note, 1: "Handled from Monday Morning dashboard"), 1, 512)
    set issue.resolutionUser = $username
    set issue.closeTime = $zdatetime($ztimestamp, 3, 1, 0)
    set sc = issue.%Save()
    quit:'sc ..Fail($system.Status.GetErrorText(sc), "500 Internal Server Error")
    quit ..Reply({"uid": (uid), "status": "closed"})
}

ClassMethod Body() As %DynamicObject
{
    set body = {}
    try { set body = {}.%FromJSON(%request.Content) } catch {}
    quit body
}

ClassMethod CountLot(lot As %String) As %Status
{
    set r = ##class(MondayMorning.Lots).Count(lot, ..Body().quantity)
    quit:r.error'="" ..Reply(r, $select(r.error["unknown lot": "404 Not Found", 1: "400 Bad Request"))
    quit ..Reply(r)
}

ClassMethod AuditFields() As %Status
{
    quit ..Reply(##class(MondayMorning.Audit).Fields())
}

ClassMethod AuditWatch() As %Status
{
    set b = ..Body()
    set r = ##class(MondayMorning.Audit).Watch(b.table, b.field, %request.GetCgiEnv("HTTP_X_MM_USER"))
    quit:r.error'="" ..Reply(r, "400 Bad Request")
    quit ..Reply(r)
}

ClassMethod AuditUnwatch(table As %String, field As %String) As %Status
{
    set r = ##class(MondayMorning.Audit).Unwatch(table, field)
    quit:r.error'="" ..Reply(r, "404 Not Found")
    quit ..Reply(r)
}

ClassMethod AuditTables() As %Status
{
    quit ..Reply(##class(MondayMorning.Audit).Tables())
}

ClassMethod AuditHistory() As %Status
{
    quit ..Reply(##class(MondayMorning.Audit).History($get(%request.Data("table", 1)), $get(%request.Data("field", 1)), $get(%request.Data("key", 1)), $get(%request.Data("limit", 1)), $get(%request.Data("by", 1))))
}

/// One call for the whole screen.
ClassMethod Dashboard() As %Status
{
    set out = {"asOf": (##class(MondayMorning.Config).AsOf()), "kpis": {}}
    for k = "MMSupplierOnTimeDelivery", "MMExpiringInventoryPct", "MMLateSalesOrders", "MMRevenueByProduct", "MMHumidityOverLimit", "MMLateSupplierShipments" {
        try { do out.kpis.%Set(k, ##class(MondayMorning.KPI).Value(k)) } catch ex { do out.kpis.%Set(k, {"error": (ex.DisplayString())}) }
    }
    try { set out.revenueByProduct = ##class(MondayMorning.KPI).Value("MMRevenueByProduct", "product").values } catch {}
    try { set out.expiringByItem = ##class(MondayMorning.KPI).Value("MMExpiringInventoryPct", "item").values } catch {}
    try { set out.lateOrdersByStore = ##class(MondayMorning.KPI).Value("MMLateSalesOrders", "store").values } catch {}
    set out.suppliers = {}.%FromJSON(##class(MondayMorning.Analytics).SupplierScorecard()).suppliers
    set out.humidity = ##class(MondayMorning.Humidity).Check(0).zones
    set out.issues = ..OpenIssues()
    set out.shelfLife = ..ShelfLife()
    set out.auditFields = ##class(MondayMorning.Audit).Fields()
    quit ..Reply(out)
}

/// Quantity on hand by shelf-life bucket (same rules as the MMLotHealth cube).
ClassMethod ShelfLife() As %DynamicObject
{
    set out = {"Expired": 0, "Expires within 3 weeks": 0, "3 to 6 weeks": 0, "6+ weeks": 0, "No expiry": 0}
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT quantity, expirationDate FROM SC_Data.ProductInventory WHERE siteLocationId = ?", ##class(MondayMorning.Config).#WAREHOUSE)
    while rs.%Next() {
        set b = ##class(MondayMorning.Config).ExpiryBucket(rs.expirationDate)
        do out.%Set(b, out.%Get(b) + rs.quantity)
    }
    quit out
}

}
