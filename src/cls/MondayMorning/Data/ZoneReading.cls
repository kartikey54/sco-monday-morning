/// One humidity reading for a warehouse zone.
/// Source = sensor-log (own dataset), weather-model (derived from the live weather feed).
Class MondayMorning.Data.ZoneReading Extends %Persistent
{

Property ZoneId As %String [ Required ];

Property ReadingTime As %TimeStamp [ Required ];

Property IndoorRhPct As %Numeric(SCALE = 1);

Property OutdoorRhPct As %Numeric(SCALE = 1);

Property TempC As %Numeric(SCALE = 1);

Property Source As %String;

/// Calculated: 1 when the indoor humidity is above the zone's alert limit.
Property OverLimit As %Boolean [ Calculated, SqlComputeCode = {set {*}=##class(MondayMorning.Data.ZoneReading).IsOver({ZoneId},{IndoorRhPct})}, SqlComputed ];

Index ZoneTimeIdx On (ZoneId, ReadingTime);

Index TimeIdx On ReadingTime;

ClassMethod IsOver(zoneId As %String, rh As %Numeric) As %Boolean
{
    set limit = ""
    &sql(SELECT RhAlertPct INTO :limit FROM MondayMorning_Data.Zone WHERE ZoneId = :zoneId)
    quit:(SQLCODE'=0)||(limit="")||(rh="") 0
    quit (rh > limit)
}

}
