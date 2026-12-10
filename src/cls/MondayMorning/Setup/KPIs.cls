/// Registers the Monday Morning Business KPIs with SCO's KPI service
/// (the same definitions POST /api/SC/scbi/v1/kpi/definitions accepts).
/// Values are then available from GET /api/SC/scbi/v1/kpi/values/{name}.
Class MondayMorning.Setup.KPIs
{

XData Definitions [ MimeType = application/json ]
{
[
  {
    "name": "MMSupplierOnTimeDelivery",
    "label": "Supplier on-time delivery",
    "description": "Share of delivered supply shipments that arrived by the committed time (8 h grace)",
    "type": "Supplier performance",
    "baseObject": "SupplyShipment",
    "status": "active",
    "watchingThreshold": 80,
    "warningThreshold": 65,
    "deepseeKpiSpec": {
      "cube": "MMSupplierDelivery",
      "kpiMeasure": "%COUNT",
      "valueType": "percentage",
      "baseConditions": ["[delivered].[H1].[flag].&[Yes]"],
      "kpiConditions": ["[delivery].[H1].[status].&[OnTime]"],
      "kpiDimensions": [{"name": "supplier", "label": "Supplier", "cubeDimension": "[supplier].[H1].[name]"}]
    }
  },
  {
    "name": "MMLateSupplierShipments",
    "label": "Late supplier shipments",
    "description": "Delivered supply shipments that arrived after the committed time",
    "type": "Supplier performance",
    "baseObject": "SupplyShipment",
    "status": "active",
    "deepseeKpiSpec": {
      "cube": "MMSupplierDelivery",
      "kpiMeasure": "%COUNT",
      "valueType": "raw",
      "kpiConditions": ["[delivery].[H1].[status].&[Late]"],
      "kpiDimensions": [{"name": "supplier", "label": "Supplier", "cubeDimension": "[supplier].[H1].[name]"}]
    }
  },
  {
    "name": "MMExpiringInventoryPct",
    "label": "% inventory expiring within 3 weeks",
    "description": "Share of on-hand quantity whose lot expires before it can be packed and shipped",
    "type": "Inventory",
    "baseObject": "ProductInventory",
    "status": "active",
    "watchingThreshold": 20,
    "warningThreshold": 35,
    "deepseeKpiSpec": {
      "cube": "MMLotHealth",
      "kpiMeasure": "quantity",
      "valueType": "percentage",
      "baseConditions": [],
      "kpiConditions": ["[expiry].[H1].[bucket].&[Expires within 3 weeks]"],
      "kpiDimensions": [
        {"name": "item", "label": "Item", "cubeDimension": "[product].[H1].[name]"},
        {"name": "zone", "label": "Zone", "cubeDimension": "[zone].[H1].[name]"}
      ]
    }
  },
  {
    "name": "MMLateSalesOrders",
    "label": "Late store orders",
    "description": "Store orders not fully shipped and past their committed ship date",
    "type": "Customer service",
    "baseObject": "SalesOrder",
    "status": "active",
    "watchingThreshold": 25,
    "warningThreshold": 75,
    "deepseeKpiSpec": {
      "cube": "MMSalesOrders",
      "kpiMeasure": "%COUNT",
      "valueType": "raw",
      "kpiConditions": ["[shipStatus].[H1].[status].&[Late]"],
      "kpiDimensions": [{"name": "store", "label": "Store", "cubeDimension": "[customer].[H1].[name]"}]
    }
  },
  {
    "name": "MMRevenueByProduct",
    "label": "Revenue by basket",
    "description": "Ordered revenue by product, all store orders in the snapshot",
    "type": "Sales",
    "baseObject": "SalesOrderLine",
    "status": "active",
    "deepseeKpiSpec": {
      "cube": "MMRevenue",
      "kpiMeasure": "revenue",
      "valueType": "raw",
      "kpiConditions": [],
      "kpiDimensions": [{"name": "product", "label": "Product", "cubeDimension": "[product].[H1].[name]"}]
    }
  },
  {
    "name": "MMHumidityOverLimit",
    "label": "Zone-hours over humidity limit",
    "description": "Share of zone humidity readings above the zone's limit",
    "type": "Warehouse conditions",
    "baseObject": "ZoneReading",
    "status": "active",
    "watchingThreshold": 5,
    "warningThreshold": 15,
    "deepseeKpiSpec": {
      "cube": "MMZoneHumidity",
      "kpiMeasure": "%COUNT",
      "valueType": "percentage",
      "baseConditions": [],
      "kpiConditions": ["[overLimit].[H1].[flag].&[Yes]"],
      "kpiDimensions": [{"name": "zone", "label": "Zone", "cubeDimension": "[zone].[H1].[name]"}]
    }
  }
]
}

/// Create or replace every definition. Returns a JSON summary.
ClassMethod Install() As %DynamicArray
{
    set out = []
    set defs = ##class(%DynamicArray).%FromJSON(##class(%Dictionary.CompiledXData).%OpenId($classname()_"||Definitions").Data)
    set impl = ##class(SC.Core.API.KPI.KpiApiImpl).%New()
    set iter = defs.%GetIterator()
    while iter.%GetNext(.i, .def) {
        set r = {"name": (def.name)}
        try {
            if ..Exists(def.name) {
                set res = impl.UpdateKpiDefinition(def.name, def)
                set r.action = "updated"
            } else {
                set res = impl.CreateKpiDefinition(def)
                set r.action = "created"
            }
            set r.ok = ..Exists(def.name)
        } catch ex {
            set r.ok = 0, r.error = ex.DisplayString()
        }
        do out.%Push(r)
    }
    quit out
}

ClassMethod Exists(name As %String) As %Boolean
{
    &sql(SELECT ID INTO :id FROM SC_Core_Analytics_KPI.KpiDefinition WHERE name = :name)
    quit SQLCODE = 0
}

}
