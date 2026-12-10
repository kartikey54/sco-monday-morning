/// Task 2/4 cube: inventory lots in the warehouse with a shelf-life bucket as of
/// MondayMorning.Config.AsOf() and the storage zone (own dataset).
Class MondayMorning.Cube.LotHealth Extends %DeepSee.CubeDefinition [ DependsOn = (MondayMorning.Config, MondayMorning.Lookup) ]
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube name="MMLotHealth" displayName="Monday Morning: lot health" sourceClass="SC.Data.ProductInventory" countMeasureName="%COUNT" defaultListing="Lots">
  <dimension name="expiry" displayName="Shelf life left" hasAll="false">
    <hierarchy name="H1">
      <level name="bucket" displayName="Shelf life" sourceExpression="##class(MondayMorning.Config).ExpiryBucket(%source.expirationDate)"/>
    </hierarchy>
  </dimension>
  <dimension name="product" displayName="Item" hasAll="false">
    <hierarchy name="H1">
      <level name="category" displayName="Category" sourceExpression="##class(MondayMorning.Lookup).ProductCategory(%source.productId)"/>
      <level name="name" displayName="Item" sourceExpression="##class(MondayMorning.Lookup).ProductName(%source.productId)"/>
    </hierarchy>
  </dimension>
  <dimension name="zone" displayName="Storage zone" hasAll="false">
    <hierarchy name="H1">
      <level name="name" displayName="Zone" sourceExpression="##class(MondayMorning.Lookup).ZoneName(%source.locationNumber)"/>
    </hierarchy>
  </dimension>
  <measure name="quantity" displayName="Quantity on hand" sourceProperty="quantity" aggregate="SUM" type="number"/>
  <listing name="Lots" fieldList="uid,lotNumber,productId,quantity,expirationDate,locationNumber"/>
</cube>
}

}
