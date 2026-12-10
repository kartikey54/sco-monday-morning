/// Task 3 cube: hourly humidity per warehouse zone (sensor log + weather model).
Class MondayMorning.Cube.ZoneHumidity Extends %DeepSee.CubeDefinition [ DependsOn = (MondayMorning.Data.ZoneReading, MondayMorning.Lookup) ]
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube name="MMZoneHumidity" displayName="Monday Morning: zone humidity" sourceClass="MondayMorning.Data.ZoneReading" countMeasureName="%COUNT">
  <dimension name="zone" displayName="Zone" hasAll="false">
    <hierarchy name="H1">
      <level name="name" displayName="Zone" sourceExpression="##class(MondayMorning.Lookup).ZoneName(%source.ZoneId)"/>
    </hierarchy>
  </dimension>
  <dimension name="overLimit" displayName="Over limit" hasAll="false">
    <hierarchy name="H1">
      <level name="flag" displayName="Over limit" sourceExpression="$select(%source.OverLimit:&quot;Yes&quot;,1:&quot;No&quot;)"/>
    </hierarchy>
  </dimension>
  <dimension name="source" displayName="Source" hasAll="false">
    <hierarchy name="H1">
      <level name="name" sourceProperty="Source"/>
    </hierarchy>
  </dimension>
  <dimension name="readingTime" displayName="Reading time" type="time" sourceProperty="ReadingTime" hasAll="false">
    <hierarchy name="H1">
      <level name="day" timeFunction="DayMonthYear"/>
    </hierarchy>
  </dimension>
  <measure name="indoorRh" displayName="Indoor RH %" sourceProperty="IndoorRhPct" aggregate="AVG" type="number" scale="1"/>
  <measure name="maxIndoorRh" displayName="Max indoor RH %" sourceProperty="IndoorRhPct" aggregate="MAX" type="number" scale="1"/>
</cube>
}

}
