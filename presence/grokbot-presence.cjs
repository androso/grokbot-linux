"use strict";

const STATES = Object.freeze(["Unbound", "Visible", "Backgrounded", "Quit"]);
const EVENTS = Object.freeze([
  "CloseRequested",
  "QuitRequested",
  "ShowRequested",
  "ShownObserved",
  "HiddenObserved",
  "WindowLost",
]);
const EFFECTS = Object.freeze([
  "HideIntoBackground",
  "Reveal",
  "AllowClose",
  "ClearSkipTaskbar",
  "None",
]);

const TABLE = Object.freeze({
  Unbound: Object.freeze({
    CloseRequested: Object.freeze({ next: "Unbound", effect: "None" }),
    QuitRequested: Object.freeze({ next: "Quit", effect: "AllowClose" }),
    ShowRequested: Object.freeze({ next: "Unbound", effect: "None" }),
    ShownObserved: Object.freeze({ next: "Unbound", effect: "None" }),
    HiddenObserved: Object.freeze({ next: "Unbound", effect: "None" }),
    WindowLost: Object.freeze({ next: "Unbound", effect: "None" }),
  }),
  Visible: Object.freeze({
    CloseRequested: Object.freeze({ next: "Backgrounded", effect: "HideIntoBackground" }),
    QuitRequested: Object.freeze({ next: "Quit", effect: "AllowClose" }),
    ShowRequested: Object.freeze({ next: "Visible", effect: "None" }),
    ShownObserved: Object.freeze({ next: "Visible", effect: "None" }),
    HiddenObserved: Object.freeze({ next: "Backgrounded", effect: "None" }),
    WindowLost: Object.freeze({ next: "Unbound", effect: "None" }),
  }),
  Backgrounded: Object.freeze({
    CloseRequested: Object.freeze({ next: "Backgrounded", effect: "HideIntoBackground" }),
    QuitRequested: Object.freeze({ next: "Quit", effect: "AllowClose" }),
    ShowRequested: Object.freeze({ next: "Visible", effect: "Reveal" }),
    ShownObserved: Object.freeze({ next: "Visible", effect: "ClearSkipTaskbar" }),
    HiddenObserved: Object.freeze({ next: "Backgrounded", effect: "None" }),
    WindowLost: Object.freeze({ next: "Unbound", effect: "None" }),
  }),
  Quit: Object.freeze({
    CloseRequested: Object.freeze({ next: "Quit", effect: "AllowClose" }),
    QuitRequested: Object.freeze({ next: "Quit", effect: "AllowClose" }),
    ShowRequested: Object.freeze({ next: "Quit", effect: "None" }),
    ShownObserved: Object.freeze({ next: "Quit", effect: "None" }),
    HiddenObserved: Object.freeze({ next: "Quit", effect: "None" }),
    WindowLost: Object.freeze({ next: "Quit", effect: "None" }),
  }),
});

function windowOf(presence) {
  if (presence.state === "Visible" || presence.state === "Backgrounded") {
    return presence.win;
  }
  return undefined;
}

function presenceOf(state, win) {
  if (state === "Visible" || state === "Backgrounded") {
    return { state, win };
  }
  return { state };
}

function assertTableTotal() {
  for (const state of STATES) {
    const row = TABLE[state];
    if (!row) {
      throw new Error("presence table missing state " + state);
    }
    for (const kind of EVENTS) {
      if (!row[kind]) {
        throw new Error("presence table missing " + state + " + " + kind);
      }
    }
  }
}

function transition(presence, event) {
  const row = TABLE[presence.state];
  if (!row) {
    throw new Error("unknown presence " + presence.state);
  }
  const cell = row[event.kind];
  if (!cell) {
    throw new Error("unknown event " + event.kind);
  }
  return {
    next: presenceOf(cell.next, windowOf(presence)),
    effect: { kind: cell.effect },
  };
}

function isDestroyed(win) {
  return !win || (typeof win.isDestroyed === "function" && win.isDestroyed());
}

function runEffect(effect, win, closeEvent) {
  switch (effect.kind) {
    case "None":
    case "AllowClose":
      return;
    case "HideIntoBackground":
      if (closeEvent && typeof closeEvent.preventDefault === "function") {
        closeEvent.preventDefault();
      }
      if (isDestroyed(win)) {
        return;
      }
      win.setSkipTaskbar(true);
      win.hide();
      // Wayland hide() can leave isFocused() true; that is suppressed_focus.
      if (typeof win.setFocusable === "function") {
        win.setFocusable(false);
      }
      if (typeof win.blur === "function") {
        win.blur();
      }
      return;
    case "Reveal":
      if (isDestroyed(win)) {
        return;
      }
      if (typeof win.setFocusable === "function") {
        win.setFocusable(true);
      }
      win.setSkipTaskbar(false);
      if (typeof win.isMinimized === "function" && win.isMinimized()) {
        win.restore();
      }
      win.show();
      win.focus();
      return;
    case "ClearSkipTaskbar":
      // Upstream already called show(); a second show() flickers on GNOME.
      if (isDestroyed(win)) {
        return;
      }
      if (typeof win.setFocusable === "function") {
        win.setFocusable(true);
      }
      win.setSkipTaskbar(false);
      return;
    default:
      throw new Error("unknown effect " + effect.kind);
  }
}

function install() {
  const { app } = require("electron");
  assertTableTotal();
  let presence = { state: "Unbound" };
  let claimed = null;

  function dispatch(event, closeEvent) {
    const prev = presence;
    const result = transition(presence, event);
    presence = result.next;
    runEffect(result.effect, windowOf(presence) || windowOf(prev), closeEvent);
  }

  function isParentless(win) {
    return typeof win.getParentWindow !== "function" || win.getParentWindow() == null;
  }

  function adopt(win) {
    claimed = win;
    presence = { state: "Visible", win };
    win.on("close", (event) => {
      dispatch({ kind: "CloseRequested" }, event);
    });
    win.on("hide", () => {
      dispatch({ kind: "HiddenObserved" });
    });
    win.on("closed", () => {
      dispatch({ kind: "WindowLost" });
      claimed = null;
    });
  }

  app.on("second-instance", () => {
    dispatch({ kind: "ShowRequested" });
  });
  app.on("before-quit", () => {
    dispatch({ kind: "QuitRequested" });
  });
  app.on("browser-window-created", (_event, win) => {
    win.on("show", () => {
      if (presence.state === "Quit") {
        return;
      }
      if (presence.state === "Unbound") {
        if (!isParentless(win)) {
          return;
        }
        adopt(win);
        return;
      }
      if (claimed && win !== claimed) {
        if (isParentless(win)) {
          console.error("[grokbot-presence] ignoring additional parentless window");
        }
        return;
      }
      if (win === claimed) {
        dispatch({ kind: "ShownObserved" });
      }
    });
  });
}

function main() {
  const fs = require("fs");
  const path = require("path");
  const pkgPath = path.join(__dirname, "package.json");
  const pkg = JSON.parse(fs.readFileSync(pkgPath, "utf8"));
  const upstream = pkg && pkg.grokbotPresence && pkg.grokbotPresence.upstreamMain;
  if (!upstream || typeof upstream !== "string") {
    throw new Error("missing grokbotPresence.upstreamMain");
  }
  try {
    install();
  } catch (err) {
    console.error("[grokbot-presence] install failed; booting upstream", err);
  }
  require(path.join(__dirname, upstream));
}

module.exports = {
  STATES,
  EVENTS,
  EFFECTS,
  TABLE,
  transition,
  assertTableTotal,
};

if (require.main === module) {
  main();
}
