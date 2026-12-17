/// A field Sam chose to audit (Ideas Portal DPI-I-978, field-level audit trail).
/// One row per table column. MondayMorning.Audit turns the list into triggers on the table's class.
Class MondayMorning.Data.AuditWatch Extends %Persistent
{

/// Class that owns the table, e.g. SC.Data.ProductInventory
Property ClassName As %String(MAXLEN = 200) [ Required ];

/// SQL table, e.g. SC_Data.ProductInventory
Property TableName As %String(MAXLEN = 200) [ Required ];

/// SQL column, e.g. quantity
Property FieldName As %String(MAXLEN = 200) [ Required ];

/// Column that names the record in the history (lotNumber, uid); empty = row ID
Property KeyField As %String(MAXLEN = 200);

Property AddedAt As %TimeStamp [ InitialExpression = {$zdatetime($ztimestamp, 3, 1, 0)} ];

Property AddedBy As %String(MAXLEN = 100);

Index FieldIdx On (ClassName, FieldName) [ Unique ];

}
