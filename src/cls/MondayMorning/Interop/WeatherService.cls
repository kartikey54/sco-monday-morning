/// Data integration for Task 3: an interoperability business service in the SCO
/// production that polls the weather source (Open-Meteo, hourly by default), models
/// each warehouse zone's humidity and opens SCO issues when a zone is too damp.
Class MondayMorning.Interop.WeatherService Extends Ens.BusinessService
{

Parameter ADAPTER = "Ens.InboundAdapter";

/// Warehouse location id in SC_Data.Location.
Property LocationId As %String [ InitialExpression = "LOC-WARE-001" ];

Parameter SETTINGS = "LocationId:Basic";

Method OnProcessInput(pInput As %RegisteredObject, Output pOutput As %RegisteredObject) As %Status
{
    set result = ##class(MondayMorning.Humidity).Check(1)
    $$$LOGINFO("Weather check: "_result.weather.%ToJSON()_"; issues raised/updated: "_result.issues.%Size())
    quit $$$OK
}

}
