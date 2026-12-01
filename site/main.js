(function () {
  var root = document.documentElement;
  var titles = { en: "PRSS — your feeds, as a newspaper", zh: "PRSS — RSS，排成一份報紙" };
  function setLang(lang, remember) {
    root.setAttribute("data-lang", lang);
    root.lang = lang === "zh" ? "zh-Hant-TW" : "en";
    document.title = titles[lang];
    document.querySelectorAll("[data-set-lang]").forEach(function (b) {
      b.setAttribute("aria-pressed", String(b.getAttribute("data-set-lang") === lang));
    });
    if (remember) { try { localStorage.setItem("prss-lang", lang); } catch (e) {} }
    if (self.prssAiLang) self.prssAiLang();
  }
  setLang(root.getAttribute("data-lang") || "en", false);
  document.querySelectorAll("[data-set-lang]").forEach(function (b) {
    b.addEventListener("click", function () { setLang(b.getAttribute("data-set-lang"), true); });
  });
})();

(function () {
  var root = document.documentElement;
  var reduce = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
  if (!("IntersectionObserver" in window)) return;
  root.classList.add("js");
  function lang() { return root.getAttribute("data-lang") === "zh" ? "zh" : "en"; }
  function sleep(ms) { return new Promise(function (r) { setTimeout(r, ms); }); }
  function watch(el) {
    el._vis = false;
    new IntersectionObserver(function (es) { es.forEach(function (e) { el._vis = e.isIntersecting; }); }, { threshold: .25 }).observe(el);
  }
  async function awake(el) { while (!el._vis || document.hidden) await sleep(250); }

  // Sections slide in once
  var rv = new IntersectionObserver(function (es) {
    es.forEach(function (e) { if (e.isIntersecting) { e.target.classList.add("in"); rv.unobserve(e.target); } });
  }, { threshold: .12 });
  document.querySelectorAll(".reveal").forEach(function (el) { rv.observe(el); });

  // ---------- Front page: sources, day row, cards (chrome in Chinese, like the app) ----------
  var paper = document.querySelector("[data-paper]");
  if (paper) (function () {
    var SRC = [
      { n: "Orbit Weekly", c: "#3b6fe3", on: false, u: 14 },
      { n: "Field Notes", c: "#2f9e6a", on: true, u: 9 },
      { n: "Small Machines", c: "#f08a24", on: true, u: 22 },
      { n: "The Long Read", c: "#3d3d44", on: true, u: 6 },
      { n: "Night Sky", c: "#6b4fd8", on: true, u: 11 },
      { n: "Kitchen Table", c: "#d64f8a", on: false, u: 31 }
    ];
    var ART = [
      [0, 0, "A new map of the Moon’s south pole"], [1, 0, "Wolves return to the Alps, valley by valley"],
      [4, 0, "Tonight: Jupiter rises with the Moon"], [2, 0, "Inside a keyboard built from spare parts"],
      [3, 1, "The last typesetters of Kyoto"], [1, 1, "A year of counting bees in one garden"],
      [5, 1, "The bread that takes three days"], [0, 2, "Why rockets now land themselves"],
      [2, 2, "The tiny computer that runs a lighthouse"], [1, 3, "The river that changed course overnight"],
      [3, 3, "How a village saved its library"], [0, 4, "The quiet satellites watching our forests"],
      [4, 4, "A comet you can see without a telescope"], [2, 5, "Repairing a 1984 synthesizer"],
      [5, 5, "One pan, twelve dinners"], [3, 6, "What we lost when maps went digital"], [4, 6, "Dark-sky towns, ranked"]
    ];
    var WD = ["日", "一", "二", "三", "四", "五", "六"];
    var win = paper.querySelector(".win"), ul = paper.querySelector(".src ul"), daysEl = paper.querySelector(".days");
    var cardsEl = paper.querySelector(".cards"), mast = paper.querySelector(".mast"), cursor = paper.querySelector(".cursor");
    var day = null, nodes = {}, auto = !reduce;
    function dateOf(d) { var t = new Date(); t.setDate(t.getDate() - d); return t; }
    function md(t) { return (t.getMonth() + 1) + "/" + t.getDate(); }

    SRC.forEach(function (s, i) {
      var li = document.createElement("li");
      li.innerHTML = '<span class="av"></span><span class="nm"></span><span class="n"></span><span class="ck"></span>';
      li.querySelector(".av").style.background = s.c;
      li.querySelector(".av").textContent = s.n[0] === "T" ? s.n.split(" ")[1][0] : s.n[0];
      li.querySelector(".nm").textContent = s.n;
      li.querySelector(".n").textContent = s.u;
      li.onclick = function () { s.on = !s.on; render(); };
      s.li = li; ul.appendChild(li);
    });
    var dayBtns = [null, 6, 5, 4, 3, 2, 1, 0].map(function (d) {
      var b = document.createElement("button"); b.type = "button"; b._d = d;
      b.onclick = function () { day = d; render(); };
      daysEl.appendChild(b); return b;
    });

    function shown() { return ART.map(function (a, i) { return { s: a[0], d: a[1], t: a[2], id: i }; })
      .filter(function (a) { return SRC[a.s].on && (day === null || a.d === day); })
      .sort(function (x, y) { return x.d - y.d || x.id - y.id; }); }
    function card(a) {
      var el = document.createElement("div"), s = SRC[a.s];
      el.className = "card s" + (a.id % 3);
      el.innerHTML = '<div class="im"></div><div class="tx"><div class="who"><span class="av"></span><span></span></div><h5></h5></div>';
      el.querySelector(".im").style.background = "linear-gradient(" + (120 + a.id * 23 % 90) + "deg, " + s.c + ", " + s.c + "88)";
      el.querySelector(".who .av").style.background = s.c;
      el.querySelector(".who span:last-child").textContent = s.n + " · " + (a.d === 0 ? "today" : a.d + " days ago");
      el.querySelector("h5").textContent = a.t;
      return el;
    }
    function render() {
      SRC.forEach(function (s) { s.li.classList.toggle("off", !s.on); });
      dayBtns.forEach(function (b) {
        var d = b._d, n = ART.filter(function (a) { return SRC[a[0]].on && (d === null || a[1] === d); }).length;
        var t = d === null ? null : dateOf(d);
        b.innerHTML = "<small>" + (d === null ? "最新" : d === 0 ? "今天" : "週" + WD[t.getDay()]) + "</small><b>" + (d === null ? "全部" : md(t)) + "</b><i>" + n + " 篇</i>";
        b.classList.toggle("on", d === day);
      });
      var list = shown(), t = dateOf(day || 0);
      mast.querySelector("small").textContent = "星期" + WD[t.getDay()];
      mast.querySelector("b").textContent = md(t);
      mast.querySelector(".meta").textContent = list.length + " 篇未讀 · " + SRC.filter(function (s) { return s.on; }).length + " 個來源";
      list = list.slice(0, 6);
      var first = {};
      Object.keys(nodes).forEach(function (k) { first[k] = nodes[k].getBoundingClientRect(); });
      var keep = {};
      list.forEach(function (a, i) {
        var el = nodes[a.id] || (nodes[a.id] = card(a));
        el.classList.toggle("lead", i === 0);
        cardsEl.appendChild(el); keep[a.id] = 1;
      });
      Object.keys(nodes).forEach(function (k) { if (!keep[k]) { nodes[k].remove(); delete nodes[k]; delete first[k]; } });
      if (reduce) return;
      list.forEach(function (a) {
        var el = nodes[a.id], r = el.getBoundingClientRect(), f = first[a.id];
        if (f && r.width) {
          el.animate([{ transform: "translate(" + (f.left - r.left) + "px," + (f.top - r.top) + "px) scale(" + f.width / r.width + "," + f.height / r.height + ")", transformOrigin: "0 0" },
            { transform: "none", transformOrigin: "0 0" }], { duration: 520, easing: "cubic-bezier(.2,.7,.2,1)" });
        } else {
          el.animate([{ opacity: 0, transform: "translateY(14px) scale(.97)" }, { opacity: 1, transform: "none" }], { duration: 450, delay: 60, easing: "ease-out", fill: "backwards" });
        }
      });
    }
    render();
    watch(paper);
    win.addEventListener("pointerdown", function (e) { if (e.isTrusted) { auto = false; cursor.classList.remove("on"); } });

    var steps = [
      function () { return SRC[0].li; }, function () { return dayBtns[5]; }, function () { return dayBtns[7]; },
      function () { return dayBtns[0]; }, function () { return SRC[3].li; }, function () { return SRC[0].li; }, function () { return SRC[3].li; }
    ];
    async function play() {
      for (var i = 0; auto; i = (i + 1) % steps.length) {
        await awake(paper); if (!auto) return;
        var el = steps[i](), w = win.getBoundingClientRect(), r = (el.querySelector(".ck") || el).getBoundingClientRect();
        cursor.classList.add("on");
        cursor.style.left = (r.left - w.left + r.width / 2 - 3) + "px";
        cursor.style.top = (r.top - w.top + r.height / 2 - 2) + "px";
        await sleep(850); if (!auto) return;
        el.classList.add("press"); await sleep(140); el.classList.remove("press");
        el.click();
        await sleep(1700);
      }
    }
    if (auto) play();
  })();

  // ---------- ⌘J: sidebar slides in, question types, answer streams ----------
  var ai = document.querySelector("[data-ai]");
  var aiGen = 0;
  var QA = {
    en: { q: "Why are the wolves coming back now?",
      a: "Mostly protection. Italy stopped wolf hunting in 1971, when about a hundred were left in the Apennines. Young wolves leave their packs to find territory, and the Alps had plenty of deer and empty land." },
    zh: { q: "為什麼狼現在回來了？",
      a: "主要是受到保護。義大利 1971 年停止獵狼，當時亞平寧山脈只剩約一百隻。年輕的狼會離群找地盤，而阿爾卑斯山有足夠的鹿和空地。" }
  };
  if (ai) (function () {
    var key = ai.querySelector(".keycap"), typed = ai.querySelector(".typed"), q = ai.querySelector(".q"), a = ai.querySelector(".a");
    function end() { var t = QA[lang()]; ai.classList.add("open", "asked"); q.textContent = t.q; a.textContent = t.a; typed.textContent = ""; }
    if (reduce) { end(); self.prssAiLang = end; return; }
    watch(ai);
    async function run(g) {
      function stale() { return g !== aiGen; }
      for (;;) {
        ai.classList.remove("open", "asked"); typed.textContent = ""; q.textContent = ""; a.textContent = "";
        await awake(ai); await sleep(700); if (stale()) return;
        key.classList.add("show"); await sleep(450);
        key.classList.add("down"); await sleep(180); key.classList.remove("down"); await sleep(250);
        key.classList.remove("show"); ai.classList.add("open"); await sleep(900); if (stale()) return;
        var t = QA[lang()], step = lang() === "zh" ? 110 : 45;
        for (var i = 1; i <= t.q.length; i++) { typed.textContent = t.q.slice(0, i); await sleep(step); if (stale()) return; }
        await sleep(350);
        typed.textContent = ""; q.textContent = t.q; ai.classList.add("asked"); await sleep(700);
        var parts = lang() === "zh" ? t.a.split("") : t.a.split(/(?= )/);
        for (var j = 1; j <= parts.length; j++) { a.textContent = parts.slice(0, j).join(""); await sleep(lang() === "zh" ? 35 : 55); if (stale()) return; }
        await sleep(4200); if (stale()) return;
      }
    }
    self.prssAiLang = function () { aiGen++; run(aiGen); };
    run(aiGen);
  })();

  // ---------- Grid loops ----------
  var tr = document.querySelector("[data-tr]");
  var rd = document.querySelector("[data-rv]");
  var mac = document.querySelector("[data-mac]");
  if (reduce) {
    tr.classList.add("on2"); rd.classList.add("clean");
  } else {
    watch(tr); watch(rd); watch(mac);
    (async function () { for (;;) { await awake(tr); tr.className = "mini tr"; await sleep(1300); tr.classList.add("on1"); await sleep(1300); tr.classList.add("on2"); await sleep(3200); } })();
    (async function () { for (;;) { await awake(rd); rd.classList.remove("clean"); await sleep(1800); rd.classList.add("clean"); await sleep(2800); } })();
  }
  var feeds = [["Field Notes", "#2f9e6a"], ["Night Sky", "#6b4fd8"], ["Small Machines", "#f08a24"], ["Orbit Weekly", "#3b6fe3"]];
  var mul = mac.querySelector("ul");
  function addFeed(f) { var li = document.createElement("li"); li.innerHTML = "<i></i><span></span>"; li.querySelector("i").style.background = f[1]; li.querySelector("span").textContent = f[0]; mul.appendChild(li); }
  if (reduce) feeds.forEach(addFeed);
  else (async function () { for (;;) { await awake(mac); mul.innerHTML = ""; await sleep(500); for (var i = 0; i < feeds.length; i++) { addFeed(feeds[i]); await sleep(650); } await sleep(2600); } })();
})();
