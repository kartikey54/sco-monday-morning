/// Task 3 tests: zone limits, issue creation and idempotency (no network needed).
Class MondayMorning.Test.Humidity Extends %UnitTest.TestCase
{

Method TestOverLimitFlag()
{
    do $$$AssertTrue(##class(MondayMorning.Data.ZoneReading).IsOver("Z-DOCK", 72.1))
    do $$$AssertNotTrue(##class(MondayMorning.Data.ZoneReading).IsOver("Z-DOCK", 72))
}

Method TestStormRaisesIssuesForDraftyZonesOnly()
{
    set r = ##class(MondayMorning.Humidity).Check(0)
    set zones = ""
    set iter = r.issues.%GetIterator()
    while iter.%GetNext(, .i) { set:i.description["sensor log" zones = zones_","_$piece(i.uid, "-", 3, 4) }
    // the Dec 9-11 storm in the sensor log pushes the dock and aisle A over their limits
    do $$$AssertTrue(zones [ "Z-DOCK")
    do $$$AssertTrue(zones [ "Z-A")
    // the sealed chocolate bay stays dry
    do $$$AssertNotTrue(zones [ "Z-C")
}

Method TestIssueIsIdempotentAndShort()
{
    do ##class(MondayMorning.Humidity).Check(0)
    &sql(SELECT COUNT(*) INTO :n1 FROM SC_Data.Issue WHERE source = 'MondayMorning')
    do ##class(MondayMorning.Humidity).Check(0)
    &sql(SELECT COUNT(*) INTO :n2 FROM SC_Data.Issue WHERE source = 'MondayMorning')
    do $$$AssertEquals(n1, n2, "re-running the check does not duplicate issues")
    &sql(SELECT MAX(LENGTH(description)) INTO :maxlen FROM SC_Data.Issue WHERE source = 'MondayMorning')
    do $$$AssertTrue(maxlen <= 128, "descriptions fit SCO's 128 character limit")
}

Method TestIssueListsLotsAtRisk()
{
    set uid = "MM-HUM-Z-DOCK-"_$translate(##class(MondayMorning.Config).AsOf(), "-")_"-S"
    &sql(SELECT impactedObjectType, impactedObjectId INTO :t, :id FROM SC_Data.Issue WHERE uid = :uid)
    do $$$AssertEquals(SQLCODE, 0, "dock issue exists")
    do $$$AssertEquals(t, "ProductInventory")
    &sql(SELECT locationNumber INTO :zone FROM SC_Data.ProductInventory WHERE uid = :id)
    do $$$AssertEquals(zone, "Z-DOCK", "the impacted lot is stored in the dock")
}

}
