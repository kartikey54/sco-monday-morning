/// One-step setup, called by the IPM module (module.xml) and by the Docker build:
///   do ##class(MondayMorning.Setup.Installer).Run("/home/irisowner/mondaymorning")
/// 1. loads the CrunchCo snapshot + own dataset into SC_Data (idempotent)
/// 2. builds the five Monday Morning cubes
/// 3. registers the six Business KPIs with SCO
/// 4. creates the web apps /mondaymorning (dashboard) and /mondaymorning/api (REST)
/// 5. adds the hourly weather ingest service to the SCO production
/// 6. turns on the field audit trail (Ideas Portal DPI-I-978) for stock and issue fields
/// 7. runs a first humidity check so the issue list is not empty
Class MondayMorning.Setup.Installer
{

Parameter WEBAPP = "/mondaymorning";

Parameter APIAPP = "/mondaymorning/api";

Parameter ROLE = "MondayMorningApp";

ClassMethod Run(appDir As %String, ingestWeather As %Boolean = 1) As %Status
{
    set sc = $$$OK
    // IPM runs this inside its own transaction; some SCO and interoperability APIs
    // commit or roll back, so remember the level and restore it before returning.
    set tlevel = $tlevel
    try {
        set appDir = ##class(%File).NormalizeDirectory(appDir)
        write "Monday Morning setup from ", appDir, !
        set ^MondayMorning("appDir") = appDir

        write "1/7 loading data: "
        write ##class(MondayMorning.Setup.Loader).LoadAll(appDir_"data"), !

        write "2/7 building cubes", !
        for cube = "MMSupplierDelivery", "MMLotHealth", "MMSalesOrders", "MMRevenue", "MMZoneHumidity" {
            set s = ##class(%DeepSee.Utils).%BuildCube(cube, 0, 0)
            write "    ", cube, ": ", $select(s: "ok", 1: $system.Status.GetErrorText(s)), !
            set:'s sc = $system.Status.AppendStatus(sc, s)
        }

        write "3/7 KPIs: ", ##class(MondayMorning.Setup.KPIs).Install().%ToJSON(), !

        write "4/7 web apps", !
        set s = ..WebApps(appDir_"web")
        set:'s sc = $system.Status.AppendStatus(sc, s)

        write "5/7 weather service", !
        set s = ..AddWeatherService()
        write "    ", $select(s: "ok", 1: $system.Status.GetErrorText(s)), !

        write "6/7 field audit trail", !
        set r = ##class(MondayMorning.Audit).Install()
        write "    watched: ", r.watched.%ToJSON(), !
        if r.errors.%Size() {
            write "    errors: ", r.errors.%ToJSON(), !
            set sc = $system.Status.AppendStatus(sc, $$$ERROR($$$GeneralError, "field audit: "_r.errors.%ToJSON()))
        }

        write "7/7 first humidity check", !
        set r = ##class(MondayMorning.Humidity).Check(ingestWeather)
        write "    issues: ", r.issues.%Size(), !
        write "Done. Dashboard: http://localhost:52773/mondaymorning/", !
    } catch ex {
        set sc = ex.AsStatus()
        write "Setup failed: ", $system.Status.GetErrorText(sc), !
    }
    while $tlevel < tlevel { tstart }
    quit sc
}

/// Creates the dashboard (static files) and REST web applications in %SYS.
ClassMethod WebApps(webDir As %String) As %Status
{
    set ns = $namespace
    new $namespace
    set $namespace = "%SYS"
    set sc = $$$OK

    // a narrow role for the unauthenticated demo apps: read/write SC data, run cube queries
    if '##class(Security.Roles).Exists(..#ROLE) {
        set sc = ##class(Security.Roles).Create(..#ROLE, "Monday Morning dashboard and API", "%DB_SC:RW,%DB_IRISLIB:R,%DB_IRISSYS:R,%DeepSee_Analyzer:U,%DeepSee_Portal:U,%Service_SQL:U,%Development:U")
        quit:'sc sc
    }

    // static dashboard files are copied under the instance's manager directory
    // (always writable by the instance owner, survives an IPM temp-dir install)
    set target = ##class(%File).NormalizeDirectory($system.Util.ManagerDirectory()_"mondaymorning/web")
    if '##class(%File).CreateDirectoryChain(target) { quit $$$ERROR($$$GeneralError, "cannot create "_target) }
    set webDir = ##class(%File).NormalizeDirectory(webDir)
    set rs = ##class(%File).FileSetFunc(webDir)
    while (webDir '= target) && rs.%Next() {
        continue:rs.Type'="F"
        do ##class(%File).CopyFile(rs.Name, target_rs.ItemName, 1)
    }

    // SQL privileges for the role (dynamic SQL and Embedded Python check them)
    set $namespace = ns
    for stmt = "GRANT SELECT ON SCHEMA SC_Data TO "_..#ROLE,
               "GRANT SELECT ON SCHEMA SC_Core_Analytics_KPI TO "_..#ROLE,
               "GRANT SELECT, INSERT, UPDATE, DELETE ON SCHEMA MondayMorning_Data TO "_..#ROLE,
               "GRANT SELECT, INSERT, UPDATE ON SC_Data.Issue TO "_..#ROLE,
               "GRANT UPDATE ON SC_Data.ProductInventory TO "_..#ROLE {
        set r = ##class(%SQL.Statement).%ExecDirect(, stmt)
        if r.%SQLCODE < 0 { write "    ", stmt, ": ", r.%Message, ! }
    }
    set $namespace = "%SYS"

    kill props
    set props("NameSpace") = ns
    set props("Path") = target
    set props("Description") = "Monday Morning dashboard"
    set props("AutheEnabled") = 64          // unauthenticated (demo)
    set props("MatchRoles") = ":"_..#ROLE
    set props("CookiePath") = ..#WEBAPP_"/"
    set props("ServeFiles") = 1
    set props("Recurse") = 1
    set props("Enabled") = 1
    if ##class(Security.Applications).Exists(..#WEBAPP) {
        set sc = ##class(Security.Applications).Modify(..#WEBAPP, .props)
    } else {
        set sc = ##class(Security.Applications).Create(..#WEBAPP, .props)
    }
    quit:'sc sc

    kill props
    set props("NameSpace") = ns
    set props("DispatchClass") = "MondayMorning.API.REST"
    set props("Description") = "Monday Morning REST API"
    set props("AutheEnabled") = 64
    set props("MatchRoles") = ":"_..#ROLE
    set props("Enabled") = 1
    if ##class(Security.Applications).Exists(..#APIAPP) {
        set sc = ##class(Security.Applications).Modify(..#APIAPP, .props)
    } else {
        set sc = ##class(Security.Applications).Create(..#APIAPP, .props)
    }
    quit sc
}

/// Adds MondayMorning.Interop.WeatherService (hourly) to the running SCO production.
ClassMethod AddWeatherService() As %Status
{
    set sc = $$$OK
    try {
        set prodName = ##class(Ens.Director).GetActiveProductionName()
        if prodName = "" { set prodName = "SC.Core.BP.SCDefaultProduction" }
        set prod = ##class(Ens.Config.Production).%OpenId(prodName)
        quit:'$isobject(prod)
        set found = 0
        for i = 1:1:prod.Items.Count() { set:prod.Items.GetAt(i).Name="MondayMorning.WeatherService" found = 1 }
        if 'found {
            set item = ##class(Ens.Config.Item).%New()
            set item.Name = "MondayMorning.WeatherService"
            set item.ClassName = "MondayMorning.Interop.WeatherService"
            set item.PoolSize = 1
            set item.Enabled = 1
            set item.Comment = "Hourly Open-Meteo humidity for the warehouse; opens SCO issues when a zone is too damp"
            set setting = ##class(Ens.Config.Setting).%New()
            set setting.Name = "CallInterval", setting.Target = "Adapter", setting.Value = 3600
            do item.Settings.Insert(setting)
            do prod.Items.Insert(item)
            set sc = prod.%Save()
            quit:'sc
            // keep the item when the production is restarted from its class definition
            set sc = prod.SaveToClass()
            quit:'sc
        }
        if ##class(Ens.Director).IsProductionRunning() {
            set sc = ##class(Ens.Director).UpdateProduction(30)
        }
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

}
