/// Hourly outdoor weather for the warehouse location, ingested from Open-Meteo
/// (free, no key) by MondayMorning.Interop.WeatherService or the REST call POST /humidity/check.
Class MondayMorning.Data.WeatherObservation Extends %Persistent
{

Property LocationId As %String [ Required ];

Property ObservedAt As %TimeStamp [ Required ];

Property RelativeHumidityPct As %Numeric(SCALE = 1);

Property TemperatureC As %Numeric(SCALE = 1);

Property PrecipitationMm As %Numeric(SCALE = 2);

/// forecast or fixture (offline fallback)
Property Kind As %String;

Property IngestedAt As %TimeStamp [ InitialExpression = {$zdatetime($ztimestamp,3)} ];

Index LocTimeIdx On (LocationId, ObservedAt) [ Unique ];

}
