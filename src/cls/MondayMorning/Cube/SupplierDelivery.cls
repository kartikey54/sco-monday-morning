/// Task 1 cube: every supply shipment, with on-time status against the supplier's
/// committed arrival (8 h grace, as in SCO's own SupplyShipmentCube).
/// Backs the Business KPI MMSupplierOnTimeDelivery.
Class MondayMorning.Cube.SupplierDelivery Extends %DeepSee.CubeDefinition [ DependsOn = (MondayMorning.Config, MondayMorning.Lookup) ]
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube name="MMSupplierDelivery" displayName="Monday Morning: supplier deliveries" sourceClass="SC.Data.SupplyShipment" countMeasureName="%COUNT" defaultListing="Shipments">
  <dimension name="supplier" displayName="Supplier" hasAll="false">
    <hierarchy name="H1">
      <level name="name" displayName="Supplier" sourceExpression="##class(MondayMorning.Lookup).SupplierName(%source.supplierId)"/>
    </hierarchy>
  </dimension>
  <dimension name="delivery" displayName="Delivery vs committed" hasAll="false">
    <hierarchy name="H1">
      <level name="status" displayName="Delivery status" sourceExpression="##class(MondayMorning.Config).DeliveryStatus(%source.committedTimeOfArrival,%source.actualTimeOfArrival)"/>
    </hierarchy>
  </dimension>
  <dimension name="delivered" displayName="Delivered" hasAll="false">
    <hierarchy name="H1">
      <level name="flag" displayName="Delivered" sourceExpression="$select(%source.actualTimeOfArrival'=&quot;&quot;:&quot;Yes&quot;,1:&quot;No&quot;)"/>
    </hierarchy>
  </dimension>
  <dimension name="arrivalWeek" displayName="Committed arrival" type="time" sourceProperty="committedTimeOfArrival" hasAll="false">
    <hierarchy name="H1">
      <level name="month" timeFunction="MonthYear"/>
      <level name="week" timeFunction="WeekYear"/>
      <level name="day" timeFunction="DayMonthYear"/>
    </hierarchy>
  </dimension>
  <measure name="daysLate" displayName="Days late" sourceExpression="##class(MondayMorning.Config).DaysLate(%source.committedTimeOfArrival,%source.actualTimeOfArrival)" aggregate="AVG" type="number" scale="1"/>
  <measure name="onTime" displayName="On time (1/0)" sourceExpression="$case(##class(MondayMorning.Config).DeliveryStatus(%source.committedTimeOfArrival,%source.actualTimeOfArrival),&quot;OnTime&quot;:1,&quot;Late&quot;:0,:&quot;&quot;)" aggregate="AVG" type="number" scale="3"/>
  <listing name="Shipments" fieldList="uid,supplierId,status,actualShipDate,committedTimeOfArrival,actualTimeOfArrival"/>
</cube>
}

}
