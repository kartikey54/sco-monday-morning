/// A storage zone inside the CrunchCo warehouse (own dataset: data/crunchco-extra/warehouseZones.csv).
/// DraftFactor says how much outside air reaches the zone (0 sealed, 1 open dock).
Class MondayMorning.Data.Zone Extends %Persistent
{

Property ZoneId As %String [ Required ];

Property LocationId As %String;

Property Name As %String(MAXLEN = 200);

Property DraftFactor As %Numeric(SCALE = 2);

/// Indoor relative humidity (%) above which soft goods in this zone are at risk.
Property RhAlertPct As %Numeric(SCALE = 1);

/// Pipe-separated product categories usually stored here.
Property TypicalCategories As %String(MAXLEN = 500);

Index ZoneIdIdx On ZoneId [ Unique ];

}
