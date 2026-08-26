# Sign in

Sign in is the unauthenticated landing action. It starts a browser handoff (`Continue in your browser`), can be cancelled, and may complete against the owner's real Cursor account in the isolated profile only.

## Sub-features

- `signin-visible` shows an enabled **Sign in** button on first-run landing.
- `signin-handoff` after click shows `Continue in your browser`, `Reopen link`, and `Cancel`.
- `signin-cancel` returns to the landing button.
- `signin-complete` finishes OAuth in the system browser and lands in the signed-in app inside the isolated profile. Unreachable while `foreign_pids` is non-empty.

## How to get to it (user POV)

- With an empty profile, open Grok Bot Linux and choose **Sign in**.
- If the handoff overlay is showing, choose **Cancel**, **Reopen link**, or finish login in the system browser.

## Driving it with control-grokbot

Preconditions:

- Isolated instance is healthy (`control-grokbot doctor --json` has `"ok": true`).
- For `signin-visible`, `signin-handoff`, and `signin-cancel`, the profile must be unsigned. Use `control-grokbot launch --fresh` if a previous session is still in the profile.
- `browser info` reports `step` `landing` and text containing `Sign in`.
- `foreign_pids` is empty before any click on **Sign in**. If it is not empty, prove only `signin-visible` and record `signin-handoff` / `signin-cancel` / `signin-complete` as unreachable.

- **Visible.** Run `control-grokbot browser snapshot --aria --path "$EV/sign-in/landing.aria.txt"`. The snapshot contains `button	Sign in`.
- **Handoff.** Run `control-grokbot browser click --role button --name "Sign in"`. Then `control-grokbot browser wait-text --text "Continue in your browser"`. Info text contains `Continue in your browser`, `Reopen link`, and `Cancel`.
- **Cancel.** Run `control-grokbot browser click --role button --name "Cancel"`. Then `control-grokbot browser wait-text --text "Sign in"`. The Continue in your browser copy is gone and `button	Sign in` is back.
- **Proof (handoff).** Screenshot the handoff overlay to `$EV/sign-in/handoff.png`. Cancel is enough when you are only proving the overlay.
- **Complete (optional).** Only with `foreign_pids` empty. After the system browser finishes Cursor login, the isolated window should leave `step` `landing` and no longer show **Sign in**. Screenshot that state to `$EV/sign-in/signed-in.png`. The live profile path must stay unused. The next `control-grokbot launch` (no `--fresh`) should reopen already signed in.

## Gotchas

- `control-grokbot` refuses the Sign in click when another `grok-bot.bin` main process exists. The `sand://` handler can deliver the OAuth return to the live window.
- The system browser may already be logged into Cursor. Completing the handoff copies that production session into the isolated profile. Close the daily Grok Bot window first so `sand://` does not steal the return.
- Accessible name is `Sign in`. Visible label may include an arrow. Match the accessible name.
- Do not call a skipped handoff "verified" because landing showed the button.
- `launch --fresh` and `reset-profile` delete the signed-in session in the verify profile. Do not use them between signed-in recipes.
- Signed-in bots and Computer view jobs hit production. Keep verify work read-mostly unless the recipe names a disposable action.
