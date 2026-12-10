/// Small cached lookups used by the cubes (names instead of ids).
Class MondayMorning.Lookup
{

ClassMethod SupplierName(id As %String) As %String
{
    quit:id="" ""
    if '$data(%MMCache("sup", id), name) {
        set name = id
        &sql(SELECT name INTO :n FROM SC_Data.Supplier WHERE uid = :id)
        set:(SQLCODE=0)&&($get(n)'="") name = n
        set %MMCache("sup", id) = name
    }
    quit name
}

ClassMethod ProductName(id As %String) As %String
{
    quit:id="" ""
    if '$data(%MMCache("prod", id), name) {
        set name = id
        &sql(SELECT name INTO :n FROM SC_Data.Product WHERE uid = :id)
        set:(SQLCODE=0)&&($get(n)'="") name = n
        set %MMCache("prod", id) = name
    }
    quit name
}

ClassMethod ProductCategory(id As %String) As %String
{
    quit:id="" ""
    if '$data(%MMCache("cat", id), cat) {
        set cat = "Other"
        &sql(SELECT productCategory INTO :c FROM SC_Data.Product WHERE uid = :id)
        set:(SQLCODE=0)&&($get(c)'="") cat = c
        set %MMCache("cat", id) = cat
    }
    quit cat
}

ClassMethod ZoneName(id As %String) As %String
{
    quit:id="" "Unassigned"
    &sql(SELECT Name INTO :n FROM MondayMorning_Data.Zone WHERE ZoneId = :id)
    quit $select(SQLCODE=0: n, 1: id)
}

}
