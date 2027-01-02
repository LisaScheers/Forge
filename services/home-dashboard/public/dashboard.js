"use strict";

// Icons stay local; loading a private service never contacts an icon CDN.
const icons = {
  spark: '<path d="M12 2v20M2 12h20M5 5l14 14M19 5 5 19"/>',
  code: '<circle cx="6" cy="4" r="2"/><circle cx="6" cy="20" r="2"/><circle cx="18" cy="6" r="2"/><path d="M6 6v12m12-10v2c0 4-12 2-12 6"/>',
  butterfly: '<path d="M12 12C9 6 2 3 3 9s5 5 9 3Zm0 0c3-6 10-9 9-3s-5 5-9 3Zm0 0c-7 0-8 7-4 7 3 0 4-4 4-7Zm0 0c7 0 8 7 4 7-3 0-4-4-4-7Z"/>',
  chat: '<path d="M21 11a9 9 0 0 1-9 9H4l-3 2 2-7a9 9 0 1 1 18-4Z"/><path d="M7 10h10M7 14h6"/>',
  play: '<path d="m12 3 10 18H2L12 3Z"/><path d="m12 9 5 9H7l5-9Z"/>',
  ticket: '<path d="M3 6h18v4a2 2 0 0 0 0 4v4H3v-4a2 2 0 0 0 0-4V6Z"/><path d="M15 6v2m0 3v2m0 3v2"/>',
  home: '<path d="m2 11 10-9 10 9M5 9v12h14V9M12 21v-9m0 4 4-3m-4 0-4-3"/><circle cx="8" cy="10" r="1"/><circle cx="16" cy="13" r="1"/>',
  popcorn: '<path d="m5 10 2 12h10l2-12H5Zm4 0 1 12m5-12-1 12"/><path d="M5 10a3 3 0 0 1-1-5 3 3 0 0 1 5-2 4 4 0 0 1 7 0 3 3 0 0 1 4 5l-1 2"/>',
  radar: '<circle cx="12" cy="12" r="9"/><circle cx="12" cy="12" r="5"/><path d="m12 12 7-7"/><circle cx="12" cy="12" r="1"/>',
  film: '<rect x="3" y="3" width="18" height="18" rx="2"/><path d="M7 3v18M17 3v18M3 8h4m10 0h4M3 16h4m10 0h4M7 12h10"/>',
  search: '<circle cx="10" cy="10" r="7"/><path d="m15 15 6 6"/>',
  download: '<path d="M12 2v13m-5-5 5 5 5-5M3 15v6h18v-6"/>',
  shield: '<path d="m12 2 9 4v6c0 6-9 10-9 10S3 18 3 12V6l9-4Z"/><path d="m8 12 3 3 5-6"/>',
  document: '<path d="M5 2h10l4 4v16H5V2Zm10 0v5h4M8 11h8M8 15h8M8 19h4"/>',
  bell: '<path d="M5 9a7 7 0 0 1 14 0v6l2 3H3l2-3V9Zm4 12h6"/>',
  chart: '<path d="M3 3v18h18M7 16v-5m5 5V6m5 10v-7"/>',
  heart: '<path d="M12 21 3 12C-2 6 6 0 12 6c6-6 14 0 9 6l-9 9Z"/><path d="M4 12h4l2-4 4 8 2-4h4"/>',
  flame: '<path d="M12 2c2 6 7 7 7 13a7 7 0 0 1-14 0c0-3 1-5 3-7 0 4 2 4 2 4s4-4 2-10Z"/>',
  mail: '<rect x="2" y="4" width="20" height="16" rx="3"/><path d="m3 6 9 7 9-7"/>',
  game: '<path d="M6 7h12c4 0 6 13 2 13l-5-4H9l-5 4C0 20 2 7 6 7Z"/><path d="M6 10v6m-3-3h6M16 11h.01M19 14h.01"/>',
  sun: '<circle cx="12" cy="12" r="5"/><path d="M12 1v2m0 18v2M1 12h2m18 0h2M4 4l2 2m12 12 2 2M4 20l2-2M18 6l2-2"/>',
  server: '<rect x="3" y="3" width="18" height="7" rx="2"/><rect x="3" y="14" width="18" height="7" rx="2"/><path d="M7 6.5h.01M7 17.5h.01M12 6.5h5m-5 11h5"/>'
};
const labels = {up: "Healthy", down: "Unavailable", pending: "Retrying", unknown: "Unknown", maintenance: "Maintenance", paused: "Paused"};
const groups = ["Social & publishing", "Home & media", "Tools & monitoring", "Games", "Infrastructure"];
const $ = selector => document.querySelector(selector);
const search = $("#search");
let data = {services: []};
let category = "";
let issues = false;
let refreshing = false;
let warning = "";
const repo = "https://github.com/LisaScheers/Forge";

function node(tag, className, text) {
  const item = document.createElement(tag);
  if (className) item.className = className;
  if (text !== undefined) item.textContent = text;
  return item;
}

function icon(name) {
  const item = node("span", "icon");
  item.setAttribute("aria-hidden", "true");
  // SVG paths are local constants, never interpolated API content.
  item.innerHTML = '<svg viewBox="0 0 24 24">' + (icons[name] || icons.server) + '</svg>';
  return item;
}

function badge(value, label) {
  const item = node("span", "status " + value);
  item.append(node("i", "dot"), label || labels[value] || "Unknown");
  return item;
}

function age(timestamp) {
  if (!timestamp) return "Never";
  const seconds = Math.max(0, Math.floor(Date.now()/1000 - timestamp));
  if (seconds < 60) return "Just now";
  if (seconds < 3600) return Math.floor(seconds/60) + "m ago";
  if (seconds < 86400) return Math.floor(seconds/3600) + "h ago";
  return Math.floor(seconds/86400) + "d ago";
}

function stamp(timestamp) {
  const item = node("time", "", age(timestamp));
  if (timestamp) {
    const date = new Date(timestamp*1000);
    item.dateTime = date.toISOString();
    item.title = date.toLocaleString();
  }
  return item;
}

function card(service) {
  const item = node("article", "service");
  item.dataset.key = service.id;
  const title = node("h3");
  const link = node(service.url ? "a" : "div", "launch");
  if (service.url) link.href = service.url;
  link.append(icon(service.icon), node("span", "", service.name));
  if (service.url) link.append(node("span", "arrow", "↗"));
  title.append(link);
  item.append(title);
  if (service.group !== "Infrastructure") item.append(node("p", "", service.description));
  if (service.connection) {
    const copy = node("button", "copy", service.connection + " ⧉");
    copy.setAttribute("aria-label", "Copy address " + service.connection);
    copy.onclick = async () => {
      try {
        await navigator.clipboard.writeText(service.connection);
        copy.textContent = "Address copied";
        setTimeout(() => {copy.textContent = service.connection + " ⧉";}, 1800);
      } catch {
        copy.textContent = service.connection;
        const selection = getSelection();
        selection.selectAllChildren(copy);
      }
    };
    item.append(copy);
  }
  const access = node("span", "access", service.network || (service.local ? "Home / Tailscale" : service.public ? "Public" : "Private"));
  const summary = node(service.checks.length ? "summary" : "div", "health");
  summary.append(badge(service.status), access);
  if (service.checks.length) {
    const details = node("details");
    summary.setAttribute("aria-label", service.name + " · " + labels[service.status] + " · Check details");
    details.append(summary);
    for (const check of service.checks) {
      const row = node("div", "check");
      const name = node("div", "", check.name);
      const note = node("small", "", check.kind + " · ");
      note.append(stamp(check.checked));
      if (check.latency != null) note.append(" · " + check.latency + " ms");
      name.append(note);
      row.append(name, badge(check.status));
      details.append(row);
    }
    item.append(details);
  } else item.append(summary);
  return item;
}

function replaceList(container, fragment) {
  // Preserve disclosures and keyboard focus across automatic refreshes.
  const key = document.activeElement.closest("[data-key]")?.dataset.key;
  const targets = "a, button, summary";
  const index = key ? [...document.activeElement.closest("[data-key]").querySelectorAll(targets)].indexOf(document.activeElement) : -1;
  const expanded = new Set([...container.querySelectorAll("details[open]")].map(d => d.closest("[data-key]").dataset.key));
  container.replaceChildren(fragment);
  for (const item of container.querySelectorAll("[data-key]")) {
    if (expanded.has(item.dataset.key)) {
      const details = item.matches("details") ? item : item.querySelector("details");
      if (details) details.open = true;
    }
    if (key === item.dataset.key) item.querySelectorAll(targets)[index]?.focus({preventScroll:true});
  }
}

function showServices() {
  const services = data.services;
  const query = search.value.toLowerCase().trim();
  const matches = services.filter(s => (!issues || s.status !== "up") &&
    [s.name, s.description, s.group, s.connection, s.url, ...s.checks.map(c=>c.name)].join(" ").toLowerCase().includes(query));
  const options = ["", ...groups.filter(group => services.some(s => s.group === group))];
  if (!options.includes(category)) category = "";
  const filters = $(".filters");
  if (filters.childElementCount !== options.length || options.some((g,i)=>filters.children[i]?.dataset.group !== g)) {
    $("#category").replaceChildren(...options.map(group => new Option(group || "All services", group)));
    filters.replaceChildren(...options.map(group => {
      const button = node("button", "", group || "All");
      button.dataset.group = group;
      button.onclick = () => { category = group; showServices(); };
      return button;
    }));
  }
  $("#category").value = category;
  for (const button of filters.children) button.setAttribute("aria-pressed", String(button.dataset.group === category));
  $("#issues").setAttribute("aria-pressed", String(issues));
  $("#issues span").textContent = services.filter(s => s.status !== "up").length;
  $(".toolbar").hidden = !data.user;
  const fragment = document.createDocumentFragment();
  for (const group of groups) {
    if (category && category !== group) continue;
    const entries = matches.filter(s => s.group === group);
    if (!entries.length) continue;
    const section = node("section", "group");
    section.dataset.group = group;
    const heading = node("h2", "", group);
    heading.append(node("span", "", entries.length));
    const grid = node("div", "grid");
    for (const entry of entries) grid.append(card(entry));
    section.append(heading, grid);
    fragment.append(section);
  }
  if (!fragment.childElementCount) {
    const empty = node("div", "empty");
    empty.append(node("h2","", !services.length ? "Waiting for services" : issues && !query && !category ? "All services healthy" : "No matches"));
    if (services.length) {
      const reset = node("button", "", "Show all services");
      reset.onclick = () => { category = ""; issues = false; search.value = ""; showServices(); search.focus(); };
      empty.append(reset);
    }
    fragment.append(empty);
  }
  replaceList($("#catalog"), fragment);
}

function revision(sha) {
  if (!sha) return node("span", "muted", "—");
  if (!/^[a-f0-9]{40}$/.test(sha)) return node("span", "", "Local build");
  const link = node("a", "sha", sha.slice(0,8));
  link.href = repo + "/commit/" + sha;
  link.title = sha;
  return link;
}

const states = {
  held: ["maintenance","On hold"], maintenance: ["maintenance","Maintenance"],
  failed: ["down","Updater error"], disabled: ["paused","Updates off"],
  pending: ["pending","Awaiting approval"], unknown: ["unknown","Updater unknown"]
};

function machineState(machine, release) {
  const r = machine.report;
  if (!machine.active) return ["paused","Inactive"];
  if (!r) return ["unknown","No report"];
  if (machine.stale) return ["unknown","Last known"];
  if (states[r.state]) return states[r.state];
  if (!r.generation) return ["pending","Check profile"];
  if (r.state === "manual") return ["manual","Manual"];
  if (r.revision === "uncommitted") return ["manual","Local build"];
  if (!release) return ["unknown","Release unknown"];
  return r.revision === release ? ["up","Up to date"] : ["pending","Different revision"];
}

function showMachines() {
  const {machines, release} = data.fleet;
  const fragment = document.createDocumentFragment();
  const header = node("div","columns headings");
  for (const text of ["Machine","Running revision","Generation","Update status","Last report"]) header.append(node("span","",text));
  fragment.append(header);
  for (const machine of machines) {
    const r = machine.report;
    const name = machine.name[0].toUpperCase()+machine.name.slice(1);
    const item = node(r ? "details" : "div", "machine");
    item.dataset.key = machine.name;
    const row = node(r ? "summary" : "div", "columns");
    const title = node("strong","",name);
    title.append(node("small","",machine.system));
    const rev = node("span","revision",r && r.revision !== "uncommitted" ? r.revision.slice(0,8) : r ? "Local build" : "—");
    const gen = node("span","generation",r?.generation ? "#"+r.generation : "—");
    const state = node("span","state");
    state.append(badge(...machineState(machine,release)));
    if (r?.reboot) state.append(node("small","","Reboot needed"));
    row.append(title,rev,gen,state,stamp(r?.seen));
    item.append(row);
    if (r) {
      const body = node("div","history");
      const note = node("p");
      note.append(machine.stale ? "Report overdue. Last seen " : "Reported ", new Date(r.seen*1000).toLocaleString());
      if (!r.generation) note.append(". Running system could not be matched to the selected profile.");
      if (r.reboot === false) note.append(". Boot files match the running system.");
      body.append(note);
      if (release && release !== r.revision && /^[a-f0-9]{40}$/.test(r.revision)) {
        const compare = node("a","","Compare with approved release ↗");
        compare.href = repo + "/compare/" + r.revision + "..." + release;
        body.append(compare);
      }
      body.append(node("h3","","Recently observed systems"));
      for (const previous of r.history) {
        const entry = node("div", "event");
        entry.append(revision(previous.revision), node("span","",previous.generation ? "Generation "+previous.generation : "Unmatched profile"),
          node("span","","System "+previous.system.slice(0,8)),node("span","",new Date(previous.seen*1000).toLocaleString()));
        body.append(entry);
      }
      item.append(body);
    }
    fragment.append(item);
  }
  replaceList($("#machines"),fragment);
}

function render() {
  const privateView = Boolean(data.user);
  const deployed = privateView && data.fleet && location.hash === "#deployments";
  $("nav").hidden = !privateView;
  for (const tab of document.querySelectorAll("nav a")) {
    if (tab.hash === (deployed ? "#deployments" : "#services")) tab.setAttribute("aria-current","page");
    else tab.removeAttribute("aria-current");
  }
  $("#user").textContent = data.user || "";
  $("#auth").href = privateView ? "/outpost.goauthentik.io/sign_out" : "/login";
  $("#auth").textContent = privateView ? "Sign out" : "Sign in";
  const title = deployed ? "Deployments" : privateView ? "Services" : "Welcome home";
  $("#heading").textContent = title;
  document.title = title + " · Lisa’s home";
  $("#launcher").hidden = Boolean(deployed);
  $("#machines").hidden = !deployed;
  $(".search").hidden = Boolean(deployed);
  const total = data.services.length;
  const healthy = data.services.filter(s => s.status === "up").length;
  const subtitle = $("#subtitle");
  const notice = $("#notice");
  const now = Date.now()/1000;
  $("#updated").textContent = !deployed && data.generated ? "Updated " + age(data.generated).toLowerCase() : "Refresh";
  if (deployed) {
    subtitle.replaceChildren("Approved release  ");
    if (data.fleet.release) subtitle.append(revision(data.fleet.release));
    else subtitle.append("unavailable");
    const active = data.fleet.machines.filter(m => m.active);
    const fresh = active.filter(m => m.report && !m.stale);
    notice.textContent = fresh.length + " of " + active.length + " active machines reporting";
    showMachines();
  } else {
    subtitle.textContent = privateView ? "Expand a status to see its checks." : "Sign in to see all your services.";
    notice.textContent = !data.generated || now - data.generated > 120 ? "Status unavailable · links still work" :
      healthy === total ? "All "+total+" services healthy" : healthy+" of "+total+" services healthy";
    showServices();
    $("#machines").replaceChildren();
  }
  if (warning) notice.textContent = warning;
  notice.classList.toggle("warning",Boolean(warning) || (!deployed && healthy !== total));
}

async function request(route) {
  const response = await fetch(route, {credentials:"same-origin",cache:"no-store",redirect:"error",signal:AbortSignal.timeout(9000)});
  if (!response.ok) throw new Error(String(response.status));
  return response.json();
}

async function refresh() {
  if (refreshing) return;
  refreshing = true;
  $("#refresh").disabled = true;
  const previous = data.user;
  warning = "";
  try {
    const publicView = await request("/api/public");
    try {
      const view = await request("/api/private");
      data = view.user ? view : publicView;
    } catch (error) {
      data = publicView;
      if (!["401","403"].includes(error.message)) warning = "Could not verify sign-in. Showing public services.";
    }
  } catch {
    data = {services:data.services.filter(s=>s.public).map(s=>({...s,status:"unknown",checks:s.checks.map(c=>({...c,status:"unknown"}))}))};
    warning = "Could not refresh. Retrying shortly.";
  } finally {
    if (previous !== data.user) {
      issues = false;
      category = "";
      search.value = "";
      $("#catalog").replaceChildren();
      $("#machines").replaceChildren();
    }
    refreshing = false;
    $("#refresh").disabled = false;
    render();
  }
}

$("#category").onchange = event => { category = event.target.value; showServices(); };
$("#issues").onclick = () => { issues = !issues; showServices(); };
$("#refresh").onclick = refresh;
search.addEventListener("input",showServices);
search.addEventListener("keydown",event => {
  if (event.key === "Enter") $("#catalog .launch[href]")?.click();
});
document.addEventListener("keydown",event => {
  if (event.key === "/" && !event.metaKey && !event.ctrlKey && !event.altKey && !$(".search").hidden && document.activeElement !== search) {
    event.preventDefault();
    search.focus();
    search.select();
  }
});
window.addEventListener("hashchange",render);
document.addEventListener("visibilitychange",()=>{if(!document.hidden) refresh();});
window.addEventListener("pageshow",event=>{if(event.persisted) refresh();});
refresh();
setInterval(()=>{if(!document.hidden) refresh();},30000);
