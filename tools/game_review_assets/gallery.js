"use strict";
(() => {
  const box = document.getElementById("lightbox");
  const image = document.getElementById("lightbox-image");
  const stage = box.querySelector(".lightbox-stage");
  const title = document.getElementById("lightbox-title");
  const meta = document.getElementById("lightbox-meta");
  const zoom = document.getElementById("lightbox-zoom");
  const download = document.getElementById("lightbox-download");
  const links = [...document.querySelectorAll("a[data-lightbox]")];
  let current = 0;
  let active = [];
  let trigger = null;

  function resetZoom() {
    stage.classList.remove("zoomed");
    zoom.setAttribute("aria-pressed", "false");
    stage.scrollTo(0, 0);
  }

  function show(index) {
    current = (index + active.length) % active.length;
    const link = active[current];
    resetZoom();
    image.removeAttribute("src");
    image.alt = link.dataset.title;
    title.textContent = link.dataset.title;
    meta.textContent = `${link.dataset.width} × ${link.dataset.height} · ${current + 1} / ${active.length}`;
    image.width = Number(link.dataset.width);
    image.height = Number(link.dataset.height);
    image.src = link.href;
    download.href = link.href;
    download.download = new URL(link.href).pathname.split("/").pop();
  }

  links.forEach(link => link.addEventListener("click", event => {
    if (event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return;
    event.preventDefault();
    trigger = link;
    active = links.filter(item => !item.closest("[hidden]"));
    show(active.indexOf(link));
    box.showModal();
    document.body.classList.add("lightbox-open");
  }));
  document.getElementById("lightbox-close").addEventListener("click", () => box.close());
  document.getElementById("lightbox-prev").addEventListener("click", () => show(current - 1));
  document.getElementById("lightbox-next").addEventListener("click", () => show(current + 1));
  zoom.addEventListener("click", () => {
    const enabled = stage.classList.toggle("zoomed");
    zoom.setAttribute("aria-pressed", String(enabled));
    stage.scrollTo(0, 0);
  });
  box.addEventListener("keydown", event => {
    if (event.key === "ArrowLeft" || event.key === "ArrowRight") {
      event.preventDefault();
      show(current + (event.key === "ArrowLeft" ? -1 : 1));
    }
  });
  box.addEventListener("close", () => {
    document.body.classList.remove("lightbox-open");
    image.removeAttribute("src");
    resetZoom();
    if (trigger) trigger.focus({ preventScroll: true });
  });

  const filters = [...document.querySelectorAll("[data-pet-filter]")];
  const portraits = [...document.querySelectorAll("[data-pet-tags]")];
  filters.forEach(button => button.addEventListener("click", () => {
    const key = button.dataset.petFilter;
    filters.forEach(item => item.setAttribute("aria-pressed", String(item === button)));
    portraits.forEach(card => {
      card.hidden = key !== "all" && !card.dataset.petTags.split(" ").includes(key);
    });
    document.querySelector(".filter-status").textContent = `${button.textContent} · ${portraits.filter(card => !card.hidden).length} 张立绘`;
  }));
  document.querySelectorAll("video").forEach(video => {
    video.muted = true;
    video.addEventListener("play", () => {
      document.querySelectorAll("video").forEach(other => { if (other !== video) other.pause(); });
    });
  });
})();
