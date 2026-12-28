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
    document.querySelector(".filter-status").textContent = `${button.textContent} · ${portraits.filter(card => !card.hidden).length} 张图`;
  }));
  document.querySelectorAll("video").forEach(video => {
    video.muted = true;
    video.addEventListener("play", () => {
      document.querySelectorAll("video").forEach(other => { if (other !== video) other.pause(); });
    });
  });
})();

(() => {
  const tour = document.querySelector(".tour");
  if (!tour) return;
  const reels = JSON.parse(tour.querySelector("#tour-reels").textContent);
  const player = tour.querySelector("#tour-player");
  const roster = [...tour.querySelectorAll("[data-tour-pet]")];
  const search = tour.querySelector("#tour-search");
  const mobile = tour.querySelector(".tour-mobile");
  const scrub = tour.querySelector(".tour-scrub");
  const kinds = [...tour.querySelectorAll("[data-tour-kind]")];
  const steps = [...tour.querySelectorAll("[data-tour-step]")];
  const menu = tour.querySelector(".tour-chapters select");
  const seats = [...tour.querySelectorAll(".tour-seat")];
  const heading = tour.querySelector("[data-tour-title]");
  const context = tour.querySelector("#tour-context");
  const share = tour.querySelector(".tour-share");
  const positions = ["左", "中", "右"];
  const notes = {
    basic: "基础动作展示 · 画面从左到右对应下方三位伙伴。点击名字看原画。",
    growth: "幼体、初阶与 Lv.5 蜕变可共用立绘。体型和已学招式随成长变化。",
    branch: "Lv.12 正式进化 · 不同分支并列展示，不代表同一伙伴能连续换职。",
    variant: "特殊变异只改变外观，不额外增加属性。",
    skill: "代表招式演示 · 生活动作看工作对象，战斗动作看出手和接触，不以此计算收益或伤害。",
  };
  const lookup = new Map();
  reels.forEach((reel, group) => reel.pets.forEach((pet, slot) => {
    lookup.set(pet.id, { group, slot, reel, pet });
  }));
  let selected;
  let chapter = -1;
  let pending = null;
  let shareTimer;

  function timecode(seconds) {
    const digits = value => String(Math.floor(value)).padStart(2, "0");
    return digits(seconds / 60) + ":" + digits(seconds % 60);
  }

  function showChapter(index) {
    if (index === chapter) return;
    chapter = index;
    const { reel, pet, slot } = selected;
    const part = reel.chapters[index];
    heading.textContent = part?.title || "基础动作";
    context.textContent = part ? notes[part.kind] : "本组为基础动作实录，没有分章标记，可拖动进度条查看。";
    if (part?.kind === "basic" && reel.pets.some(item => item.id === "butterfly"))
      context.textContent = "普通蝴蝶专职生活，遇险避让，不展示攻击动作。";
    if (reel.historical) context.textContent = "历史实录 · 画面中的牛仍为旧版。" + context.textContent;
    seats.forEach((link, i) => {
      const companion = reel.pets[i];
      const label = part ? part.labels[i] : "查看原画";
      link.classList.toggle("is-current", i === slot);
      link.title = "查看" + companion.name + "的原画与分支";
      link.setAttribute("href", "art/pet/" + companion.id + ".html");
      const icon = link.querySelector("img");
      if (icon.getAttribute("src") !== companion.thumb) icon.setAttribute("src", companion.thumb);
      link.querySelector("b").textContent = positions[i] + " · " + companion.name;
      const prefix = companion.name + " · ";
      link.querySelector("span span").textContent = label.startsWith(prefix) ? label.slice(prefix.length) : label;
    });
    if (!part) return;
    kinds.forEach(button => button.setAttribute("aria-pressed", String(button.dataset.tourKind === part.kind)));
    menu.selectedIndex = index;
    steps[0].disabled = index === 0;
    steps[1].disabled = index === reel.chapters.length - 1;
    share.setAttribute("href", "?chapter=" + (index + 1) + "#tour-" + pet.id);
    share.textContent = "本章链接";
  }

  function updateLocation() {
    const url = new URL(location.href);
    if (selected.reel.chapters.length) url.searchParams.set("chapter", chapter + 1);
    else url.searchParams.delete("chapter");
    url.hash = "tour-" + selected.pet.id;
    if (location.protocol !== "file:") history.replaceState(null, "", url);
    return url.href;
  }

  // A deep link can request a frame before the browser has loaded metadata.
  // Keep only the latest seek so rapid switches cannot start an earlier reel.
  function seek() {
    if (pending === null || !player.readyState) return;
    player.currentTime = pending;
    pending = null;
  }
  player.addEventListener("loadedmetadata", seek);
  player.addEventListener("timeupdate", () => {
    if (pending !== null || player.seeking || !selected) return;
    const parts = selected.reel.chapters;
    let i = chapter;
    while (i > 0 && parts[i].start > player.currentTime) i--;
    while (i + 1 < parts.length && parts[i + 1].start <= player.currentTime) i++;
    showChapter(i);
  });

  function switchGroup({ group, reel }) {
    tour.querySelector("[data-tour-number]").textContent = String(group + 1).padStart(2, "0") + " / 09";
    tour.querySelector(".tour-download").setAttribute("href", reel.url);
    player.setAttribute("aria-label", reel.title);
    if (player.getAttribute("src") !== reel.url) {
      player.pause();
      player.preload = "none";
      player.poster = reel.poster;
      player.src = reel.url;
      player.load();
    }
    scrub.hidden = reel.chapters.length === 0;
    menu.replaceChildren(...reel.chapters.map(({ start, title }, index) =>
      new Option(timecode(start) + "  " + title, String(index))));
    kinds.forEach(button => {
      button.hidden = !reel.chapters.some(item => item.kind === button.dataset.tourKind);
    });
  }

  function choose(id, index, user = false) {
    const next = lookup.get(id);
    if (!next) return;
    const changed = selected?.reel !== next.reel;
    const parts = next.reel.chapters;
    // Stay on the same kind when comparing two groups of companions.
    if (index === undefined && changed) {
      const current = selected?.reel.chapters[chapter];
      index = current && parts.findIndex(item => item.kind === current.kind && item.title === current.title);
      if (index < 0) index = parts.findIndex(item => item.kind === current.kind);
    }
    selected = next;
    if (changed) switchGroup(next);
    const previous = chapter;
    chapter = -1;
    const target = index ?? (changed ? 0 : previous);
    showChapter(parts[target] ? target : 0);
    if (changed || index !== undefined) {
      const start = parts[chapter]?.start || 0;
      pending = (start > 0 || player.readyState > 0) ? start : null;
      if (pending !== null && !player.readyState) player.preload = "metadata";
      seek();
    }
    mobile.value = id;
    roster.forEach(link => {
      if (link.dataset.tourPet === id) link.setAttribute("aria-current", "true");
      else link.removeAttribute("aria-current");
      link.closest("li").classList.toggle("is-current", lookup.get(link.dataset.tourPet).group === next.group);
    });
    if (!user) return;
    updateLocation();
    player.play().catch(error => {
      if (error.name !== "AbortError") context.textContent = "请点视频中的播放键，或使用下载链接打开录像。";
    });
  }

  function followHash() {
    const fragment = location.hash.slice(1);
    const reel = reels.find(row => fragment === "play-" + row.id);
    const petId = reel ? reel.pets[0].id : fragment.replace(/^tour-/, "");
    if (!lookup.has(petId)) return;
    const number = Number(new URLSearchParams(location.search).get("chapter"));
    choose(petId, Number.isInteger(number) && number > 0 ? number - 1 : 0);
  }
  window.addEventListener("hashchange", followHash);
  followHash();
  if (!selected) choose(reels[0].pets[0].id);

  roster.forEach(link => link.addEventListener("click", event => {
    if (event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return;
    event.preventDefault();
    choose(link.dataset.tourPet, undefined, true);
  }));
  mobile.addEventListener("change", () => choose(mobile.value, undefined, true));
  search.addEventListener("input", () => {
    const query = search.value.trim().toLowerCase();
    let found = false;
    tour.querySelectorAll("#tour-list li").forEach(row => {
      let any = false;
      row.querySelectorAll("[data-tour-pet]").forEach(link => {
        const match = link.textContent.includes(query) || link.dataset.tourPet.includes(query);
        link.classList.toggle("is-muted", !match);
        any ||= match;
      });
      row.hidden = !any;
      found ||= any;
    });
    tour.querySelector(".tour-empty").hidden = found;
  });
  search.addEventListener("keydown", event => {
    if (event.key !== "Enter" || event.isComposing) return;
    const matches = roster.filter(link => !link.classList.contains("is-muted"));
    const match = matches.find(link => link.textContent === search.value.trim()) || matches[0];
    if (match) choose(match.dataset.tourPet, undefined, true);
  });
  menu.addEventListener("change", () => choose(selected.pet.id, menu.selectedIndex, true));
  kinds.forEach(button => button.addEventListener("click", () => {
    const index = selected.reel.chapters.findIndex(item => item.kind === button.dataset.tourKind);
    if (index >= 0) choose(selected.pet.id, index, true);
  }));
  steps.forEach(button => button.addEventListener("click", () => {
    choose(selected.pet.id, chapter + Number(button.dataset.tourStep), true);
  }));
  share.addEventListener("click", async event => {
    if (event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return;
    event.preventDefault();
    const target = updateLocation();
    try {
      await navigator.clipboard.writeText(target);
      share.textContent = "已复制";
    } catch {
      share.textContent = location.protocol === "file:" ? "右键复制链接" : "已更新地址栏";
    }
    clearTimeout(shareTimer);
    shareTimer = setTimeout(() => { share.textContent = "本章链接"; }, 2500);
  });
})();
