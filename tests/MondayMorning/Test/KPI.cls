/// Task 1 and 4 tests: the Business KPIs are registered with SCO and evaluate to the
/// numbers an independent count of the source rows gives.
Class MondayMorning.Test.KPI Extends %UnitTest.TestCase
{

Method TestDefinitionsRegistered()
{
    for name = "MMSupplierOnTimeDelivery", "MMLateSupplierShipments", "MMExpiringInventoryPct", "MMLateSalesOrders", "MMRevenueByProduct", "MMHumidityOverLimit" {
        do $$$AssertTrue(##class(MondayMorning.Setup.KPIs).Exists(name), name_" is registered")
    }
}

Method TestOnTimeMatchesSql()
{
    // independent count: delivered within 8 h of the committed arrival
    &sql(SELECT COUNT(*) INTO :delivered FROM SC_Data.SupplyShipment WHERE actualTimeOfArrival IS NOT NULL)
    &sql(SELECT COUNT(*) INTO :ontime FROM SC_Data.SupplyShipment WHERE actualTimeOfArrival IS NOT NULL AND DATEDIFF('mi', committedTimeOfArrival, actualTimeOfArrival) <= 480)
    set k = ##class(MondayMorning.KPI).Value("MMSupplierOnTimeDelivery")
    do $$$AssertEquals(k.base, delivered)
    do $$$AssertEquals(k.raw, ontime)
    do $$$AssertEquals(k.value, $normalize(ontime / delivered * 100, 1))
}

Method TestOnTimeBySupplierAddsUp()
{
    set k = ##class(MondayMorning.KPI).Value("MMSupplierOnTimeDelivery", "supplier")
    do $$$AssertEquals(k.values.%Size(), 6)
    set raw = 0, base = 0
    for i = 0:1:k.values.%Size()-1 { set raw = raw + k.values.%Get(i).raw, base = base + k.values.%Get(i).base }
    do $$$AssertEquals(raw, k.raw)
    do $$$AssertEquals(base, k.base)
}

Method TestRevenueMatchesSql()
{
    &sql(SELECT SUM(value) INTO :total FROM SC_Data.SalesOrderLine)
    do $$$AssertEquals(##class(MondayMorning.KPI).Value("MMRevenueByProduct").value, $normalize(total, 2))
}

Method TestLateOrdersAsOfSnapshot()
{
    // open or partly shipped, and the committed ship date is before 2026-12-11
    &sql(SELECT COUNT(*) INTO :late FROM SC_Data.SalesOrder WHERE orderStatus IN ('Open','PartialShip') AND committedShipDate < '2026-12-11')
    do $$$AssertEquals(##class(MondayMorning.KPI).Value("MMLateSalesOrders").value, late)
}

Method TestScorecardAgreesWithKpi()
{
    set s = {}.%FromJSON(##class(MondayMorning.Analytics).SupplierScorecard("2026-12-11"))
    set k = ##class(MondayMorning.KPI).Value("MMSupplierOnTimeDelivery", "supplier")
    set iter = s.suppliers.%GetIterator()
    while iter.%GetNext(, .sup) {
        for i = 0:1:k.values.%Size()-1 {
            if k.values.%Get(i).label = sup.supplier { do $$$AssertEquals(sup.onTime, k.values.%Get(i).raw, sup.supplier) }
        }
    }
}

}
