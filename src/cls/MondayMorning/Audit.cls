/// Field-level audit trail for SCO tables.
/// Implements InterSystems Ideas Portal DPI-I-978 "Audit Trail History at the Field Level":
/// "a UI built around being able to Audit particular fields to see who updated the field
/// over time and what changed instead of having to run SQL Queries".
///
/// How it works:
/// 1. Sam picks the fields to audit (MondayMorning_Data.AuditWatch), in the dashboard or with Watch().
/// 2. Apply() writes three triggers (insert, update, delete) on the table's class, e.g. SC.Data.ProductInventory.
///    They are "row/object" triggers, so they fire for SQL statements and for object saves alike.
/// 3. Each trigger calls Record() for every watched field that changed: one MondayMorning_Data.AuditChange
///    row with when, who, old value, new value and through what (REST call, production item, process).
/// 4. History() and the dashboard's "Who changed what" card show it without writing SQL.
Class MondayMorning.Audit
{

/// Only SCO data model tables can be audited (classes SC.Data.*, the SCO extension layer).
Parameter SCHEMA = "SC_Data";

Parameter TRIGGERPREFIX = "MMAudit";

/// Audited out of the box: stock counts and lot moves, and the life of an SCO issue.
Parameter DEFAULTS = "SC_Data.ProductInventory:quantity,SC_Data.ProductInventory:quantityReserved,SC_Data.ProductInventory:locationNumber,SC_Data.ProductInventory:status,SC_Data.Issue:status,SC_Data.Issue:severity,SC_Data.Issue:urgency";

/// Called by the installer: watch the default fields and write the triggers. Idempotent.
ClassMethod Install() As %DynamicObject
{
    set out = {"watched": [], "errors": []}
    for i = 1:1:$length(..#DEFAULTS, ",") {
        set pair = $piece(..#DEFAULTS, ",", i)
        set r = ..Watch($piece(pair, ":"), $piece(pair, ":", 2), "installer", 0)
        if r.error '= "" { do out.errors.%Push(r.error) } else { do out.watched.%Push(r.table_"."_r.field) }
    }
    set classes = ""
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT DISTINCT %EXACT(ClassName) AS ClassName FROM MondayMorning_Data.AuditWatch")
    while rs.%Next() {
        set sc = ..Apply(rs.ClassName)
        do:'sc out.errors.%Push(rs.ClassName_": "_$system.Status.GetErrorText(sc))
    }
    quit out
}

/// Start auditing one column. table = SC_Data.ProductInventory, field = quantity.
/// Returns {table, field, class, key, added} or {error}.
ClassMethod Watch(table As %String, field As %String, by As %String = "", apply As %Boolean = 1) As %DynamicObject
{
    set t = ..TableInfo(table)
    quit:t.error'="" t
    set col = ""
    set iter = t.columns.%GetIterator()
    while iter.%GetNext(, .c) { set:$zconvert(c.name, "L")=$zconvert(field, "L") col = c.name }
    quit:col="" {"error": ("no auditable column "_field_" in "_t.table)}
    set out = {"table": (t.table), "field": (col), "class": (t.class), "key": (t.key)}
    do out.%Set("added", 0, "boolean")
    quit:##class(MondayMorning.Data.AuditWatch).FieldIdxExists(t.class, col) out
    set w = ##class(MondayMorning.Data.AuditWatch).%New()
    set w.ClassName = t.class, w.TableName = t.table, w.FieldName = col, w.KeyField = t.key
    set w.AddedBy = $extract($select(by'="": by, 1: $username), 1, 100)
    set sc = w.%Save()
    quit:'sc {"error": ($system.Status.GetErrorText(sc))}
    do out.%Set("added", 1, "boolean")
    if apply {
        set sc = ..Apply(t.class)
        set:'sc out.error = $system.Status.GetErrorText(sc)
    }
    quit out
}

/// Stop auditing one column. The history already recorded is kept.
ClassMethod Unwatch(table As %String, field As %String) As %DynamicObject
{
    set id = "", cls = ""
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ID, ClassName FROM MondayMorning_Data.AuditWatch WHERE TableName = ? AND LOWER(FieldName) = LOWER(?)", table, field)
    if rs.%Next() { set id = rs.ID, cls = rs.ClassName }
    quit:id="" {"error": (table_"."_field_" is not audited")}
    do ##class(MondayMorning.Data.AuditWatch).%DeleteId(id)
    set sc = ..Apply(cls)
    quit:'sc {"error": ($system.Status.GetErrorText(sc))}
    quit {"table": (table), "field": (field), "removed": true}
}

/// (Re)writes the audit triggers of one class from the watch list and compiles the class.
/// No watched field left = no audit trigger.
ClassMethod Apply(class As %String) As %Status
{
    set def = ##class(%Dictionary.ClassDefinition).%OpenId(class)
    quit:'$isobject(def) $$$ERROR($$$GeneralError, "no class "_class)
    quit:def.Deployed $$$ERROR($$$GeneralError, class_" is deployed without source; triggers cannot be added")
    set table = ##class(%Dictionary.CompiledClass).%OpenId(class).SqlQualifiedNameQ

    for ev = "Insert", "Update", "Delete" {
        set tid = class_"||"_..#TRIGGERPREFIX_ev
        do:##class(%Dictionary.TriggerDefinition).%ExistsId(tid) ##class(%Dictionary.TriggerDefinition).%DeleteId(tid)
    }

    set fields = "", key = ""
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT FieldName, KeyField FROM MondayMorning_Data.AuditWatch WHERE ClassName = ? ORDER BY FieldName", class)
    while rs.%Next() {
        set fields = fields_$listbuild(rs.FieldName)
        set:rs.KeyField'="" key = rs.KeyField
    }

    if fields '= "" {
        set q = """"
        set call = "do ##class(MondayMorning.Audit).Record("_q_class_q_","_q_table_q_",{%%ID},"
        for ev = "Insert", "Update", "Delete" {
            set code = ""
            set keyExpr = $select(key="": q_q, ev="Delete": "{"_key_"*O}", 1: "{"_key_"*N}")
            set ptr = 0
            while $listnext(fields, ptr, f) {
                if ev = "Update" { set line = " if {"_f_"*C} "_call_keyExpr_","_q_f_q_","_q_"UPDATE"_q_",{"_f_"*O},{"_f_"*N})" }
                elseif ev = "Insert" { set line = " if {"_f_"*N}'="_q_q_" "_call_keyExpr_","_q_f_q_","_q_"INSERT"_q_","_q_q_",{"_f_"*N})" }
                else { set line = " if {"_f_"*O}'="_q_q_" "_call_keyExpr_","_q_f_q_","_q_"DELETE"_q_",{"_f_"*O},"_q_q_")" }
                set code = code_line_$char(13, 10)
            }
            set t = ##class(%Dictionary.TriggerDefinition).%New()
            set t.parent = def
            set t.Name = ..#TRIGGERPREFIX_ev
            set t.Event = $zconvert(ev, "U")
            set t.Time = "AFTER"
            set t.Foreach = "row/object"
            set t.Code = code
            set t.Description = "Field audit (Monday Morning, Ideas Portal DPI-I-978). Generated by MondayMorning.Audit.Apply: do not edit."
            set sc = t.%Save()
            quit:'sc
        }
        quit:'sc sc
    }
    quit $system.OBJ.Compile(class, "ck-d")
}

/// Called by the generated triggers. Never fails the statement that fired it.
ClassMethod Record(class As %String, table As %String, rowId As %String, rowKey As %String, field As %String, action As %String, oldValue As %String, newValue As %String)
{
    try {
        do ..Context(.by, .via, .reason)
        set c = ##class(MondayMorning.Data.AuditChange).%New()
        set c.ChangedAt = $zdatetime($ztimestamp, 3, 1, 3)
        set c.ChangedBy = by
        set c.IrisUser = $username
        set c.ClassName = class
        set c.TableName = table
        set c.RowId = rowId
        set c.RowKey = $extract(rowKey, 1, 200)
        set c.FieldName = field
        set c.Action = action
        set c.OldValue = $extract(oldValue, 1, 2000)
        set c.NewValue = $extract(newValue, 1, 2000)
        set c.Via = via
        set c.Reason = reason
        do c.%Save()
    } catch {}
}

/// Who made the change and through what.
/// Web requests: the X-MM-User and X-MM-Reason headers the dashboard sends, and the URL.
/// Other processes: SetActor(), the production item name, or the process id.
ClassMethod Context(Output by As %String, Output via As %String, Output reason As %String)
{
    set by = "", via = "", reason = ""
    if $isobject($get(%request)) {
        set by = %request.GetCgiEnv("HTTP_X_MM_USER")
        set reason = %request.GetCgiEnv("HTTP_X_MM_REASON")
        set via = %request.Method_" "_%request.URL
    } else {
        set by = $get(^||MMAudit("by")), reason = $get(^||MMAudit("reason"))
        set via = $get(^||MMAudit("via"))
    }
    if via = "" {
        set item = $get(%Ensemble("ConfigName"))
        set via = $select(item'="": "production item "_item, 1: "process "_$job)
    }
    set by = $extract($zstrip(by, "<>W"), 1, 100)
    set:by="" by = $username
    set reason = $extract(reason, 1, 300), via = $extract(via, 1, 300)
}

/// For code outside a web request (terminal, tasks, tests): name the person and the reason.
ClassMethod SetActor(by As %String = "", reason As %String = "", via As %String = "")
{
    kill ^||MMAudit
    set:by'="" ^||MMAudit("by") = by
    set:reason'="" ^||MMAudit("reason") = reason
    set:via'="" ^||MMAudit("via") = via
}

/// Change history, newest first. Every filter is optional.
/// key matches the record's business key (lot number, issue uid) or its row ID.
ClassMethod History(table As %String = "", field As %String = "", key As %String = "", limit As %Integer = 100, by As %String = "") As %DynamicArray
{
    set limit = $select(+limit<1: 100, +limit>1000: 1000, 1: +limit\1)
    set sql = "SELECT TOP "_limit_" ID, ChangedAt, ChangedBy, IrisUser, TableName, RowId, RowKey, FieldName, Action, OldValue, NewValue, Via, Reason FROM MondayMorning_Data.AuditChange WHERE 1=1"
    set n = 0
    if table '= "" { set sql = sql_" AND TableName = ?", n = n + 1, args(n) = table }
    if field '= "" { set sql = sql_" AND FieldName = ?", n = n + 1, args(n) = field }
    if key '= "" { set sql = sql_" AND (RowKey = ? OR RowId = ?)", n = n + 2, args(n - 1) = key, args(n) = key }
    if by '= "" { set sql = sql_" AND (ChangedBy = ? OR IrisUser = ?)", n = n + 2, args(n - 1) = by, args(n) = by }
    set sql = sql_" ORDER BY ID DESC"
    set args = n
    set rs = ##class(%SQL.Statement).%ExecDirect(, sql, args...)
    set out = []
    while rs.%Next() {
        do out.%Push({"id": (rs.ID), "changedAt": (rs.ChangedAt), "changedBy": (rs.ChangedBy), "irisUser": (rs.IrisUser),
            "table": (rs.TableName), "rowId": (rs.RowId), "key": (rs.RowKey), "field": (rs.FieldName), "action": (rs.Action),
            "old": (rs.OldValue), "new": (rs.NewValue), "via": (rs.Via), "reason": (rs.Reason)})
    }
    quit out
}

/// The audited fields, with how many changes each has and when it last changed.
ClassMethod Fields() As %DynamicArray
{
    set out = []
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT w.ClassName, w.TableName, w.FieldName, w.KeyField, w.AddedAt, w.AddedBy, "_
        "(SELECT COUNT(*) FROM MondayMorning_Data.AuditChange c WHERE c.TableName = w.TableName AND c.FieldName = w.FieldName) AS changes, "_
        "(SELECT MAX(c.ChangedAt) FROM MondayMorning_Data.AuditChange c WHERE c.TableName = w.TableName AND c.FieldName = w.FieldName) AS lastChange "_
        "FROM MondayMorning_Data.AuditWatch w ORDER BY w.TableName, w.FieldName")
    while rs.%Next() {
        do out.%Push({"table": (rs.TableName), "field": (rs.FieldName), "class": (rs.ClassName), "key": (rs.KeyField),
            "addedAt": (rs.AddedAt), "addedBy": (rs.AddedBy), "changes": (+rs.changes), "lastChange": (rs.lastChange),
            "triggers": (..TriggersOn(rs.ClassName))})
    }
    quit out
}

/// Names of the audit triggers compiled into a class ("" = none).
ClassMethod TriggersOn(class As %String) As %String
{
    set out = ""
    for ev = "Insert", "Update", "Delete" {
        set:##class(%Dictionary.CompiledTrigger).%ExistsId(class_"||"_..#TRIGGERPREFIX_ev) out = out_$select(out="": "", 1: ",")_..#TRIGGERPREFIX_ev
    }
    quit out
}

/// Every SCO table that can be audited, with its auditable columns (for the "watch a field" picker).
ClassMethod Tables() As %DynamicArray
{
    set out = []
    set prefix = $translate(..#SCHEMA, "_", ".")_"."
    set cls = prefix
    for {
        set cls = $order(^oddCOM(cls))
        quit:(cls="")||($extract(cls, 1, $length(prefix))'=prefix)
        set t = ..TableInfo(cls)
        do:t.error="" out.%Push(t)
    }
    quit out
}

/// {table, class, key, columns:[{name, type}]} for a table name (SC_Data.X) or class name (SC.Data.X).
ClassMethod TableInfo(name As %String) As %DynamicObject
{
    set cls = name
    if $extract(name, 1, $length(..#SCHEMA) + 1) = (..#SCHEMA_".") {
        set cls = $translate(..#SCHEMA, "_", ".")_"."_$piece(name, ".", 2, *)
    }
    set cc = ##class(%Dictionary.CompiledClass).%OpenId(cls)
    if '$isobject(cc) || (cc.ClassType '= "persistent") || cc.NoExtent || (cc.SqlSchemaName '= ..#SCHEMA) {
        quit {"error": ("not an auditable "_..#SCHEMA_" table: "_name)}
    }
    set out = {"table": (cc.SqlQualifiedNameQ), "class": (cls), "key": "", "columns": []}
    for i = 1:1:cc.Properties.Count() {
        set p = cc.Properties.GetAt(i)
        continue:p.Calculated||p.Transient||p.Internal||p.Private||p.Relationship||(p.Collection'="")||(p.SqlFieldName="")||($extract(p.Name)="%")
        set tc = ##class(%Dictionary.CompiledClass).%OpenId(p.RuntimeType)
        continue:'$isobject(tc)||(tc.ClassType'="datatype")
        do out.columns.%Push({"name": (p.SqlFieldName), "type": ($piece(p.Type, ".", *))})
        set:p.SqlFieldName="lotNumber" out.key = "lotNumber"
        set:(p.SqlFieldName="uid")&&(out.key="") out.key = "uid"
    }
    quit out
}

}
