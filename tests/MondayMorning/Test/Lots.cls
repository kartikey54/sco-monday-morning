/// Task 2 tests: next-expiring lot rules on the contest snapshot (as of 2026-12-11).
Class MondayMorning.Test.Lots Extends %UnitTest.TestCase
{

Method TestPicksFirstLotWithThreeWeeksLeft()
{
    // Butter Sugar Cookies: five lots expire before 2027-01-01, the 2027-01-11 lot is next
    set r = ##class(MondayMorning.Lots).NextLot("PART003", "2026-12-11")
    do $$$AssertEquals(r.lot.expirationDate, "2027-01-11 14:26:00")
    do $$$AssertEquals(r.skipped.%Size(), 5)
    do $$$AssertEquals(r.shipCutoff, "2027-01-01 00:00:00")
}

Method TestSkipsExpiredLot()
{
    // Gingerbread Cookies: the 2026-11-30 lot is expired, not just "too soon"
    set r = ##class(MondayMorning.Lots).NextLot("PART004", "2026-12-11")
    do $$$AssertEquals(r.skipped.%Get(0).reason, "expired")
    do $$$AssertEquals(r.skipped.%Get(1).reason, "expires within 21 days")
    // a lot expiring exactly on the cutoff day (2027-01-01 11:05) still has 21 days: it ships
    do $$$AssertEquals(r.lot.expirationDate, "2027-01-01 11:05:00")
}

Method TestSkipsEmptyLot()
{
    // Candy Canes: the 2028-08-23 lot has quantity 0 and must never be picked
    set r = ##class(MondayMorning.Lots).NextLot("PART001", "2028-08-01", 0)
    do $$$AssertEquals(r.lot.expirationDate, "2028-10-07 11:52:00")
    do $$$AssertEquals(r.skipped.%Get(r.skipped.%Size() - 1).reason, "no stock")
}

Method TestAcceptsItemName()
{
    set r = ##class(MondayMorning.Lots).NextLot("Butter Sugar Cookies (12 ct)", "2026-12-11")
    do $$$AssertEquals(r.item, "PART003")
}

Method TestNoLotLeft()
{
    // On 2027-01-20 no Butter Sugar Cookies lot has 21 more days
    set r = ##class(MondayMorning.Lots).NextLot("PART003", "2027-01-20")
    do $$$AssertEquals(r.lot, "")
    do $$$AssertTrue(r.message [ "Reorder")
}

Method TestUnknownItemAndBadDate()
{
    do $$$AssertTrue(##class(MondayMorning.Lots).NextLot("NOPE").error [ "unknown item")
    do $$$AssertTrue(##class(MondayMorning.Lots).NextLot("PART003", "11/12/2026").error [ "YYYY-MM-DD")
}

}
