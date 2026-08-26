"use strict";

const { test } = require("node:test");
const assert = require("node:assert/strict");
const path = require("node:path");
const presence = require("../presence/grokbot-presence.cjs");

const WIN = { id: 1 };

function at(state) {
  if (state === "Visible" || state === "Backgrounded") {
    return { state, win: WIN };
  }
  return { state };
}

function event(kind) {
  return { kind };
}

function go(state, kind) {
  return presence.transition(at(state), event(kind));
}

const CELLS = {
  Unbound: {
    CloseRequested: { next: "Unbound", effect: "None" },
    QuitRequested: { next: "Quit", effect: "AllowClose" },
    ShowRequested: { next: "Unbound", effect: "None" },
    ShownObserved: { next: "Unbound", effect: "None" },
    HiddenObserved: { next: "Unbound", effect: "None" },
    WindowLost: { next: "Unbound", effect: "None" },
  },
  Visible: {
    CloseRequested: { next: "Backgrounded", effect: "HideIntoBackground" },
    QuitRequested: { next: "Quit", effect: "AllowClose" },
    ShowRequested: { next: "Visible", effect: "None" },
    ShownObserved: { next: "Visible", effect: "None" },
    HiddenObserved: { next: "Backgrounded", effect: "None" },
    WindowLost: { next: "Unbound", effect: "None" },
  },
  Backgrounded: {
    CloseRequested: { next: "Backgrounded", effect: "HideIntoBackground" },
    QuitRequested: { next: "Quit", effect: "AllowClose" },
    ShowRequested: { next: "Visible", effect: "Reveal" },
    ShownObserved: { next: "Visible", effect: "ClearSkipTaskbar" },
    HiddenObserved: { next: "Backgrounded", effect: "None" },
    WindowLost: { next: "Unbound", effect: "None" },
  },
  Quit: {
    CloseRequested: { next: "Quit", effect: "AllowClose" },
    QuitRequested: { next: "Quit", effect: "AllowClose" },
    ShowRequested: { next: "Quit", effect: "None" },
    ShownObserved: { next: "Quit", effect: "None" },
    HiddenObserved: { next: "Quit", effect: "None" },
    WindowLost: { next: "Quit", effect: "None" },
  },
};

test("table is total", () => {
  presence.assertTableTotal();
  for (const state of presence.STATES) {
    for (const kind of presence.EVENTS) {
      assert.ok(CELLS[state][kind], `${state} + ${kind}`);
    }
  }
});

test("every table cell", () => {
  for (const state of presence.STATES) {
    for (const kind of presence.EVENTS) {
      const expected = CELLS[state][kind];
      const result = go(state, kind);
      assert.equal(result.next.state, expected.next, `${state} + ${kind} next`);
      assert.equal(result.effect.kind, expected.effect, `${state} + ${kind} effect`);
      if (expected.next === "Visible" || expected.next === "Backgrounded") {
        assert.equal(result.next.win, WIN, `${state} + ${kind} keeps win`);
      } else {
        assert.equal(result.next.win, undefined, `${state} + ${kind} drops win`);
      }
    }
  }
});

test("CloseRequested is idempotent while Backgrounded", () => {
  const result = go("Backgrounded", "CloseRequested");
  assert.equal(result.next.state, "Backgrounded");
  assert.equal(result.next.win, WIN);
  assert.equal(result.effect.kind, "HideIntoBackground");
});

test("ShowRequested is a no-op while Visible", () => {
  const result = go("Visible", "ShowRequested");
  assert.equal(result.next.state, "Visible");
  assert.equal(result.effect.kind, "None");
});

test("HiddenObserved is a no-op while Backgrounded", () => {
  const result = go("Backgrounded", "HiddenObserved");
  assert.equal(result.next.state, "Backgrounded");
  assert.equal(result.effect.kind, "None");
});

test("Quit absorbs every event", () => {
  for (const kind of presence.EVENTS) {
    const result = go("Quit", kind);
    assert.equal(result.next.state, "Quit", kind);
    assert.equal(result.next.win, undefined, kind);
    if (kind === "CloseRequested" || kind === "QuitRequested") {
      assert.equal(result.effect.kind, "AllowClose", kind);
    } else {
      assert.equal(result.effect.kind, "None", kind);
    }
  }
});

test("QuitRequested from every state lands on Quit", () => {
  for (const state of presence.STATES) {
    const result = go(state, "QuitRequested");
    assert.equal(result.next.state, "Quit", state);
    assert.equal(result.effect.kind, "AllowClose", state);
  }
});

test("requiring the overlay does not load electron", () => {
  const loaded = require.cache[require.resolve("../presence/grokbot-presence.cjs")];
  assert.ok(loaded);
  let electronId = null;
  try {
    electronId = require.resolve("electron");
  } catch {
    electronId = null;
  }
  for (const child of loaded.children) {
    assert.notEqual(path.basename(child.filename || child.id), "electron");
    if (electronId) {
      assert.notEqual(child.id, electronId);
    }
  }
});
