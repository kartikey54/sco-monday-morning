/// One change to one audited field: who, when, old value, new value, and through what.
/// Written by the triggers that MondayMorning.Audit generates (SQL and object saves alike).
Class MondayMorning.Data.AuditChange Extends %Persistent
{

/// UTC
Property ChangedAt As %TimeStamp [ Required ];

/// The person: the name sent by the dashboard (X-MM-User header), else the IRIS user
Property ChangedBy As %String(MAXLEN = 100);

/// The IRIS account that ran the change ($USERNAME)
Property IrisUser As %String(MAXLEN = 100);

Property ClassName As %String(MAXLEN = 200);

Property TableName As %String(MAXLEN = 200);

Property RowId As %String(MAXLEN = 100);

/// Business key of the record (lot number, issue uid)
Property RowKey As %String(MAXLEN = 200);

Property FieldName As %String(MAXLEN = 200);

/// INSERT, UPDATE or DELETE
Property Action As %String(VALUELIST = ",INSERT,UPDATE,DELETE");

Property OldValue As %String(MAXLEN = 2000);

Property NewValue As %String(MAXLEN = 2000);

/// REST call, production item or process that made the change
Property Via As %String(MAXLEN = 300);

/// Optional reason (X-MM-Reason header), e.g. "cycle count"
Property Reason As %String(MAXLEN = 300);

Index TableFieldIdx On (TableName, FieldName);

Index RowKeyIdx On RowKey;

Index ChangedAtIdx On ChangedAt;

}
