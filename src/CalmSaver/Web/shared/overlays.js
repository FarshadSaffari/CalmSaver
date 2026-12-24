const MONTHS = [
  "January", "February", "March", "April", "May", "June",
  "July", "August", "September", "October", "November", "December"
];

const SHORT_WEEKDAYS = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
const SHORT_MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
const CAL_DOW = ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"];

export class MinimalOverlay {
  constructor(rootElement, options = {}) {
    this.root = rootElement;
    this.compact = Boolean(options.compact);
    this.root.classList.add("cs-overlay-root");
    if (this.compact) {
      this.root.dataset.compact = "true";
    }

    this.anchor = document.createElement("div");
    this.anchor.className = "cs-overlay-anchor";

    this.driftWrap = document.createElement("div");
    this.driftWrap.className = "cs-overlay-card";
    this.anchor.appendChild(this.driftWrap);
    this.root.appendChild(this.anchor);

    this.config = {
      mode: "digital-calendar",
      position: "bottom-left",
      use24Hour: true,
      showSeconds: false,
      pixelDrift: true
    };

    this.timerId = 0;
    this.lastCalendarKey = "";
    this.domRefs = null;
    this.startMs = performance.now();

    this.setConfig(this.config);
  }

  setConfig(cfg = {}) {
    this.config = {
      mode: cfg.mode || "none",
      position: cfg.position || "bottom-left",
      use24Hour: cfg.use24Hour !== false,
      showSeconds: Boolean(cfg.showSeconds),
      pixelDrift: cfg.pixelDrift !== false
    };

    this.root.dataset.position = this.config.position;
    this.root.dataset.hidden = this.config.mode === "none" ? "true" : "false";

    if (this.config.mode === "none") {
      this.stop();
      this.driftWrap.innerHTML = "";
      this.domRefs = null;
      return;
    }

    this.#buildDomForMode(this.config.mode);
    this.start();
    this.#updateTick();
  }

  start() {
    if (this.config.mode === "none" || this.timerId) {
      return;
    }
    this.timerId = window.setInterval(() => this.#updateTick(), 250);
  }

  stop() {
    if (this.timerId) {
      clearInterval(this.timerId);
      this.timerId = 0;
    }
  }

  #buildDomForMode(mode) {
    this.driftWrap.innerHTML = "";
    this.lastCalendarKey = "";

    if (mode === "digital-calendar") {
      const wrap = document.createElement("div");
      wrap.className = "cs-digital-wrap";

      const timeRow = document.createElement("div");
      timeRow.className = "cs-time-row";

      const timeEl = document.createElement("span");
      timeEl.className = "cs-time";

      const ampmEl = document.createElement("span");
      ampmEl.className = "cs-ampm";

      timeRow.appendChild(timeEl);
      timeRow.appendChild(ampmEl);

      const dateEl = document.createElement("div");
      dateEl.className = "cs-date-line";

      const calWrap = document.createElement("div");
      calWrap.className = "cs-calendar";

      const calHeader = document.createElement("div");
      calHeader.className = "cs-cal-header";

      const calGrid = document.createElement("div");
      calGrid.className = "cs-cal-grid";

      calWrap.appendChild(calHeader);
      calWrap.appendChild(calGrid);

      wrap.appendChild(timeRow);
      wrap.appendChild(dateEl);
      wrap.appendChild(calWrap);
      this.driftWrap.appendChild(wrap);

      this.domRefs = { mode, timeEl, ampmEl, dateEl, calHeader, calGrid };
    } else if (mode === "analog") {
      const wrap = document.createElement("div");
      wrap.className = "cs-analog-wrap";

      const ns = "http://www.w3.org/2000/svg";
      const svg = document.createElementNS(ns, "svg");
      svg.setAttribute("viewBox", "0 0 200 200");
      svg.setAttribute("class", "cs-analog-svg");

      const ring = document.createElementNS(ns, "circle");
      ring.setAttribute("cx", "100");
      ring.setAttribute("cy", "100");
      ring.setAttribute("r", "92");
      ring.setAttribute("fill", "rgba(0, 0, 0, 0.35)");
      ring.setAttribute("stroke", "rgba(242, 242, 240, 0.22)");
      ring.setAttribute("stroke-width", "1.2");
      svg.appendChild(ring);

      for (let i = 0; i < 60; i++) {
        const isHour = i % 5 === 0;
        const ang = (i * 6) * Math.PI / 180;
        const rOuter = 87;
        const rInner = isHour ? 77 : 83;
        const tick = document.createElementNS(ns, "line");
        tick.setAttribute("x1", (100 + Math.sin(ang) * rInner).toFixed(2));
        tick.setAttribute("y1", (100 - Math.cos(ang) * rInner).toFixed(2));
        tick.setAttribute("x2", (100 + Math.sin(ang) * rOuter).toFixed(2));
        tick.setAttribute("y2", (100 - Math.cos(ang) * rOuter).toFixed(2));
        tick.setAttribute("stroke", isHour ? "rgba(242, 242, 240, 0.85)" : "rgba(242, 242, 240, 0.28)");
        tick.setAttribute("stroke-width", isHour ? "1.6" : "0.9");
        tick.setAttribute("stroke-linecap", "round");
        svg.appendChild(tick);
      }

      const hourHand = document.createElementNS(ns, "line");
      hourHand.setAttribute("x1", "100");
      hourHand.setAttribute("y1", "106");
      hourHand.setAttribute("x2", "100");
      hourHand.setAttribute("y2", "54");
      hourHand.setAttribute("stroke", "#f4f4f2");
      hourHand.setAttribute("stroke-width", "3.4");
      hourHand.setAttribute("stroke-linecap", "round");

      const minuteHand = document.createElementNS(ns, "line");
      minuteHand.setAttribute("x1", "100");
      minuteHand.setAttribute("y1", "110");
      minuteHand.setAttribute("x2", "100");
      minuteHand.setAttribute("y2", "30");
      minuteHand.setAttribute("stroke", "#f4f4f2");
      minuteHand.setAttribute("stroke-width", "2.0");
      minuteHand.setAttribute("stroke-linecap", "round");

      const secondHand = document.createElementNS(ns, "line");
      secondHand.setAttribute("x1", "100");
      secondHand.setAttribute("y1", "116");
      secondHand.setAttribute("x2", "100");
      secondHand.setAttribute("y2", "24");
      secondHand.setAttribute("stroke", "#9ca0a8");
      secondHand.setAttribute("stroke-width", "1.0");
      secondHand.setAttribute("stroke-linecap", "round");

      const pivot = document.createElementNS(ns, "circle");
      pivot.setAttribute("cx", "100");
      pivot.setAttribute("cy", "100");
      pivot.setAttribute("r", "3.4");
      pivot.setAttribute("fill", "#f4f4f2");

      svg.appendChild(hourHand);
      svg.appendChild(minuteHand);
      svg.appendChild(secondHand);
      svg.appendChild(pivot);

      const dateEl = document.createElement("div");
      dateEl.className = "cs-analog-date";

      wrap.appendChild(svg);
      wrap.appendChild(dateEl);
      this.driftWrap.appendChild(wrap);

      this.domRefs = { mode, hourHand, minuteHand, secondHand, dateEl };
    }
  }

  #updateTick() {
    if (!this.domRefs) {
      return;
    }

    const now = new Date();
    const hours24 = now.getHours();
    const minutes = now.getMinutes();
    const seconds = now.getSeconds();
    const pad = (n) => String(n).padStart(2, "0");

    if (this.domRefs.mode === "digital-calendar") {
      let displayHours = hours24;
      let ampm = "";
      if (!this.config.use24Hour) {
        ampm = hours24 >= 12 ? "PM" : "AM";
        displayHours = hours24 % 12 || 12;
      }

      const hStr = this.config.use24Hour ? pad(displayHours) : String(displayHours);
      const sStr = this.config.showSeconds ? `:${pad(seconds)}` : "";
      this.domRefs.timeEl.textContent = `${hStr}:${pad(minutes)}${sStr}`;
      this.domRefs.ampmEl.textContent = ampm;
      this.domRefs.ampmEl.style.display = ampm ? "inline" : "none";

      this.domRefs.dateEl.textContent =
        `${SHORT_WEEKDAYS[now.getDay()]}, ${SHORT_MONTHS[now.getMonth()]} ${now.getDate()}`;

      const calKey = `${now.getFullYear()}-${now.getMonth()}-${now.getDate()}`;
      if (calKey !== this.lastCalendarKey) {
        this.lastCalendarKey = calKey;
        this.#renderCalendar(now);
      }
    } else if (this.domRefs.mode === "analog") {
      const secAngle = (seconds + now.getMilliseconds() / 1000) * 6;
      const minAngle = (minutes + seconds / 60) * 6;
      const hourAngle = ((hours24 % 12) + minutes / 60) * 30;

      this.domRefs.hourHand.setAttribute("transform", `rotate(${hourAngle.toFixed(2)} 100 100)`);
      this.domRefs.minuteHand.setAttribute("transform", `rotate(${minAngle.toFixed(2)} 100 100)`);
      this.domRefs.secondHand.setAttribute("transform", `rotate(${secAngle.toFixed(2)} 100 100)`);
      this.domRefs.secondHand.style.display = this.config.showSeconds ? "block" : "none";
      this.domRefs.dateEl.textContent =
        `${SHORT_WEEKDAYS[now.getDay()]}  ${now.getDate()} ${SHORT_MONTHS[now.getMonth()]}`;
    }

    if (this.config.pixelDrift && !this.compact) {
      const elapsedSec = (performance.now() - this.startMs) * 0.001;
      const dx = Math.sin(elapsedSec * 0.035) * 14.0;
      const dy = Math.cos(elapsedSec * 0.023) * 10.0;
      this.driftWrap.style.transform = `translate3d(${dx.toFixed(2)}px, ${dy.toFixed(2)}px, 0)`;
    } else {
      this.driftWrap.style.transform = "translate3d(0, 0, 0)";
    }
  }

  #renderCalendar(now) {
    const year = now.getFullYear();
    const month = now.getMonth();
    const today = now.getDate();

    this.domRefs.calHeader.innerHTML = "";
    const titleSpan = document.createElement("span");
    titleSpan.textContent = MONTHS[month];
    const yearSpan = document.createElement("span");
    yearSpan.textContent = String(year);
    yearSpan.style.color = "#868a92";
    this.domRefs.calHeader.appendChild(titleSpan);
    this.domRefs.calHeader.appendChild(yearSpan);

    const grid = this.domRefs.calGrid;
    grid.innerHTML = "";

    for (const d of CAL_DOW) {
      const el = document.createElement("span");
      el.className = "cs-cal-dow";
      el.textContent = d;
      grid.appendChild(el);
    }

    const firstDay = new Date(year, month, 1);
    const startOffset = (firstDay.getDay() + 6) % 7; // Monday = 0
    const daysInMonth = new Date(year, month + 1, 0).getDate();
    const prevMonthDays = new Date(year, month, 0).getDate();

    for (let i = 0; i < startOffset; i++) {
      const el = document.createElement("span");
      el.className = "cs-cal-day is-muted";
      el.textContent = String(prevMonthDays - startOffset + 1 + i);
      grid.appendChild(el);
    }

    for (let day = 1; day <= daysInMonth; day++) {
      const el = document.createElement("span");
      el.className = day === today ? "cs-cal-day is-today" : "cs-cal-day";
      el.textContent = String(day);
      grid.appendChild(el);
    }

    const totalCells = startOffset + daysInMonth;
    const remainder = (7 - (totalCells % 7)) % 7;
    for (let i = 1; i <= remainder; i++) {
      const el = document.createElement("span");
      el.className = "cs-cal-day is-muted";
      el.textContent = String(i);
      grid.appendChild(el);
    }
  }
}
