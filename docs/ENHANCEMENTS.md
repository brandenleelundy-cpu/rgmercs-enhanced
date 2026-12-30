# RGMercs enhanced fork

A modified copy of [RGMercs](https://github.com/DerpleMQ2/rgmercs) by Derple, Algar and contributors, based on upstream version 2995 (commit 269c650). Modified 2026-12-30. Licensed GPL-3.0-or-later, the same as upstream. Please don't report problems with this fork to the RGMercs developers.

## Install

1. End RGMercs on every character: `/lua stop rgmercs`, then `/lua stop rgmercs/heartbeat`.
2. Rename your existing `lua/rgmercs` folder to `rgmercs_original`. Back up `config/rgmercs` too.
3. Put this `rgmercs` folder in your MacroQuest `lua` folder. **Keep the name `rgmercs`**: characters talk to each other using it.
4. `/lua run rgmercs`

Existing settings are kept, because they live in the config folder. To go back, swap the folders again. If a launcher or updater manages RGMercs for you, it can overwrite this copy.

Install it on every machine you box from. Characters on stock RGMercs still show up in alerts, but don't share their supply shortages.

## What was added

Options for these are under General > Enhanced.

### Session

Experience, AA, kills, deaths and net coin, overall and per zone, with hourly rates and time to next level.

- `/rgl session` prints a summary
- `/rgl session reset` starts over
- `/rgl session save` writes a CSV to `config/rgmercs/sessions`
- `/rgl session overlay` shows or hides a see-through chart on the game screen
- `/rgl session lock` makes that chart click-through; use it again to move or resize it

**Charts** (Session tab) plot experience, AA, kills and coin, as hourly rates or running totals, for the last 15 minutes, last hour or whole session.

- *Overlay* puts every line on one chart. Each is a percent of its own peak, because the units differ. The legend and hover text show real values.
- *Separate Charts* uses real units, and can add your session average and the session before your last reset.
- Shaded bands mark combat. Vertical lines mark deaths, zone changes and level ups.
- Rates average the last 5 minutes by default (Chart Smoothing Minutes). Lines start about two minutes in.
- After about 4 hours the detail is halved so the whole session still fits. Chart history is lost when RGMercs stops.

Kills are counted from experience messages, so kills that give none are missed and quest experience counts as one. Net coin is the change in coin carried, so trades, banking and vendors affect it.

### Alerts

One-time warnings when a group member dies, is paused during combat, is in another zone for a minute, runs low on bag space or stops reporting, and when you run low on a tracked supply. On by default.

- `/rgl ready` checks everyone's health, mana, zone, bags, paused state and supplies
- `/rgl supply add "Peridot" 20` warns below 20
- `/rgl supply remove "Peridot"` and `/rgl supply list`

### Profiles

Save the Movement, Combat, Abilities and Items settings as a named set, per character and class.

- `/rgl profile save raid`, `/rgl profile load raid`, `/rgl profile delete raid`, `/rgl profile list`
- `/rgl profile undo` reverses the last load
- `/rgl profile auto raid <name>` assigns a profile to solo, group or raid. Turn on Auto Switch Profiles to use it; it waits until combat ends.

Pull, chase, camp and drag on/off states are never saved in a profile. Loading a profile that turns Manual Mode on also turns chase off, as it does in stock RGMercs.

### Plat

[EQ Plat Overlay](https://github.com/brandenleelundy-cpu/EQ-Plat-Overlay) rebuilt as a module: platinum per hour by source and zone, a goal, 44 farming spots, selling tips and a daily checklist. It reads game messages through MacroQuest, so Python, a log file and `/log on` are not needed.

- `/rgl plat` shows or hides it on the game screen; `/rgl plat compact` shrinks it to one line
- `/rgl plat pause`, `/rgl plat reset`, `/rgl plat report`, `/rgl plat goal 25000`

Your other characters running this fork appear under Track with a combined rate. The farm guide follows your character's level until you change it. Session shows the change in coin you carry; Plat shows what you earned and where it came from.

### Warnings

Raid warning style alerts: big text near the top of the screen, and timer bars to the right. On by default. It only shows warnings; it never acts on them.

- **Enemy spells:** heals, gates, charm, fear, mez, silence, stun and area spells from anything you are fighting, plus every spell a named casts. The cast bar goes away if the cast is interrupted.
- **Learned timers:** after a named repeats a spell, a bar shows when to expect the next one. Times are saved, so the bar appears from the first cast next time. They are estimates from what you have seen, not a boss database.
- **Enrage, rampage and summons** from enemies you are fighting.
- **You:** charmed, feared, mezzed, silenced, stunned, rooted, low health, or holding aggro in a group when you are not tanking.

Commands:

- `/rgl warn test` shows examples; `/rgl warn move` unlocks the windows so you can drag them, and locks them again
- `/rgl warn say Move to the door` shows on group and raid members running this fork
- `/rgl warn pull 10` starts a shared countdown; `/rgl warn pull 0` cancels it
- `/rgl warn add "rears back" "BREATH - MOVE OUT" 45` makes your own from any chat text, with an optional bar in seconds
- `/rgl warn list`, `/rgl warn remove 1`, `/rgl warn forget` (clears learned timers)

## Changes to upstream files

New: `modules/session.lua`, `modules/alerts.lua`, `modules/profiles.lua`, `modules/plat.lua`, `modules/warnings.lua`, `utils/session_chart.lua`, `lib/plat/`, `lib/raidwarn/`, this file. Edited: `utils/modules.lua` (registers the modules), `init.lua` (runs them while paused, start message), `ui/options.lua` (options heading), `README.md` (pointer here).
