(() => {
  const base = document.documentElement.dataset.base, main = document.querySelector("main");
  const el = (tag, props = {}, ...kids) => { const n = Object.assign(document.createElement(tag), props); n.append(...kids); return n; };
  const store = {
    get(k) { try { return JSON.parse(localStorage.getItem(k)); } catch { return null; } },
    set(k, v) { try { localStorage.setItem(k, JSON.stringify(v)); } catch { /* private window: works until the page closes */ } },
  };
  document.documentElement.classList.add("on");
  const copies = root => root.querySelectorAll(".code").forEach(box => {
    const b = document.createElement("button");
    b.className = "copy"; b.type = "button"; b.textContent = "Copy";
    b.onclick = async () => {
      try { await navigator.clipboard.writeText(box.querySelector("pre").innerText); b.textContent = "Copied"; }
      catch { b.textContent = "Select and copy"; }
      setTimeout(() => (b.textContent = "Copy"), 1600);
    };
    box.append(b);
  });
  copies(document);
  // One way of running the setup, and one way for Fusion to sign Abstract in: chosen once, kept on every page, and named in the address (?way=form).
  const groups = [...document.querySelectorAll(".ways")];
  const names = { guided: "Guided setup", form: "Form", terraform: "Terraform", basic: "User and password", oauth: "OAuth 2.0" };
  const here0 = [...new Set([...document.querySelectorAll(".way")].map(p => p.dataset.way))], slot = here0.includes("basic") ? "auth" : "way";
  const keep = v => { try { return v ? localStorage.setItem(slot, v) : localStorage.getItem(slot); } catch { return null; } };
  const show = way => {
    groups.forEach(g => {
      const panels = [...g.querySelectorAll(".way")], mine = panels.find(p => p.dataset.way === way) || panels[0];
      panels.forEach(p => p === mine ? p.removeAttribute("hidden") : p.setAttribute("hidden", "until-found"));
    });
    document.querySelectorAll(".waytabs [role=tab]").forEach(t => { const on = t.dataset.way === way; t.setAttribute("aria-selected", on); t.tabIndex = on ? 0 : -1; });
    document.querySelectorAll(".toc [data-way]").forEach(a => (a.hidden = a.dataset.way !== way));
    dispatchEvent(new Event("way"));
  };
  const pick = way => { keep(way); const u = new URL(location); u.searchParams.set("way", way); history.replaceState(null, "", u); show(way); };
  if (groups.length) {
    document.documentElement.classList.add("js");
    // One row of tabs. A page with several groups gets it at the top, and it rules all of them.
    const all = [...document.querySelectorAll(".way")], bar = document.createElement("div"), h2 = document.querySelector("main h2");
    bar.className = "waytabs"; bar.setAttribute("role", "tablist"); bar.setAttribute("aria-label", "Way of running it");
    all.forEach((p, n) => {
      p.id ||= `way-${n}`; p.setAttribute("role", "tabpanel"); p.setAttribute("aria-labelledby", `tab-${p.dataset.way}`);
      p.addEventListener("beforematch", () => pick(p.dataset.way));
    });
    for (const way of new Set(all.map(p => p.dataset.way))) {
      const t = document.createElement("button");
      Object.assign(t, { type: "button", id: `tab-${way}`, textContent: names[way] });
      t.dataset.way = way; t.setAttribute("role", "tab");
      t.setAttribute("aria-controls", all.filter(p => p.dataset.way === way).map(p => p.id).join(" "));
      t.onclick = () => { const y = t.getBoundingClientRect().top; pick(way); scrollBy(0, t.getBoundingClientRect().top - y); };
      bar.append(t);
    }
    bar.onkeydown = e => {
      const d = { ArrowRight: 1, ArrowLeft: -1 }[e.key], tabs = [...bar.children];
      if (!d) return;
      const t = tabs[(tabs.indexOf(document.activeElement) + d + tabs.length) % tabs.length];
      t.click(); t.focus();
    };
    if (groups.length > 1) { bar.classList.add("all"); h2.before(bar); } else groups[0].prepend(bar);
    const asked = new URLSearchParams(location.search).get("way");
    if (here0.includes(asked)) keep(asked);
    show(here0.includes(asked) ? asked : here0.includes(keep()) ? keep() : here0[0]);
  }
  // A link to a heading inside another way, or inside a closed box, opens it first.
  const reveal = () => {
    const t = location.hash && document.getElementById(decodeURIComponent(location.hash.slice(1)));
    if (!t) return;
    const way = t.closest(".way"), box = t.closest("details");
    if (way && way.hasAttribute("hidden")) pick(way.dataset.way);
    if (box) box.open = true;
    if (way || box) t.scrollIntoView();
  };
  addEventListener("hashchange", reveal);
  reveal();

  // Progress: every section of a step can be ticked. It stays in this browser.
  const page = document.body.dataset.page, kept = store.get("done") || {};
  const marks = () => document.querySelectorAll(".steps li").forEach(li => {
    const d = kept[li.dataset.page];
    li.classList.toggle("full", !!d && d.of > 0 && d.ids.length >= d.of);
  });
  if (document.body.classList.contains("track")) {
    const mine = (kept[page] ||= { ids: [], of: 0 }), bar = el("div", { className: "progress" }), text = el("span"), fill = el("i"), clear = el("button", { type: "button", textContent: "Clear ticks" });
    // Numbered steps carry the ticks; a page without them has one tick for each section.
    const steps = main.querySelectorAll(".step h3.sh");
    const boxes = [...(steps.length ? steps : main.querySelectorAll("h2"))].map(h => {
      const id = h.id || h.closest("[id]").id, box = el("input", { type: "checkbox", checked: mine.ids.includes(id) });
      const tick = el("label", { className: "tick" }, box, "Done");
      box.setAttribute("aria-label", "Done: " + h.textContent);
      h.classList.add("ticked"); h.append(tick);
      box.onchange = () => { mine.ids = mine.ids.filter(x => x !== id); if (box.checked) mine.ids.push(id); count(); };
      return { h, id, box };
    });
    const count = () => {
      const seen = boxes.filter(b => !b.h.closest(".way[hidden]")), done = seen.filter(b => b.box.checked).length;
      mine.of = seen.length;
      const all = mine.ids; mine.ids = all.filter(x => seen.some(b => b.id === x));
      text.textContent = `${done} of ${seen.length} done on this page`; fill.style.width = `${seen.length ? 100 * done / seen.length : 0}%`; clear.hidden = !done;
      if (all.length || kept[page].ids.length) store.set("done", kept);
      marks();
    };
    clear.onclick = () => { boxes.forEach(b => (b.box.checked = false)); mine.ids = []; store.set("done", kept); count(); };
    bar.append(text, el("b", {}, fill), clear);
    (main.querySelector(".lede") || main.querySelector("h1")).after(bar);
    addEventListener("way", count);
    count();
  }
  marks();
  const resume = document.querySelector("[data-resume]"), order = ["prepare", "run", "apply", "check", "finish"].map(n => `start/${n}.html`);
  const stopped = resume && order.find(p => !(kept[p] && kept[p].of && kept[p].ids.length >= kept[p].of));
  if (resume && order.some(p => kept[p] && kept[p].ids.length)) {
    if (stopped) { resume.href = base + stopped; resume.textContent = `Continue at step ${order.indexOf(stopped) + 1}`; }
    else resume.textContent = "Open the setup again";
  }

  // Values that are not secret: typed once, shown in the commands on every page.
  const values = store.get("values") || {}, clean = v => v.trim().replace(/[^\w .:/@,=-]/g, "");
  const spots = [];
  document.querySelectorAll("pre").forEach(p => {
    const w = document.createTreeWalker(p, NodeFilter.SHOW_TEXT), nodes = [];
    while (w.nextNode()) nodes.push(w.currentNode);
    for (const n of nodes) {
      const parts = n.data.split(/(<[a-z][a-z-]+>)/);
      if (parts.length < 2) continue;
      n.replaceWith(...parts.map(t => {
        if (!/^<[a-z][a-z-]+>$/.test(t)) return t;
        const s = el("span", { className: "spot", textContent: t });
        spots.push([s, t.slice(1, -1), t]);
        return s;
      }));
    }
  });
  const pour = () => spots.forEach(([s, k, was]) => { s.textContent = values[k] || was; s.classList.toggle("filled", !!values[k]); });
  document.querySelectorAll("[data-fill]").forEach(i => {
    i.closest(".fill").hidden = false; i.value = values[i.dataset.fill] || "";
    i.oninput = () => {
      let v = clean(i.value);
      if (i.dataset.fill === "fusion-base-url") v = v.replace(/^(https:\/\/[^/]+).*$/, "$1");
      if (v) values[i.dataset.fill] = v; else delete values[i.dataset.fill];
      store.set("values", values); pour();
    };
  });
  pour();

  // Pictures and diagrams open large, with the others of the page beside them.
  const shots = [...main.querySelectorAll("figure img, img.dia")];
  if (shots.length && window.HTMLDialogElement) {
    const img = el("img"), cap = el("p"), close = el("button", { type: "button", textContent: "Close" }), prev = el("button", { type: "button", textContent: "Previous" }), next = el("button", { type: "button", textContent: "Next" });
    const dlg = el("dialog", { className: "big" }, el("div", { className: "row" }, cap, prev, next, close), img);
    dlg.setAttribute("aria-label", "Picture"); document.body.append(dlg);
    let at = 0;
    const seen = () => shots.filter(i => i.offsetParent);
    const put = n => {
      const list = seen(); at = (n + list.length) % list.length;
      img.src = list[at].src; img.alt = list[at].alt;
      cap.textContent = list[at].closest("figure")?.querySelector("figcaption")?.textContent || list[at].alt;
      prev.hidden = next.hidden = list.length < 2;
    };
    prev.onclick = () => put(at - 1); next.onclick = () => put(at + 1); close.onclick = () => dlg.close();
    dlg.onclick = e => { if (e.target === dlg) dlg.close(); };
    dlg.onkeydown = e => { if (e.key === "ArrowLeft") put(at - 1); if (e.key === "ArrowRight") put(at + 1); };
    shots.forEach(i => {
      const a = i.closest("a") || el("a", { href: i.src });
      if (!a.contains(i)) { i.replaceWith(a); a.append(i); }
      a.classList.add("zoom"); a.title = "Open large";
      a.addEventListener("click", e => { if (e.metaKey || e.ctrlKey || e.shiftKey) return; e.preventDefault(); put(seen().indexOf(i)); dlg.showModal(); });
    });
  }

  // Long tables, and every table of a page about problems, get one box that keeps the matching rows.
  const sift = (tables, before, label) => {
    const box = el("input", { type: "search", placeholder: label }), note = el("small"), wrap = el("div", { className: "sift" }, box, note);
    box.setAttribute("aria-label", label); note.setAttribute("aria-live", "polite");
    const rows = tables.flatMap(t => [...t.querySelectorAll("tbody tr")]);
    box.oninput = () => {
      const words = box.value.toLowerCase().split(/\s+/).filter(Boolean);
      let n = 0;
      rows.forEach(r => { const hit = words.every(w => r.textContent.toLowerCase().includes(w)); r.hidden = !hit; n += hit; });
      tables.forEach(t => (t.closest(".tbl").hidden = words.length > 0 && ![...t.querySelectorAll("tbody tr")].some(r => !r.hidden)));
      note.textContent = words.length ? (n ? `${n} of ${rows.length} rows` : "Nothing matches. Try one word") : "";
    };
    before.before(wrap);
  };
  const tables = [...main.querySelectorAll(".tbl table")];
  if (/troubleshooting/.test(page) && tables.length) sift(tables, main.querySelector("h2"), "Type what you see, for example 403 or no events");
  else tables.filter(t => t.querySelectorAll("tbody tr").length >= 14).forEach(t => sift([t], t.closest(".tbl"), "Filter this table"));

  // The planner on the front page: answers in, the path and the exact settings out.
  const form = document.querySelector(".planner");
  if (form) {
    const data = JSON.parse(document.querySelector(".plandata").textContent), out = form.querySelector(".plan"), was = store.get("plan");
    const chosen = q => [...form.querySelectorAll(`[name=${q}]:checked`)].map(i => i.value), link = (to, t) => el("a", { href: base + to, textContent: t });
    if (was) form.querySelectorAll("input").forEach(i => { if (was[i.name]) i.checked = was[i.name].includes(i.value); });
    const draw = () => {
      const a = Object.fromEntries([...form.querySelectorAll("fieldset")].map(f => [f.dataset.q, chosen(f.dataset.q)]));
      store.set("plan", a);
      form.querySelectorAll("[data-needs]").forEach(f => (f.hidden = !a.what.includes(f.dataset.needs)));
      out.replaceChildren();
      if (!a.what.length) { out.append(el("p", { textContent: "Choose at least one thing to connect." })); return; }
      if (a.what.includes("oci")) {
        const way = a.way[0], on = Object.keys(data.settings).filter(k => a[k.split("=")[0]].includes(k.split("=")[1])).map(k => data.settings[k]);
        const vars = Object.assign({}, ...on.map(x => x.form)), byKey = a.key[0] === "yes", list = el("ol"), q = "?way=" + way;
        const add = (to, t, more) => list.append(el("li", {}, link(to, t), more ? ". " + more : ""));
        add("start/prepare.html", "Prepare", byKey ? "Vendor Account ID, an API key that expires in a day, and a shared mailbox" : "A shared mailbox. No value from Abstract is needed yet");
        add("start/run.html" + q, "Run the setup", { guided: "Give the answers below", form: "Open the form with the button below", terraform: "Use the lines below" }[way]);
        add("start/apply.html" + q, "Plan and apply", "Read the plan first");
        if (!byKey) add("start/check.html#create-the-configuration-from-the-sheet", "Create the configuration from the sheet");
        add("start/check.html" + q, "Route and check");
        add("start/finish.html" + q, "Finish", a.extra.includes("alarms") ? "Confirm the alarm mail there" : "");
        if (a.regions[0] === "several") add("operate/change.html#another-region", "Run it once more for each other region", "Audit already comes from every region");
        out.append(el("h3", { textContent: "Your path for Oracle Cloud Infrastructure" }), list);
        if (way === "guided") {
          const t = el("table", {}, el("thead", {}, el("tr", {}, el("th", { textContent: "It asks" }), el("th", { textContent: "Answer" }))), el("tbody", {}, ...on.map(x => el("tr", {}, el("td", { textContent: x.ask }), el("td", { textContent: x.answer })))));
          out.append(el("div", { className: "tbl" }, t));
          if (!a.extra.includes("alarms")) out.append(el("p", { textContent: "Press Enter at the other questions, except the region, the compartment for the log groups and the shared mailbox." }));
          else out.append(el("p", { textContent: "Also check the region, the compartment for the log groups and the shared mailbox. Press Enter at the rest." }));
        } else if (way === "form") {
          const b = el("a", { href: `${data.button}&zipUrlVariables=${encodeURIComponent(JSON.stringify(vars))}`, rel: "noopener" }, el("img", { src: data.image, alt: "Deploy to Oracle Cloud, with your answers filled in" }));
          const still = ["step 1: account and API key", "step 2: region and compartment", "step 7: the shared mailbox"]; if (!byKey) still[0] = "step 2: region and compartment", still.splice(1, 1);
          if (vars.create_alarms) still.splice(-1, 0, "step 6: the address for alarms");
          out.append(el("div", { className: "deploy" }, b, el("span", { textContent: `Opens the form with these answers filled in. You still fill in ${still.join(", ")}. Check step 3 before you go on.` })));
        } else {
          const lines = Object.entries(vars).map(([k, v]) => `${k} = ${typeof v === "string" ? `"${v}"` : v}`);
          if (vars.create_alarms) lines.push('alert_emails_csv = "<your team\'s address>"');
          out.append(el("p", { textContent: "Set these in terraform.tfvars, beside your tenancy, region, compartment and mailbox:" }), el("div", { className: "code" }, el("pre", { textContent: lines.join("\n") })));
        }
      }
      if (a.what.includes("fusion")) {
        const list = el("ol");
        for (const [to, t, more] of [["fusion/overview.html", "See what arrives, and what does not", ""], ["fusion/audit.html", "Turn on auditing in Fusion", "It is off by default"], ["fusion/access.html", "Give Abstract read access", ""], ["fusion/test.html", "Test the access", "One command"], ["fusion/connect.html", "Connect it in Abstract", ""], ["fusion/check.html", "Route and check", ""]])
          list.append(el("li", {}, link(to, t), more ? ". " + more : ""));
        out.append(el("h3", { textContent: "Your path for Fusion Cloud Applications" }), list);
        if (!a.what.includes("oci")) out.append(el("p", { textContent: "Fusion sign-ins are in OCI Audit, so connect the OCI tenancy as well to see them." }));
      }
      copies(out);
    };
    form.hidden = false; form.onchange = e => {
      if (e.target.name === "way") try { localStorage.setItem("way", e.target.value); } catch { /* nothing to keep */ }
      draw();
    };
    draw();
  }

  const side = document.querySelector(".side"), menu = document.querySelector(".menu");
  menu.onclick = () => menu.setAttribute("aria-expanded", side.classList.toggle("open"));
  const here = side.querySelector("[aria-current]");
  if (here && here.offsetTop > side.clientHeight - 80) side.scrollTop = here.offsetTop - 160;

  const box = document.querySelector(".find input"), out = document.querySelector(".hits");
  let index, on = -1;
  const load = () => (index ??= fetch(base + "search.json").then(r => r.json()));
  box.onfocus = load;
  box.oninput = async () => {
    const words = box.value.toLowerCase().split(/\s+/).filter(Boolean), rows = await load();
    on = -1; out.replaceChildren(); out.hidden = !words.length;
    if (!words.length) return;
    const found = rows.map(r => {
      const t = r.t.toLowerCase(), all = t + " " + r.p.toLowerCase() + " " + r.x.toLowerCase();
      const k = (r.k || "").toLowerCase();
      return words.every(w => all.includes(w) || k.includes(w)) ? [words.filter(w => t.includes(w)).length + 2 * words.filter(w => k.includes(w)).length + (t.startsWith(words.join(" ")) ? 5 : 0), r] : null;
    }).filter(Boolean).sort((a, b) => b[0] - a[0]).slice(0, 12);
    for (const [, r] of found) {
      const a = document.createElement("a"), s = document.createElement("small");
      a.href = base + r.u; a.textContent = r.t; s.textContent = r.p; a.append(s); out.append(a);
    }
    if (!found.length) { const p = document.createElement("p"); p.textContent = "Nothing found. Try one word, such as policy or Vault."; out.append(p); }
  };
  box.onkeydown = e => {
    const links = [...out.querySelectorAll("a")];
    if (e.key === "Escape") { out.hidden = true; return; }
    if (out.hidden) return;
    if (e.key === "Enter" && links.length) { links[Math.max(on, 0)].click(); return; }
    if (e.key !== "ArrowDown" && e.key !== "ArrowUp" || !links.length) return;
    e.preventDefault();
    on = (on + (e.key === "ArrowDown" ? 1 : -1) + links.length) % links.length;
    links.forEach((a, i) => a.classList.toggle("on", i === on));
    links[on].scrollIntoView({ block: "nearest" });
  };
  document.addEventListener("click", e => { if (!e.target.closest(".find")) out.hidden = true; });
})();
