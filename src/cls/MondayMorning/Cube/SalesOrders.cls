/// Task 4 cube: store orders with ship status as of AsOf() (Late = not fully shipped
/// and past the committed ship date).
Class MondayMorning.Cube.SalesOrders Extends %DeepSee.CubeDefinition [ DependsOn = MondayMorning.Config ]
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube name="MMSalesOrders" displayName="Monday Morning: store orders" sourceClass="SC.Data.SalesOrder" countMeasureName="%COUNT" defaultListing="Orders">
  <dimension name="shipStatus" displayName="Ship status" hasAll="false">
    <hierarchy name="H1">
      <level name="status" displayName="Ship status" sourceExpression="##class(MondayMorning.Config).OrderShipStatus(%source.orderStatus,%source.committedShipDate,%source.requestedShipDate)"/>
    </hierarchy>
  </dimension>
  <dimension name="customer" displayName="Store" hasAll="false">
    <hierarchy name="H1">
      <level name="name" displayName="Store" sourceExpression="##class(SC.Core.Util.CubeUtil).getCustomerName(%source.customerId)"/>
    </hierarchy>
  </dimension>
  <measure name="orderValue" displayName="Order value" sourceProperty="orderValue" aggregate="SUM" type="number" scale="2"/>
  <listing name="Orders" fieldList="uid,customerId,orderStatus,committedShipDate,requestedShipDate,orderValue"/>
</cube>
}

}
