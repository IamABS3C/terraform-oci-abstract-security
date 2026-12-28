(() => {
  const base = document.documentElement.dataset.base;
  document.querySelectorAll(".code").forEach(box => {
    const b = document.createElement("button");
    b.className = "copy"; b.type = "button"; b.textContent = "Copy";
    b.onclick = async () => {
      try { await navigator.clipboard.writeText(box.querySelector("pre").innerText); b.textContent = "Copied"; }
      catch { b.textContent = "Select and copy"; }
      setTimeout(() => (b.textContent = "Copy"), 1600);
    };
    box.append(b);
  });
  // One way of running the setup: chosen once, kept on every page, and named in the address (?way=form).
  const groups = [...document.querySelectorAll(".ways")];
  const names = { guided: "Guided setup", form: "Form", terraform: "Terraform" };
  const keep = v => { try { return v ? localStorage.setItem("way", v) : localStorage.getItem("way"); } catch { return null; } };
  const show = way => {
    groups.forEach(g => {
      const panels = [...g.querySelectorAll(".way")], mine = panels.find(p => p.dataset.way === way) || panels[0];
      panels.forEach(p => p === mine ? p.removeAttribute("hidden") : p.setAttribute("hidden", "until-found"));
    });
    document.querySelectorAll(".waytabs [role=tab]").forEach(t => { const on = t.dataset.way === way; t.setAttribute("aria-selected", on); t.tabIndex = on ? 0 : -1; });
    document.querySelectorAll(".toc [data-way]").forEach(a => (a.hidden = a.dataset.way !== way));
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
    if (names[asked]) keep(asked);
    show(names[asked] ? asked : names[keep()] ? keep() : "guided");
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
