/// Task 4 cube: revenue by basket (sales order lines).
Class MondayMorning.Cube.Revenue Extends %DeepSee.CubeDefinition [ DependsOn = MondayMorning.Lookup ]
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube name="MMRevenue" displayName="Monday Morning: revenue by product" sourceClass="SC.Data.SalesOrderLine" countMeasureName="%COUNT">
  <dimension name="product" displayName="Product" hasAll="false">
    <hierarchy name="H1">
      <level name="name" displayName="Product" sourceExpression="##class(MondayMorning.Lookup).ProductName(%source.productId)"/>
    </hierarchy>
  </dimension>
  <measure name="revenue" displayName="Revenue" sourceProperty="value" aggregate="SUM" type="number" scale="2"/>
  <measure name="units" displayName="Units" sourceProperty="quantity" aggregate="SUM" type="number"/>
</cube>
}

}
