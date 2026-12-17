// Monday Morning dashboard: one call to /api/dashboard, then small calls for the lot picker,
// the weather check and closing issues. No framework, no build step.
const API = "api";
const $ = (id) => document.getElementById(id);
const esc = (s) => String(s ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
const money = (n) => "$" + Math.round(n).toLocaleString("en-US");
const num = (n) => Number(n).toLocaleString("en-US");

// The name typed in "You are" goes with every change, so the audit trail says who did it.
const actor = () => ($("actor").value || "").trim() || "Sam";

async function getJSON(path, opts = {}) {
  const headers = { "X-MM-User": actor(), ...(opts.headers || {}) };
  if (opts.body) headers["Content-Type"] = "application/json";
  const r = await fetch(`${API}/${path}`, { ...opts, headers });
  const body = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(body.error || body.summary || r.statusText);
  return body;
}

// Higher is better for on-time; lower is better for the others.
function level(kpi, higherIsBetter) {
  const v = Number(kpi.value), watch = Number(kpi.watchingThreshold), warn = Number(kpi.warningThreshold);
  if (!kpi.watchingThreshold && !kpi.warningThreshold) return "";
  if (higherIsBetter) return v < warn ? "bad" : v < watch ? "warn" : "good";
  return v > warn ? "bad" : v > watch ? "warn" : "good";
}

function renderKpis(k) {
  const tiles = [
    { kpi: k.MMSupplierOnTimeDelivery, label: "Supplier on-time delivery", fmt: (v) => v + "%", note: (x) => `${num(x.raw)} of ${num(x.base)} shipments`, hib: true },
    { kpi: k.MMExpiringInventoryPct, label: "Stock expiring within 3 weeks", fmt: (v) => v + "%", note: (x) => `${num(x.raw)} of ${num(x.base)} units`, hib: false },
    { kpi: k.MMLateSalesOrders, label: "Late store orders", fmt: (v) => num(v), note: () => "past committed ship date", hib: false },
    { kpi: k.MMRevenueByProduct, label: "Ordered revenue", fmt: (v) => money(v), note: () => "Nov 20 to Jan 31", hib: null },
    { kpi: k.MMHumidityOverLimit, label: "Zone-hours too damp", fmt: (v) => v + "%", note: (x) => `${num(x.raw)} of ${num(x.base)} readings`, hib: false },
  ];
  $("kpis").innerHTML = tiles.map(({ kpi, label, fmt, note, hib }) => {
    if (!kpi || kpi.error) return `<div class="kpi"><div class="label">${esc(label)}</div><div class="err">${esc(kpi && kpi.error)}</div></div>`;
    const cls = hib === null ? "" : level(kpi, hib);
    return `<div class="kpi ${cls}"><div class="label">${esc(label)}</div><div class="value">${esc(fmt(kpi.value))}</div><div class="note">${esc(note(kpi))}</div></div>`;
  }).join("");
}

function renderTodo(d) {
  const items = [];
  const worst = [...d.suppliers].filter((s) => s.predictedLate > 0).sort((a, b) => b.predictedLate - a.predictedLate || a.onTimePct - b.onTimePct)[0];
  if (worst) items.push(`<b>Call ${esc(worst.supplier)}</b>: ${worst.predictedLate} shipment(s) in transit already past their committed arrival; on time ${worst.onTimePct}% overall, ${worst.last14dOnTimePct}% in the last 14 days.`);
  const trend = d.suppliers.filter((s) => s.before14dOnTimePct - s.last14dOnTimePct >= 15).sort((a, b) => (b.before14dOnTimePct - b.last14dOnTimePct) - (a.before14dOnTimePct - a.last14dOnTimePct)).slice(0, 2).map((s) => `${esc(s.supplier)} (${s.before14dOnTimePct}% to ${s.last14dOnTimePct}%)`);
  if (trend.length) items.push(`<b>Watch</b> ${trend.join(", ")}: on-time rate fell sharply in the last two weeks.`);
  const hum = d.issues.filter((i) => i.category === "Humidity").sort((a, b) => a.severity - b.severity)[0];
  if (hum) items.push(`<b>Humidity</b>: ${esc(hum.description)}. ${esc(hum.action || "")}`);
  const exp = [...(d.expiringByItem || [])].filter((x) => x.raw > 0).sort((a, b) => b.raw - a.raw)[0];
  if (exp) items.push(`<b>Pack first</b>: ${esc(exp.label)}, ${num(exp.raw)} units (${exp.value}%) expire within 3 weeks. Use them in this week's baskets or mark down.`);
  const late = d.kpis.MMLateSalesOrders;
  if (late && late.value) {
    const top = [...(d.lateOrdersByStore || [])].sort((a, b) => b.raw - a.raw)[0];
    items.push(`<b>${num(late.value)} store orders are late</b>${top ? `; most at ${esc(top.label)} (${top.raw})` : ""}. Ship these before new orders.`);
  }
  $("todo").innerHTML = items.map((i) => `<li>${i}</li>`).join("") || "<li>Nothing urgent. Enjoy the coffee.</li>";
}

function renderSuppliers(list) {
  const tb = document.querySelector("#suppliers tbody");
  tb.innerHTML = list.map((s, i) => {
    const cls = s.onTimePct < 65 ? "bad" : s.onTimePct < 80 ? "warn" : "good";
    const tr = s.trend === "worse" ? "\u25BC" : s.trend === "improving" ? "\u25B2" : "\u25AC";
    return `<tr data-i="${i}"><td>${esc(s.supplier)}<div class="meter"><span style="width:${s.onTimePct}%"></span></div></td>
      <td><span class="pill ${cls}">${s.onTimePct}%</span></td>
      <td>${s.last14dOnTimePct ?? "\u2013"}% ${tr}</td>
      <td>${s.predictedLate ? `<span class="pill bad">${s.predictedLate}</span>` : "0"} / ${s.inTransit}</td></tr>`;
  }).join("");
  const show = (i) => {
    const s = list[i];
    tb.querySelectorAll("tr").forEach((r) => r.classList.toggle("sel", r.dataset.i == i));
    $("callList").innerHTML = `<b>${esc(s.supplier)}</b>: median transit ${s.transitDaysMedian} d (p90 ${s.transitDaysP90} d); when late, ${s.avgDaysLateWhenLate} d late on average.` +
      (s.callList.length ? `<ul>${s.callList.map((c) => `<li>Shipment ${esc(c.shipmentId.slice(0, 8))}: ETA ${esc(c.eta.slice(0, 10))}, committed ${esc(c.committed.slice(0, 10))} (${c.daysLate} d late)</li>`).join("")}</ul>` : "<div>No in-transit shipment is predicted late.</div>");
  };
  tb.onclick = (e) => { const r = e.target.closest("tr"); if (r) show(r.dataset.i); };
  if (list.length) show(0);
}

function renderZones(zones) {
  $("zones").innerHTML = zones.map((z) => {
    const s = z.snapshot, n = z.next48h;
    const cls = s.hoursOver > 0 || n.hoursOver > 0 ? (Math.max(s.maxRhPct, n.maxRhPct || 0) - z.limitPct >= 5 ? "bad" : "warn") : "";
    return `<div class="zone ${cls}"><div class="zn">${esc(z.name)}</div>
      <div>Limit ${z.limitPct}% RH</div>
      <div>Snapshot peak ${s.maxRhPct ?? "\u2013"}%, ${s.hoursOver} h over</div>
      <div>Next 48 h ${n.readings ? `peak ${n.maxRhPct}%, ${n.hoursOver} h over` : "no forecast yet"}</div></div>`;
  }).join("");
}

function renderIssues(issues) {
  $("issues").innerHTML = issues.map((i) => `<li><div class="row"><span><span class="pill ${i.severity <= 1 ? "bad" : i.severity == 2 ? "warn" : "good"}">sev ${i.severity}</span> ${esc(i.description)}</span>
    <button class="btn small" data-uid="${esc(i.uid)}">Done</button></div>
    <div class="act">${esc(i.action || "")}${i.lotsAtRisk ? ` Lots: ${i.lotsAtRisk.slice(0, 4).map((l) => esc(l.lotNumber + " " + (l.product || ""))).join("; ")}${i.lotsAtRisk.length > 4 ? "\u2026" : ""}` : ""}</div></li>`).join("") || "<li>No open issues.</li>";
}

function renderBars(el, rows, opts) {
  const max = Math.max(...rows.map((r) => r.value), 1);
  el.innerHTML = rows.map((r) => `<div class="bar"><span>${esc(r.label)}</span><div class="track"><div class="fill ${opts.cls ? opts.cls(r) : ""}" style="width:${(r.value / (opts.max || max)) * 100}%"></div></div><span class="num">${esc(opts.fmt(r))}</span></div>`).join("");
}

async function loadItems() {
  const items = await getJSON("items");
  $("item").innerHTML = items.map((i) => `<option value="${esc(i.id)}">${esc(i.name)} (${esc(i.id)})</option>`).join("");
  $("item").value = "PART003";
}

async function findLot(e) {
  if (e) e.preventDefault();
  const item = $("item").value;
  $("lotResult").textContent = "\u2026";
  try {
    const r = await getJSON(`lots/next/${encodeURIComponent(item)}`);
    const pick = r.lot
      ? `<div class="pick"><b>${esc(r.lot.lotNumber)}</b> \u00B7 ${num(r.lot.quantityAvailable)} available \u00B7 expires ${esc(r.lot.expirationDate.slice(0, 10))} (${r.lot.daysOfShelfLife} d left) \u00B7 ${esc(r.lot.zoneName)}</div>`
      : `<div class="none">${esc(r.message)}</div>`;
    const skipped = r.skipped.length ? `<div class="skip">Skipped:<ul>${r.skipped.map((s) => `<li>${esc(s.lotNumber)}: ${esc(s.reason)} (${esc((s.expirationDate || "").slice(0, 10))}, ${num(s.quantityAvailable)} units)</li>`).join("")}</ul></div>` : "";
    const count = r.lot
      ? `<form class="countform" id="countForm" data-lot="${esc(r.lot.lotNumber)}"><span>Counted on the shelf:</span><input id="countQty" type="number" min="0" step="1" value="${esc(r.lot.quantityAvailable)}" aria-label="Counted quantity"><button class="btn small" type="submit">Save count</button><a href="#aud-h" data-hist="${esc(r.lot.lotNumber)}">History</a></form>`
      : "";
    $("lotResult").innerHTML = pick + count + skipped + `<div class="skip">Ship cutoff ${esc(r.shipCutoff.slice(0, 10))} \u00B7 <a href="${API}/lots/next/${encodeURIComponent(item)}" target="_blank" rel="noopener">API</a></div>`;
  } catch (err) {
    $("lotResult").innerHTML = `<span class="err">${esc(err.message)}</span>`;
  }
}

async function load() {
  const d = await getJSON("dashboard");
  const asOf = new Date(d.asOf + "T12:00:00");
  $("asof").textContent = `Data as of ${asOf.toLocaleDateString("en-US", { weekday: "long", month: "long", day: "numeric", year: "numeric" })}`;
  renderKpis(d.kpis);
  renderTodo(d);
  renderSuppliers(d.suppliers);
  renderZones(d.humidity);
  renderIssues(d.issues);
  renderBars($("expiring"), [...d.expiringByItem].filter((r) => r.base > 0).sort((a, b) => b.value - a.value).slice(0, 10), {
    max: 100, fmt: (r) => r.value + "%", cls: (r) => (r.value >= 50 ? "bad" : r.value >= 25 ? "warn" : ""),
  });
  renderBars($("revenue"), [...d.revenueByProduct].sort((a, b) => b.value - a.value), { fmt: (r) => money(r.value) });
}

$("lotForm").addEventListener("submit", findLot);
$("issues").addEventListener("click", async (e) => {
  const b = e.target.closest("button[data-uid]");
  if (!b) return;
  b.disabled = true;
  await getJSON(`issues/${encodeURIComponent(b.dataset.uid)}/close`, { method: "POST", headers: { "X-MM-Reason": "marked done on the dashboard" }, body: JSON.stringify({ note: `Handled by ${actor()} from the Monday Morning dashboard` }) });
  await load();
  showHistory({ key: b.dataset.uid });
});
$("weatherBtn").addEventListener("click", async () => {
  const b = $("weatherBtn");
  b.disabled = true; b.textContent = "Checking\u2026";
  try {
    const r = await getJSON("humidity/check", { method: "POST" });
    b.textContent = `Checked (${r.weather && r.weather.source}), ${r.issues.length} issue(s)`;
    await load();
  } catch (err) { b.textContent = "Check failed"; }
  setTimeout(() => { b.disabled = false; b.textContent = "Check weather now"; }, 4000);
});

load().catch((e) => { $("asof").innerHTML = `<span class="err">Could not load: ${esc(e.message)}</span>`; });
loadItems().then(findLot).catch(() => {});

// ---- Who changed what: field-level audit trail (Ideas Portal DPI-I-978) ----
let auditTables = [];

function renderWatched(fields) {
  $("watched").innerHTML = fields.map((f) => `<span class="chip" data-t="${esc(f.table)}" data-f="${esc(f.field)}" title="Show this field's history">${esc(f.table.replace("SC_Data.", ""))}.${esc(f.field)} <span class="n">${num(f.changes)}</span><button type="button" data-rm="1" aria-label="Stop auditing ${esc(f.field)}">\u00D7</button></span>`).join("") || "<span class=\"sub2\">None. Pick a field on the right.</span>";
  const cur = $("histField").value;
  $("histField").innerHTML = `<option value="">All audited fields</option>` + fields.map((f) => `<option value="${esc(f.table + "|" + f.field)}">${esc(f.table.replace("SC_Data.", ""))}.${esc(f.field)}</option>`).join("");
  $("histField").value = cur;
}

async function loadWatched() {
  renderWatched(await getJSON("audit/fields"));
}

function fillWatchFields() {
  const t = auditTables.find((x) => x.table === $("watchTable").value);
  $("watchField").innerHTML = (t ? t.columns : []).map((c) => `<option value="${esc(c.name)}">${esc(c.name)} (${esc(c.type)})</option>`).join("");
}

async function loadAuditTables() {
  auditTables = await getJSON("audit/tables");
  $("watchTable").innerHTML = auditTables.map((t) => `<option value="${esc(t.table)}">${esc(t.table.replace("SC_Data.", ""))}</option>`).join("");
  $("watchTable").value = "SC_Data.ProductInventory";
  fillWatchFields();
}

async function showHistory(filter = {}) {
  if (filter.field !== undefined) $("histField").value = filter.field;
  if (filter.key !== undefined) $("histKey").value = filter.key;
  const [table, field] = ($("histField").value || "|").split("|");
  const q = new URLSearchParams({ table: table || "", field: field || "", key: $("histKey").value.trim(), by: $("histBy").value.trim(), limit: 200 });
  const rows = await getJSON(`audit/history?${q}`);
  const show = (v) => (v === "" || v === null || v === undefined ? "<i>empty</i>" : esc(v));
  document.querySelector("#history tbody").innerHTML = rows.map((c) => `<tr>
    <td>${esc(c.changedAt.slice(0, 19))}</td>
    <td>${esc(c.changedBy)}${c.irisUser && c.irisUser !== c.changedBy ? `<div class="via">IRIS user ${esc(c.irisUser)}</div>` : ""}</td>
    <td>${esc(c.table.replace("SC_Data.", ""))} <b>${esc(c.key || c.rowId)}</b></td>
    <td>${esc(c.field)}</td>
    <td>${c.action === "UPDATE" ? `<span class="old">${show(c.old)}</span> \u2192 <span class="new">${show(c.new)}</span>` : c.action === "INSERT" ? `created as <span class="new">${show(c.new)}</span>` : `deleted, was <span class="old">${show(c.old)}</span>`}</td>
    <td class="via">${esc(c.via)}${c.reason ? `<div>${esc(c.reason)}</div>` : ""}</td></tr>`).join("") || `<tr><td colspan="6">No changes recorded yet for this filter.</td></tr>`;
}

$("actor").value = localStorage.getItem("mmActor") || "Sam";
$("actor").addEventListener("change", () => localStorage.setItem("mmActor", actor()));
$("watchTable").addEventListener("change", fillWatchFields);
$("watchForm").addEventListener("submit", async (e) => {
  e.preventDefault();
  try {
    const r = await getJSON("audit/fields", { method: "POST", body: JSON.stringify({ table: $("watchTable").value, field: $("watchField").value }) });
    await loadWatched();
    showHistory({ field: `${r.table}|${r.field}`, key: "" });
  } catch (err) { alert(err.message); }
});
$("watched").addEventListener("click", async (e) => {
  const chip = e.target.closest(".chip");
  if (!chip) return;
  if (e.target.dataset.rm) {
    if (!confirm(`Stop auditing ${chip.dataset.t}.${chip.dataset.f}? The history already recorded is kept.`)) return;
    await getJSON(`audit/fields/${encodeURIComponent(chip.dataset.t)}/${encodeURIComponent(chip.dataset.f)}`, { method: "DELETE" });
    return loadWatched();
  }
  showHistory({ field: `${chip.dataset.t}|${chip.dataset.f}`, key: "" });
});
$("histForm").addEventListener("submit", (e) => { e.preventDefault(); showHistory(); });
$("lotResult").addEventListener("submit", async (e) => {
  if (e.target.id !== "countForm") return;
  e.preventDefault();
  const lot = e.target.dataset.lot;
  try {
    await getJSON(`lots/${encodeURIComponent(lot)}/count`, { method: "POST", headers: { "X-MM-Reason": "cycle count" }, body: JSON.stringify({ quantity: $("countQty").value }) });
    await findLot();
    await loadWatched();
    showHistory({ field: "SC_Data.ProductInventory|quantity", key: lot });
  } catch (err) { alert(err.message); }
});
$("lotResult").addEventListener("click", (e) => {
  const a = e.target.closest("a[data-hist]");
  if (a) showHistory({ field: "", key: a.dataset.hist });
});

loadAuditTables().catch(() => {});
loadWatched().then(() => showHistory()).catch(() => {});
