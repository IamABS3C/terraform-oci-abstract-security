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
      return words.every(w => all.includes(w)) ? [words.filter(w => t.includes(w)).length, r] : null;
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
