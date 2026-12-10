/// Settings for Monday Morning. The contest snapshot is "as of Friday 2026-12-11",
/// so every "today" calculation uses AsOf() (default 2026-12-11), not the server clock.
/// Change it with: do ##class(MondayMorning.Config).SetAsOf("2026-12-14")
Class MondayMorning.Config
{

Parameter DEFAULTASOF = "2026-12-11";

Parameter WAREHOUSE = "LOC-WARE-001";

/// Days of shelf life a lot needs left to be packed and shipped (contest: 3 weeks).
Parameter MINSHIPDAYS = 21;

/// Grace before a delivery counts as late (same 8 hour window SCO's own cubes use).
Parameter LATEGRACEHOURS = 8;

/// As-of date in ODBC format (YYYY-MM-DD).
ClassMethod AsOf() As %String
{
    quit $get(^MondayMorning("asOf"), ..#DEFAULTASOF)
}

/// As-of date in $horolog days.
ClassMethod AsOfH() As %Integer
{
    quit $zdateh(..AsOf(), 3)
}

ClassMethod SetAsOf(date As %String) As %Status
{
    set h = $zdateh(date, 3, , , , , , , "")
    quit:h="" $$$ERROR($$$GeneralError, "bad date "_date)
    set ^MondayMorning("asOf") = $zdate(h, 3)
    quit $$$OK
}

/// Hours between two ODBC timestamps (b - a); "" if either is empty.
ClassMethod HoursBetween(a As %String, b As %String) As %Numeric [ SqlProc ]
{
    quit:(a="")||(b="") ""
    quit $system.SQL.Functions.DATEDIFF("mi", a, b) / 60
}

/// Delivery status of a supply shipment against its committed arrival.
/// OnTime / Late / InTransit / NoCommitment.
ClassMethod DeliveryStatus(committed As %String, actual As %String) As %String
{
    quit:actual="" "InTransit"
    quit:committed="" "NoCommitment"
    quit $select(..HoursBetween(committed, actual) > ..#LATEGRACEHOURS: "Late", 1: "OnTime")
}

/// Days late (0 when on time or early, "" when not delivered).
ClassMethod DaysLate(committed As %String, actual As %String) As %Numeric
{
    quit:(actual="")||(committed="") ""
    set h = ..HoursBetween(committed, actual)
    quit $select(h > ..#LATEGRACEHOURS: $normalize(h / 24, 1), 1: 0)
}

/// Shelf-life bucket of an inventory lot as of AsOf():
/// Expired / Ships too late (<21d) / 21-45 days / 45+ days / No expiry
ClassMethod ExpiryBucket(expiration As %String) As %String
{
    quit:expiration="" "No expiry"
    set days = $zdateh($piece(expiration, " "), 3) - ..AsOfH()
    quit $select(days < 0: "Expired", days < ..#MINSHIPDAYS: "Expires within 3 weeks", days < 45: "3 to 6 weeks", 1: "6+ weeks")
}

/// Ship status of a sales order as of AsOf(): Late / Due / OnTrack / Shipped
ClassMethod OrderShipStatus(status As %String, committedShip As %String, requestedShip As %String) As %String
{
    quit:$case(status, "Closed":1, "FullShip":1, :0) "Shipped"
    set due = $select(committedShip'="": committedShip, 1: requestedShip)
    quit:due="" "OnTrack"
    set days = $zdateh($piece(due, " "), 3) - ..AsOfH()
    quit $select(days < 0: "Late", days <= 3: "Due this week", 1: "On track")
}

}
