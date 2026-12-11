// Videos play while on screen (never with Reduce Motion), the steps and templates switch on
// click or arrow keys, and Copy copies the MCP command.
(() => {
  const still = matchMedia("(prefers-reduced-motion: reduce)");

  const seen = new IntersectionObserver((entries) => {
    for (const e of entries) {
      const v = e.target;
      if (e.isIntersecting && !still.matches) v.play().catch(() => {});
      else v.pause();
    }
  }, { threshold: 0.25 });
  document.querySelectorAll("video[data-auto]").forEach((v) => seen.observe(v));

  // A row of tabs: one selected, arrow keys move between them.
  function tabs(list, select) {
    const items = [...list.querySelectorAll('[role="tab"]')];
    items.forEach((tab, i) => {
      tab.tabIndex = tab.getAttribute("aria-selected") === "true" ? 0 : -1;
      tab.addEventListener("click", () => pick(i));
      tab.addEventListener("keydown", (e) => {
        const step = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[e.key];
        if (!step) return;
        e.preventDefault();
        const next = (i + step + items.length) % items.length;
        pick(next);
        items[next].focus();
      });
    });
    function pick(i) {
      items.forEach((t, j) => {
        t.setAttribute("aria-selected", String(i === j));
        t.tabIndex = i === j ? 0 : -1;
      });
      select(items[i]);
    }
  }

  const steps = document.querySelector(".steps");
  const shot = document.querySelector("[data-step-img]");
  if (steps && shot) {
    tabs(steps, (tab) => {
      if (shot.getAttribute("src") === tab.dataset.src) return;
      const next = new Image();
      next.src = tab.dataset.src;
      shot.classList.add("swap");
      const show = () => {
        shot.src = tab.dataset.src;
        shot.alt = tab.dataset.alt;
        shot.classList.remove("swap");
      };
      (still.matches ? Promise.resolve() : new Promise((r) => setTimeout(r, 180)))
        .then(() => next.decode().catch(() => {}))
        .then(show);
    });
  }

  const list = document.querySelector(".tpl-list");
  const stage = document.querySelector("[data-tpl]");
  const note = document.querySelector(".tpl-note");
  if (list && stage) {
    tabs(list, (tab) => {
      stage.poster = tab.dataset.poster;
      stage.src = tab.dataset.src;
      note.textContent = tab.dataset.note;
      if (!still.matches) stage.play().catch(() => {});
    });
  }

  document.querySelectorAll("[data-copy]").forEach((button) => {
    button.addEventListener("click", async () => {
      const text = document.getElementById(button.dataset.copy).textContent;
      try {
        await navigator.clipboard.writeText(text);
        button.textContent = "Copied";
      } catch {
        button.textContent = "Select and copy";
      }
      setTimeout(() => { button.textContent = "Copy"; }, 1600);
    });
  });
})();
