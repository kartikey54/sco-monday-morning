/// Field-level audit trail (Ideas Portal DPI-I-978): who changed which field, from what, to what.
/// Each test names its own actor, so it can find and delete exactly the history it wrote.
Class MondayMorning.Test.Audit Extends %UnitTest.TestCase
{

Method OnAfterOneTest(testname As %String) As %Status
{
    do ##class(MondayMorning.Audit).SetActor()
    &sql(DELETE FROM MondayMorning_Data.AuditChange WHERE ChangedBy %STARTSWITH 'unit-test')
    quit $$$OK
}

/// A lot of Butter Sugar Cookies (uid, lot number, quantity)
Method AnyLot(Output uid, Output lotNumber, Output qty)
{
    &sql(SELECT TOP 1 uid, lotNumber, quantity INTO :uid, :lotNumber, :qty FROM SC_Data.ProductInventory WHERE productId = 'PART003' AND quantity > 0 ORDER BY uid)
}

Method TestDefaultsInstalled()
{
    set fields = ##class(MondayMorning.Audit).Fields()
    set names = ""
    set iter = fields.%GetIterator()
    while iter.%GetNext(, .f) { set names = names_","_f.table_"."_f.field_$select(f.triggers'="": "+", 1: "") }
    do $$$AssertTrue(names [ ",SC_Data.ProductInventory.quantity+", "stock quantity is audited and its triggers are compiled")
    do $$$AssertTrue(names [ ",SC_Data.Issue.status+", "issue status is audited")
    do $$$AssertEquals(##class(MondayMorning.Audit).TriggersOn("SC.Data.ProductInventory"), "MMAuditInsert,MMAuditUpdate,MMAuditDelete")
}

Method TestSqlUpdateIsRecorded()
{
    do ..AnyLot(.uid, .lot, .qty)
    do ##class(MondayMorning.Audit).SetActor("unit-test Sam", "cycle count")
    set r = ##class(%SQL.Statement).%ExecDirect(, "UPDATE SC_Data.ProductInventory SET quantity = ? WHERE uid = ?", qty + 7, uid)
    do $$$AssertEquals(r.%SQLCODE, 0)
    set h = ##class(MondayMorning.Audit).History("SC_Data.ProductInventory", "quantity", lot, 5)
    do $$$AssertTrue(h.%Size() >= 1, "the change is in the history")
    set c = h.%Get(0)
    do $$$AssertEquals(c.changedBy, "unit-test Sam")
    do $$$AssertEquals(c.irisUser, $username)
    do $$$AssertEquals(+c.old, +qty)
    do $$$AssertEquals(+c.new, qty + 7)
    do $$$AssertEquals(c.action, "UPDATE")
    do $$$AssertEquals(c.key, lot, "the history names the lot, not a row id")
    do $$$AssertEquals(c.reason, "cycle count")
    // put it back
    do ##class(%SQL.Statement).%ExecDirect(, "UPDATE SC_Data.ProductInventory SET quantity = ? WHERE uid = ?", qty, uid)
}

Method TestUnchangedFieldIsNotRecorded()
{
    do ..AnyLot(.uid, .lot, .qty)
    do ##class(MondayMorning.Audit).SetActor("unit-test same")
    do ##class(%SQL.Statement).%ExecDirect(, "UPDATE SC_Data.ProductInventory SET quantity = ? WHERE uid = ?", qty, uid)
    do $$$AssertEquals(##class(MondayMorning.Audit).History(, , , , "unit-test same").%Size(), 0, "same value, no history row")
}

Method TestObjectSaveIsRecorded()
{
    // an SCO issue closed through the object API (like the dashboard's Done button)
    &sql(SELECT TOP 1 ID, uid, status INTO :id, :uid, :status FROM SC_Data.Issue WHERE source = 'MondayMorning' ORDER BY uid)
    do $$$AssertEquals(SQLCODE, 0, "there is a Monday Morning issue")
    do ##class(MondayMorning.Audit).SetActor("unit-test object")
    set issue = ##class(SC.Data.Issue).%OpenId(id)
    set issue.status = $select(status="closed": "open", 1: "closed")
    do $$$AssertStatusOK(issue.%Save())
    set h = ##class(MondayMorning.Audit).History("SC_Data.Issue", "status", uid, 1)
    do $$$AssertEquals(h.%Get(0).changedBy, "unit-test object")
    do $$$AssertEquals(h.%Get(0).old, status)
    set issue.status = status
    do issue.%Save()
}

Method TestCountCorrection()
{
    do ..AnyLot(.uid, .lot, .qty)
    do ##class(MondayMorning.Audit).SetActor("unit-test count")
    set r = ##class(MondayMorning.Lots).Count(lot, qty - 1)
    do $$$AssertEquals(r.after, qty - 1)
    do $$$AssertEquals(##class(MondayMorning.Audit).History(, "quantity", lot, 1, "unit-test count").%Get(0).new, qty - 1)
    do $$$AssertTrue(##class(MondayMorning.Lots).Count(lot, "-3").error [ "whole number")
    do $$$AssertTrue(##class(MondayMorning.Lots).Count("NO-SUCH-LOT", 1).error [ "unknown lot")
    do ##class(MondayMorning.Lots).Count(lot, qty)
}

Method TestWatchAndUnwatchAField()
{
    set audit = "MondayMorning.Audit"
    do ..AnyLot(.uid, .lot, .qty)
    &sql(SELECT storageDate INTO :was FROM SC_Data.ProductInventory WHERE uid = :uid)
    // not audited yet: no history
    do $classmethod(audit, "Unwatch", "SC_Data.ProductInventory", "storageDate")
    do $classmethod(audit, "SetActor", "unit-test watch")
    do ##class(%SQL.Statement).%ExecDirect(, "UPDATE SC_Data.ProductInventory SET storageDate = ? WHERE uid = ?", "2026-12-01 08:00:00", uid)
    do $$$AssertEquals($classmethod(audit, "History", , "storageDate", lot, , "unit-test watch").%Size(), 0)
    // Sam starts watching it
    set w = $classmethod(audit, "Watch", "SC_Data.ProductInventory", "STORAGEDATE", "unit-test")
    do $$$AssertEquals(w.error, "")
    do $$$AssertEquals(w.field, "storageDate", "column name is matched case-insensitively")
    do ##class(%SQL.Statement).%ExecDirect(, "UPDATE SC_Data.ProductInventory SET storageDate = ? WHERE uid = ?", "2026-12-02 08:00:00", uid)
    set h = $classmethod(audit, "History", , "storageDate", lot, , "unit-test watch")
    do $$$AssertEquals(h.%Size(), 1)
    do $$$AssertEquals(h.%Get(0).new, "2026-12-02 08:00:00")
    // and stops: the old history stays, new changes are not recorded
    do $$$AssertTrue($classmethod(audit, "Unwatch", "SC_Data.ProductInventory", "storageDate").removed)
    if was = "" { do ##class(%SQL.Statement).%ExecDirect(, "UPDATE SC_Data.ProductInventory SET storageDate = NULL WHERE uid = ?", uid) }
    else { do ##class(%SQL.Statement).%ExecDirect(, "UPDATE SC_Data.ProductInventory SET storageDate = ? WHERE uid = ?", was, uid) }
    do $$$AssertEquals($classmethod(audit, "History", , "storageDate", lot, , "unit-test watch").%Size(), 1)
    // the other audited fields of the table still work
    do $$$AssertEquals($classmethod(audit, "TriggersOn", "SC.Data.ProductInventory"), "MMAuditInsert,MMAuditUpdate,MMAuditDelete")
}

Method TestRejectsUnknownTablesAndColumns()
{
    do $$$AssertTrue(##class(MondayMorning.Audit).Watch("Security.Users", "Password").error [ "not an auditable")
    do $$$AssertTrue(##class(MondayMorning.Audit).Watch("SC_Data.ProductInventory", "nope").error [ "no auditable column")
    set t = ##class(MondayMorning.Audit).TableInfo("SC_Data.ProductInventory")
    do $$$AssertEquals(t.key, "lotNumber")
    do $$$AssertTrue(t.columns.%Size() > 5)
}

}
