# Monday Morning: one screen for Sam's warehouse

**TL;DR** Monday Morning answers the four questions Sam, the CrunchCo warehouse manager, has before his first coffee, using InterSystems Supply Chain Orchestrator (SCO): which suppliers are late and whom to call (Business KPI on an Analytics cube), which lot to pick next (REST API that skips expired and short-dated lots), which part of the building is too damp (weather ingest that opens SCO issues), and how the warehouse is doing overall (one dashboard). `docker compose up -d --build`, then open http://localhost:52773/mondaymorning/index.html.

![Monday Morning dashboard](docs/media/dashboard.png)

## What Sam gets

| Question | Answer in Monday Morning | SCO features used |
|---|---|---|
| Who delivers late, and how often? | `MMSupplierOnTimeDelivery` KPI (59.6% overall; North Pole Confections 55.6%) plus a Python scorecard: p90 days late, transit times, last-14-days trend and a **call list** of in-transit shipments whose ETA is already past the committed arrival. | Analytics cube `MMSupplierDelivery`, Business KPI, Embedded Python |
| Which lot do we pack next? | `GET /mondaymorning/api/lots/next/PART003` returns the in-stock lot that expires next, skipping empty lots, expired lots and lots expiring within 3 weeks, and says why each earlier lot was skipped. | SC_Data `ProductInventory`, IRIS REST |
| Is the warehouse too damp? | An interoperability business service in the SCO production pulls hourly humidity for the warehouse coordinates from Open-Meteo, models each storage zone, and opens one SCO issue per damp zone listing the lots at risk and what to do. | Data integration (production service), Business KPI `MMHumidityOverLimit`, Issue Management (`SC_Data.Issue`) |
| How is the warehouse doing? | One page: 5 KPI tiles, a "Do this first" list written from the data, supplier table, lot picker, zone humidity, open issues with a Done button, expiring stock by item, revenue by basket. | Analytics cubes, six Business KPIs, dashboard |

Everything is computed **as of Friday 2026-12-11**, the contest snapshot date, not the server clock (change it with `do ##class(MondayMorning.Config).SetAsOf("2026-12-14")`).

## Install and run (Docker, 3 commands)

Requirements: Docker with Compose v2, git, about 4 GB of free memory. Works on x86-64 and ARM64 (Apple silicon).

```bash
git clone https://github.com/kartikey54/sco-monday-morning.git
cd sco-monday-morning
docker compose up -d --build
```

The build starts from `containers.intersystems.com/intersystems/supplychainorchestrator-community:2026.1-1.7.3`, installs IPM, then installs this module with IPM. The module setup loads the CrunchCo snapshot into the SCO data model, builds five cubes, registers six Business KPIs with SCO, creates the web apps, adds the weather service to the SCO production and runs a first humidity check. It takes about 3 minutes the first time.

Then open:

| What | URL |
|---|---|
| Dashboard | http://localhost:52773/mondaymorning/index.html |
| API, all dashboard data | http://localhost:52773/mondaymorning/api/dashboard |
| Management Portal (SuperUser / SYS) | http://localhost:52773/csp/sys/%25CSP.Portal.Home.zen?$NAMESPACE=SC |

Run the unit tests (16 tests, 59 assertions):

```bash
docker compose exec sco iris session IRIS -U SC '##class(%IPM.Main).Shell("sco-monday-morning test -only")'
```

Stop with `docker compose down`.

## Install with IPM into an existing SCO instance

```objectscript
zn "SC"
zpm "install sco-monday-morning"
```

To check that it worked: `zpm "list"` shows `sco-monday-morning`, the install log ends with `Done. Dashboard: ...`, and `http://<host>:<port>/mondaymorning/api/health` returns `{"ok":true,...}`. To install from a clone instead of the registry: `zpm "load /path/to/sco-monday-morning -v"`.

## A Monday morning walk-through

1. **Open the dashboard.** The tiles show 59.6% supplier on-time delivery, 49.8% of stock expiring within 3 weeks, 93 late store orders, $361,968 ordered revenue and 9.4% of zone-hours too damp.
2. **Read "Do this first".** It is written from the data: call Prairie Crunch Snacks (7 shipments in transit already past their committed date), watch the two suppliers whose on-time rate fell most in the last two weeks, move soft goods out of the receiving dock before the forecast damp spell, pack Butter Sugar Cookies first, and ship the 93 late store orders before new ones.
3. **Click a supplier** to see transit times, how late it runs when it is late, and the shipments to chase.
4. **Pick a lot.** Choose Butter Sugar Cookies: five lots expire before 2027-01-01 and are skipped with the reason; the answer is LOT-111F92EF in Aisle A, 2,960 units, 31 days of shelf life.
5. **Check the weather.** "Check weather now" pulls the live forecast for Harrisburg, re-models every zone and opens or updates SCO issues. Each issue names the zone, peak humidity, hours over the limit and the lots stored there. "Done" closes it in SCO.

## How it works

```
CrunchCo CSVs + own dataset ──▶ MondayMorning.Setup.Loader (Embedded Python) ──▶ SC_Data.* (SCO data model)
                                                                                     │
Open-Meteo hourly humidity ──▶ MondayMorning.Interop.WeatherService (SCO production) │
                                └▶ MondayMorning.Humidity: zone model ──▶ ZoneReading │
                                                                  └▶ SC_Data.Issue   │
                                                                                     ▼
            Analytics cubes MMSupplierDelivery, MMLotHealth, MMSalesOrders, MMRevenue, MMZoneHumidity
                                                                                     │
            Business KPIs (SC.Core.Analytics.KPI.KpiDefinition) ◀────────────────────┘
                                                                                     │
            MondayMorning.API.REST  /mondaymorning/api/*  ──▶  web/index.html (dashboard)
```

| Piece | Class / file |
|---|---|
| Data load (contest CSV headers mapped to SCO columns, idempotent, foreign-key order, per-row error report) | `MondayMorning.Setup.Loader` |
| Cubes | `MondayMorning.Cube.*` |
| Business KPI definitions (same JSON as `POST /api/SC/scbi/v1/kpi/definitions`) | `MondayMorning.Setup.KPIs` |
| Exact KPI values from the SCO definitions | `MondayMorning.KPI` |
| Next-expiring lot | `MondayMorning.Lots` |
| Weather ingest, zone model, issues | `MondayMorning.Humidity`, `MondayMorning.Interop.WeatherService` |
| Supplier scorecard (Embedded Python) | `MondayMorning.Analytics` |
| REST API | `MondayMorning.API.REST` |
| Dashboard | `web/` |
| Tests | `tests/MondayMorning/Test/*` |

### Business rules (stated so they can be checked)

- **On time** = delivered no more than 8 hours after the committed arrival (`committedTimeOfArrival`), the same tolerance SCO's built-in `SupplyShipmentCube` uses. Requested-date performance is in the built-in cube.
- **Next lot** = lots of the item in `LOC-WARE-001` with available quantity (`quantity - quantityReserved`) above zero, ordered by expiry; a lot qualifies if it expires on or after `asOf + 21 days` (midnight). Lots with no expiry date sort last.
- **Late store order** = order status `Open` or `PartialShip` whose committed ship date is before the as-of date.
- **Humidity**: indoor RH for a zone = 38 + DraftFactor x (outdoor RH - 38). Limits: dock 72%, aisle A 65%, aisle B 60%, chocolate bay 55%, packing floor 60%. One issue per zone per day per basis (sensor log or forecast), updated in place when re-checked.

### SCO behaviours worth knowing (we work around them)

- SCO's KPI values endpoint rounds percentage values **up** to whole numbers (already reported as [sco-bug-reports #23](https://github.com/intersystems-community/sco-bug-reports/issues/23)); the dashboard reads the same KPI definitions through `MondayMorning.KPI` and keeps one decimal, and the tests check the KPI against an independent SQL count.
- `SC_Data.Issue.description` holds 128 characters and `issueData` 512, so issue descriptions are kept short and the full list of lots at risk is stored next to the issue.
- Python `None` reaches IRIS SQL as an empty string, which `%DateTime` columns reject; the loader inserts only non-empty columns.

## REST API

| Method | Path (under `/mondaymorning/api`) | Returns |
|---|---|---|
| GET | `/lots/next/{item}?asOf=YYYY-MM-DD&minDays=21` | next lot and the skipped lots with reasons; `{item}` is an id (`PART003`) or exact name |
| GET | `/suppliers` | supplier scorecard and call list |
| GET | `/kpi/{name}?expand={dimension}` | exact value of a Business KPI, optionally broken down |
| GET | `/humidity` | zone humidity, snapshot day and next 48 hours |
| POST | `/humidity/check` | ingest weather now, open or update issues |
| GET | `/issues` | open Monday Morning issues |
| POST | `/issues/{uid}/close` | close an issue in SCO |
| GET | `/dashboard` | everything the dashboard shows |
| GET | `/health` | liveness and row counts |

The SCO KPIs are also available from SCO's own API, for example `GET /api/SC/scbi/v1/kpi/values/MMSupplierOnTimeDelivery?expandDimension=supplier` (SuperUser / SYS).

## Own dataset

`data/crunchco-extra/` (generated by `scripts/make_dataset.py`, fixed seed) adds what the snapshot does not have:

- `warehouseZones.csv`: five storage zones with a draft factor and humidity limit.
- `lotZones.csv`: which zone each inventory lot is stored in (loaded into `ProductInventory.locationNumber`).
- `zoneHumidityReadings.csv`: 2,640 hourly readings, Nov 20 to Dec 11, with two winter-storm spells (Dec 1-3 and Dec 9-11).

The contest snapshot in `data/contest/` comes from [sc-developer-contest-setup](https://openexchange.intersystems.com/package/sc-developer-contest-setup) (MIT).

## Bonus Table

| Bonus Title | Proof | Added |
|---|---|---|
| Build Your Own Dataset | `data/crunchco-extra/` and `scripts/make_dataset.py` (zones, lot locations, hourly zone humidity with two storms) | + |
| Business Intelligence Visualization | | |
| Embedded Python | `MondayMorning.Analytics.SupplierScorecard`, `MondayMorning.Humidity.IngestWeather`, `MondayMorning.Setup.Loader` | + |
| Docker Container Usage | `Dockerfile`, `docker-compose.yml`; `docker compose up -d --build` | + |
| IPM Package Deployment | `module.xml`; `zpm "install sco-monday-morning"` | + |
| Online Demo | | |
| Implement an InterSystems Community Idea | | |
| Find a Bug in Supply Chain Orchestrator | | |
| Complete the Survey | Completed 2026-12-17 ([contest survey](https://forms.cloud.microsoft/r/AGuRKF5Jpn)), signed as Kartikey Sharma for all three of my entries | + |
| First Article on Developer Community | | |
| Second Article on Developer Community | | |
| Video | [Monday Morning demo on YouTube](https://youtu.be/lfpqY8dOpzw) (Sam's Monday morning in the running app) | + |

## License

MIT, see [LICENSE](LICENSE). Author: Kartikey Sharma.
