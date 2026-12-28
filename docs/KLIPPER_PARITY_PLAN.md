# BoxTurtle_RRF – Klipper parity plan

For: Claude Sonnet (or any maintainer) closing every gap between this RRF port and the Klipper AFC add-on.
Written 2026-10-20 against branch `implementation-plan` @ `758383c` and
[KLIPPER_GAP_ANALYSIS.md](KLIPPER_GAP_ANALYSIS.md) (Klipper AFC-Klipper-Add-On v1.2.0 @ `5ea84ea`).
Every gap in that document's §5 (commands), §6 (settings) and §8 (register G18–G42), the new defects B57–B59, and the
still-open gaps from [AUDIT.md](AUDIT.md) §3 (G07, G10, G12, G14, G15, G17) has a task here. Appendix A proves it.

**The analysis is the "why", this plan is the "how".** Before a task, read the gap's row in KLIPPER_GAP_ANALYSIS.md §8
and the matching flow in its §3: they quote the Klipper behaviour you are porting, with file/function names in the
Klipper repo (clone it read-only into a scratch folder if you need the source:
`git clone --depth 1 https://github.com/AFCProject/AFC-Klipper-Add-On`).

---

## Status

| Task | State |
|---|---|
| K0-01 | done 2026-10-20: both branches merged into `implementation-plan`, AUDIT/analysis status applied |
| K1-00 (B57) | done (`a7b6211`) |
| K3-01 (G21), K3-02 part A (G23), K4-01 (G24) | done (`3c637dd`; hardware checks H21–H23). Deviations: the fast load stage is a `G1 H4` (RRF won't start a move whose endstop is already triggered, so an early trigger just ends it); `AFC_load_undershoot` default 50 mm, `AFC_long_move_speed` 60 mm/s; in-print sensor arm/disarm moved into `tool_sensors.g`; quiet mode not done (stays in K3-02 part B) |
| B60, B61 | done: new `tool_rearm.g` (sensors + spool baseline + lane state 2) called by boot_check "Keep", start_print.g (tool already loaded and selected, after `G92 E0`) and Lane - Set Loaded In Toolhead; hardware check H24 |
| K0-02 | done: `daemon.g` is a `while true` loop with `G4 S1` (verified in RRF source: a never-ending daemon.g is not restarted; the file stays open, so edits need a reboot); 10 s jobs run on `mod(tick, 10) == 0`; new `AFC_extruded_fwd[t]` / `AFC_extruded_mark[t]` odometer, mark restarted by tpost and tool_rearm |
| K0-03 | done: `AFC_monitor_triggers[u]` (3 per unit after the low-spool trigger), `AFC_load_input_numbers[u]`, `AFC_toolhead_input_numbers` `[pre, post]`; config_check warns when the highest trigger / input exceeds the board (32/16 triggers, 56/20 inputs). Button / hub-cutter numbers are not allocated: K7 is design-only (KD6) |
| K0-04 | done: `AFC_lane_state[u][l]` with all writers; hardware check H25 |
| K1-02 part 1 | done: `Machine_runout` `[lane runout, hub break, toolhead break, unload without backup]`; `tool_sensors_break.g` (hub J + two M581.1 R1 triggers, only while a job runs, disarmed by tfree / afc_error / the daemon when the job ends); generated monitor trigger files record `AFC_runout_request` and pause; the daemon hands it to the new `runout.g` (R1/R2 report the break and stay paused; R0 = the old flow with the KD7 switch; `filament-error.g` is the thin `M591` entry). Deviations: no prep-switch monitor and no eject before the backup (part 2, KD1); the debounce is a `G4 P200` + re-check in the trigger file (before pausing) instead of resume-after-pause; hardware check H26 |
| K1-03 | done: `tip_form.g` ported (ramming table push-only, separation 15 + 70/20/10 %, linear cooling ramp, temperature restore), new `Test - Tip Forming`. Deviations: the net retraction subtracts the ramming push; `Machine_tip_toolchange_temp` is applied after the separation moves (Klipper order) instead of before the pull; hardware check H27 |
| K2-02 | done: `buffer_event.g` / `buffer_apply.g` (generated trigger files just call them), latch + factors 0.9/1.1 (KD3, reverses B38/P2-09), sensitivity watch in the daemon (Klipper semantics checked against `AFC_buffer.py`: the watch runs only while a switch is held; boost low ×0.4 / high ×1.5), `Buffer - Settings / Enable / Disable`. Deviations: buffer LEDs deferred to K4-07 (needs the colour table); settings are RAM-only until K4-06 (overrides.g); Re-run *Create System Files → Triggers*; hardware check H28 |
| K2-01 | done: `Machine_extruder_switches[1]` bound at boot; tpre / tpost / tfree sensor checks; `Machine_tool_unload` `[4, 0]`, `Machine_tool_load_checks` 4; the toolhead-break monitor uses the sensor before the gears (else after). Deviations: the sensor before the gears stays an input only with initial unload 1 (a pin cannot be an input and the `'f2` endstop of load method 2 - new B62, config_check warns); the post-sensor load check is `Machine_tool_load_checks` steps of 10 mm, not ×5; hardware check H29 |
| K5-03 | done: `positions_check.g` called by tpre and tfree; hardware check H30 |
| K3-04 | done: falling edge on the lane trigger (AFC_setup + lane_motion_end re-arm), generated lane trigger file dispatches on the edge, new `lane_removed.g`, live load-switch read in tpre, `Lane - Move` marks the lane state 5 while it moves. `remember_spool` hook comes with K6-05. Re-run Create System Files -> Triggers; hardware check H31 |
| K3-02 B | done: homing retry (back off 100 mm, home once over 200 mm) in load_with_turtleneck / load_with_preload for measured lanes; quiet mode as `Machine_quiet` + `quiet_apply.g` + `AFC - Quiet Mode`. Deviation: the speed arrays are capped in place and restored, instead of a per-call `lane_speed.g` helper (K4-06 must edit `AFC_quiet_saved` while quiet is on); hardware check H32 |
| K6-01 | done: `lane_temp.g`, `material_lookup.g`, `Machine_material_temps/_density/_temp_tolerance/_lower_temp_on_change`; tpre / tpost / tfree use them. Deviations: RRF has no lower-case function, so the type match is a case-sensitive substring (keys in capitals); default temperature is the plan's 235 (was 220); density default only in Spool - Create (Lane - Set Filament has no density prompt); new B63 (density prompt was an integer input); hardware check H33 |
| K6-02 | done: `user_hook.g`, hooks pre_load / post_load / post_unload / post_prep, per-lane load_/unload_ replacements, six replaceable macros; DOCUMENTATION.md section. Notes: the replacement checks use a variable path (the lint rejects a literal M98 to a file that is not shipped); `park.g` is always called with A; hardware check H34 |
| K4-05, K4-03 | done: `AFC - Prep` (boot_check only when no tool is loaded, because boot_check re-selects a loaded tool), `Test - Lanes`; hardware check H35 |
| K6-03 | done: `sys/pause.g.example` / `resume.g.example`, `Machine_zhop` 5, `Machine_reset_map_on_end` false + `map_reset.g` called by stop.g (only with no tool selected); restore point 1 verified in `GCodes.cpp`. `error_timeout` is documented as not ported; hardware check H36 |
| K5-01 | done: see cut.g entry in MACROS.md. `Machine_cut_safe_margin` default is now [0,0] (was an unread [30,30]); restore uses restore point 3; hardware check H37. **Open from here:** K5-02, K3-03, K4-02, K4-06, K4-07, K4-04, K6-04/05/06, K7/K8 design notes, K1-01 (yours) then K1-02 part 2 |
| K5-02 | done (all defaults keep today's behaviour); hardware check H38 |
| K3-03 | done: `spool_weight.g`, `espooler_calc.g`, `espooler_pulse.g`, daemon assist job, calculated rewind duty and optional brake in `dc_motors.g`. Formulas taken from the Klipper source. Deviations: brake default 0 (not 0.2), brake not verified against the driver, `spoolrate` scaling not ported; macro parameters renamed (`K` mode, `B` tool) because `M`/`T` parameters are parsed as commands; hardware check H39 |
| K4-02 | done: `AFC - Bypass`, `bypass_check.g`, guards inside tpre / tpost / tfree (the generated files are untouched), optional sensor input after the toolhead inputs; hardware check H40 |
| K4-06 | done: `overrides_save.g` + hook in AFC.g, `AFC - Speeds`, `AFC - Toolhead Distances`, `AFC - Features`, `AFC - Tip Forming Settings`, `Lane - Adjust Lengths`; Buffer - Settings and AFC - Quiet Mode now offer to save. Deviation: the whitelist only holds what these macros change (an overrides file full of every setting would shadow the user files); hardware check H41 |
| K4-07 | partly done: colour table with 4 new states (loading / unloading used by tpre / tfree), `AFC - LEDs On Off`, toolhead LED. Not done: spool-illumination LED per lane, buffer LEDs (K2-02), colour 9 writer for another head (needs multi-head state); hardware check H42 |
| K4-04 | done: stats globals + `stats_save.g` + counters + three macros + blade threshold warning; hardware check H43 |
| K6-04 | done: `Machine_auto_switch`, daemon check, runout.g reason 3. Deviations: threshold in mm, the old lane is not ejected (K1-02 part 2); hardware check H44 |
| K6-05 | done: `Spool - Set Weight`, `Spool - Set Next`, `AFC_remember_spool`, empty-spool check, grams in `Spool - Report`; hardware check H45 |
| K6-06 | done: progress counter, `home_if_needed.g` (tpre / tfree / park), generated-file version check. Deviation: the version is carried by a `set` line in the generated tpre.g and checked at the first tool change, because `fileread()` parses a delimited array, not a text header; hardware check H46 |
| K7-01 … K7-04, K8-02 … K8-06 | done as documentation only (KD6 / KD2): ARCHITECTURE.md §11 and KLIPPER_GAP_ANALYSIS.md §7.1 |
| K8-01 | standalone part done: `AFC_status` summary string, `install.sh` / `install.ps1`. Not done: a BtnCmd layout per unit (btncmd.json is a DWC plugin export; generating one per unit count needs the plugin schema) and the DWC panel (host part, KD2); not run on a printer or a shell here |
| **Remaining** | K1-01 (user hardware check, answers KD1) and then **K1-02 part 2** (prep-switch runout replacing the `M591` monitor, eject the empty lane before the backup loads). K4-07 leaves the spool-illumination LED, buffer LEDs and another head's colour 9 open; K8-01 leaves the BtnCmd layout generator and the DWC panel open. Everything else in K0-K8 is implemented or documented as design-only, **none of it has run on a printer** (AUDIT §7 H24-H46) |

---

## 0. How to work through this plan

### 0.1 Before every task
1. Read `CLAUDE.md`, [IMPLEMENTATION_PLAN.md](IMPLEMENTATION_PLAN.md) §0 (its rules all apply here), then the task's files
   **in full**, their entries in `maintainers/MACROS.md` and every global they touch in `maintainers/GLOBALS.md`.
2. Re-locate code by searching for quoted text – line numbers drift.
3. Check the decision the task depends on (§0.4). If the user has not answered it, **ask before coding** and use the
   recommended answer only if they tell you to.
4. If the task uses an RRF command you have not used in this repo before, check it first:
   `node docs/maintainers/tools/cmd.mjs <code>` (parameter list), RRF source (`Duet3D/RepRapFirmware`, `src/GCodes/…`), wiki
   (`Duet3D/wiki-content`). Source wins over the wiki. Items marked **(verify)** below are claims that were not checked
   against source when this plan was written.

### 0.2 Gates (Sonnet cannot run a printer)
```
cd docs/maintainers/tools && npm install && node lint.mjs     # must stay at 0 findings
cd ../../.. && python docs/maintainers/tools/check_locals.py   # must stay at 0
python docs/maintainers/tools/xref_globals.py <GLOBAL…>        # every global you add or touch: declared, set, read
```

### 0.3 Rules (in addition to IMPLEMENTATION_PLAN §0.3 and CLAUDE.md)
- **New settings**: default in `AFC_Units_Setup.g` (per unit, `AFC_*`) or `Machine_Vars_Setup.g` (printer, `Machine_*`),
  an entry in the matching `.example`, a row in GLOBALS.md. The default must reproduce **today's behaviour** unless the
  task says otherwise – a user who changes nothing must see no change.
- **New pins / inputs / triggers / outputs**: allocate them in `AFC_Units_Setup.g` with the others (K0-03), never hard-code
  a number; update HARDWARE_RESOURCES.md; free them on every exit path.
- **Generated files**: change `macros/Create System Files`, never the output; tell the user to re-run it.
- **In-print paths** (`tpre/tpost/tfree`, trigger files, daemon, runout): no `abort`; failures go through
  `afc_error.g S"…" T<lane tool> Q1 [F1]` then `M99`.
- **Lane identity vs tool**: tool-change code resolves lanes with `AFC_tool_map[t]`; lane helpers take the lane's native
  tool (`AFC_lane_to_tool[u][l]`). B57 was exactly this mistake – check every new lookup.
- **Klipper names in docs**: when you port a Klipper option, name it in the GLOBALS.md row ("Klipper: `multiplier_high`")
  so the mapping stays searchable.
- **Docs in the same change**: MACROS.md, GLOBALS.md, HARDWARE_RESOURCES.md, ARCHITECTURE.md (if a flow changed);
  the gap's row in KLIPPER_GAP_ANALYSIS.md §8 gets `**done (K?-??)**` appended to its Prio cell, and the matching ✗/◐ cells
  in §4–§6 become ✅; AUDIT.md Status → `fixed (K?-??)` for B-items; a hardware-test row in AUDIT.md §7.
- **One task = one commit** (only when the user asks to commit). Message: `feat(<area>): <what> (G20, K2-02)`.
- End every task by copying its **Hardware test** block into your final message.

### 0.4 Decisions (answered by the user, 2026-10-20)

| ID | Question | Decision | Consequence in this plan |
|---|---|---|---|
| KD1 | Result of the K1-01 hardware check: is the lane **load** switch after the lane's drive gears (Klipper layout)? | **Not tested yet** | K1-02 is split: do part 1 (hub/toolhead break monitors, runout.g refactor, daemon dispatch, settings) now and **keep the `M591` load-switch runout**; part 2 (prep-switch runout replacing `M591`, eject before the backup loads) waits until the user reports K1-01. Ask again before part 2 |
| KD2 | Host-dependent features (Spoolman, slicer lane data, stats DB, TD-1, Mainsail-style panel) | **Out of scope for now** | K8-02…K8-05 are documentation only (KLIPPER_GAP_ANALYSIS.md §7: why, and what it would take). K8-01's standalone part (BtnCmd per unit, DWC status summary, install script) is still done |
| KD3 | Buffer behaviour | **Latch, Klipper defaults 0.9 / 1.1** | K2-02: `AFC_buffer_latch[u]` default true, `AFC_buffer_factors[u]` default `[0.9, 1.1]` – this deliberately changes today's behaviour (exception to the §0.3 "defaults reproduce today" rule); note the reversal of B38/P2-09 in AUDIT.md and in the release notes |
| KD4 | Spool data | **Keep the 12-field record, derive grams** | K6-05/K3-03: grams = mm × π(d/2)² × density / 1000; `remember_spool`, next spool id etc. in separate globals; no spool-file migration; the CLAUDE.md invariant stays |
| KD5 | Live-tuned settings | **Generated `Status/overrides.g`** | K4-06 mechanism as written; K2-02 and K3-02 macros save through it |
| KD6 | Hardware nobody here can test (hubless/direct lanes, hub cutter, lane buttons, toolchangers, motion system 1) | **Design note only** | K7-*: append the design to ARCHITECTURE.md, no code until a tester exists |
| KD7 | Runout without a backup lane | **Setting, default = today** | K1-02: `Machine_runout[3]` default true = pause, `T-1` unload, menu; false = Klipper's pause only |

---

## Phase K0 – Foundations (do first, in order)

### K0-01 Bring the branches together
- **Who:** the user (merges) + you (checks).
- **Steps:** (1) the user commits KLIPPER_GAP_ANALYSIS.md, this plan and the AUDIT/CLAUDE edits; (2) merges
  `refs/heads/claude/b57-daemon-tool-map` and the G21/G23/G24 branch; (3) you set AUDIT B57 Status to `fixed (K1-00)`,
  apply the AUDIT §7 rows and KLIPPER_GAP_ANALYSIS status updates the G21/G23/G24 session listed in its report, and re-run
  the gates.
- **Accept:** lint 0, check_locals 0, `grep -n "Tool_to_AFC\[move" sys/daemon.g` returns nothing.

### K0-02 Daemon loop with a 1 s tick (base for K1-02, K2-02, K3-03, K6-04)
- **Why:** Klipper runs timers at 0.5–10 s; RRF's `daemon.g` currently runs once every ~10 s. Clog detection, espooler
  assist and runout dispatch need ~1 s.
- **File:** `sys/daemon.g`.
- **Change:** wrap the body in `while true` with `G4 S1` at the end of each pass (RRF keeps a looping daemon.g running
  instead of restarting it every 10 s – **(verify)** in the wiki "daemon.g" section and RRF source). Keep a pass counter
  `var tick`; run the existing 10 s jobs (boot check, spool tracking, low-spool value) when `mod(var.tick, 10) == 0`
  (**(verify)** `mod` exists; otherwise `var.tick - floor(var.tick/10)*10`). Leave empty hook comments for the 1 s jobs
  (`; 1 s: runout requests (K1-02), buffer fault (K2-02), espooler assist (K3-03)`).
- **New global:** `AFC_extruded_fwd` `[t]` float (decl AFC_Units_Setup, sized like `spool_extrusion_baseline`): a
  forward-only odometer per AFC tool, advanced every tick from `move.extruders[tools[t].filamentExtruder].position` with
  the same high-water-mark rule as spool tracking (B13). Every "mm extruded since X" check in later tasks reads this.
- **Accept:** gates; the daemon still runs boot_check once; spool tracking unchanged.
- **Hardware test:** print 5 minutes with spool tracking on: spool deduction matches the slicer's length ±2 %;
  `echo global.AFC_extruded_fwd` grows only forward.

### K0-03 Resource allocation for the new inputs, triggers and outputs
- **File:** `sys/AFC/AFC_Units_Setup.g` (the trigger/input numbering block), HARDWARE_RESOURCES.md §2, `config_check.g`.
- **Allocate, in this order after the existing blocks:**
  | Global | Shape | Used by |
  |---|---|---|
  | `AFC_load_input_numbers` | `[u]` J for the current lane's load switch during a print | K1-02, K3-04 |
  | `AFC_monitor_triggers` | `[u] = [prepRunout, hubBreak, toolheadBreak]` M581.1 trigger numbers | K1-02 |
  | `AFC_toolhead_input_numbers` | `[pre, post]` J for `Machine_extruder_switches[0]`/`[1]` (reuse `AFC_unload_input_numbers[0]` for `pre`, it already holds that switch) | K2-01 |
  | `AFC_button_input_numbers`, `AFC_button_trigger_numbers` | `[u][l]` (only when buttons are configured) | K7-03 |
  | `AFC_hub_cut_servo` | servo number (only when a hub cutter is configured) | K7-02 |
- **config_check:** warn when the highest allocated trigger / J number exceeds the firmware limit (**(verify)** the limits
  `MaxTriggers` and `MaxGpInPorts` in RRF `src/Config/Configuration.h` / board headers, and quote them in
  HARDWARE_RESOURCES.md).
- **Accept:** gates; HARDWARE_RESOURCES.md §2 table has the new rows for 1×4 and 2×4 units.

### K0-04 Lane state field (Klipper `AFCLaneState`)
- **Why:** Klipper suppresses runout while a lane is ejecting, calibrating or in a tool change, and its UI shows the
  state. RRF only has `AFC_lanes[u][l][0]`.
- **New global:** `AFC_lane_state` `[u][l]` int, not persisted: `0 none, 1 loaded (parked), 2 tooled, 3 loading,
  4 unloading, 5 ejecting, 6 calibrating, 7 error`. Initialise from `AFC_lanes[..][0]` and `AFC_loaded_tool` at boot.
- **Writers:** triggers.g (1), tpre (3 → stays 3), tpost end (2), tfree start (4) → end (1), unload.g (5 → 0),
  Measure macros (6 → 1), afc_error with T (7), Lane - Mark Loaded/Unloaded (1/0), boot_check "keep" (2).
- **Accept:** gates; xref shows every writer above.
- **Hardware test:** `echo global.AFC_lane_state` after insert (1), `T0` (2), `T-1` (1), `Lane - Unload` (0).

---

## Phase K1 – Defects found by the comparison

### K1-00 Spool usage on the wrong lane (B57) – done on a branch, see K0-01.

### K1-01 Locate the lane gears (B58 investigation) – **user task**
Give the user this procedure and record the answer as KD1:
Send each G-code line separately (in G-code `;` starts a comment, so never chain commands with it):
```
1. Lane 0 parked and idle (no tool loaded).
   M98 P"0:/sys/AFC/Macros/lane_motion_begin.g" A0
2. Retract until the load switch opens:
   M574 'f1 P{"!"^global.AFC_load_switch[0][0]} S1
   G92 'f500
   G1 H4 'f0 F600
3. Mark the filament where it enters the lane, then:
   G91
   G1 'f-20 F300
   G90
4. Did the filament move 20 mm back?  YES → the load switch is BEFORE the gears (B58 invalid)
                                       NO  → the load switch is AFTER the gears (B58 confirmed, Klipper layout)
5. Push the filament back in by hand, then:
   M98 P"0:/sys/AFC/Macros/lane_motion_end.g" A0
   and run the macro Lane - Park.
```

### K1-02 Runout on the prep switch + hub/toolhead break detection (B58, G19, part of G12; KD1, KD7)
- **Klipper reference:** `AFCLane.handle_prep_runout`, `handle_hub_runout`, `handle_toolhead_runout`,
  `_perform_infinite_runout`, `_perform_pause_runout`, `unload_on_runout`.
- **Files:** `tpost.g`, `tfree.g`, `filament-error.g` → new `runout.g`, `macros/Create System Files`, `sys/daemon.g`,
  `afc_error.g` (no change expected), AFC_Units_Setup.g, Machine_Vars_Setup.g, example files.
- **Design:**
  1. **Monitors armed in tpost, disarmed at the start of tfree** (for the tool's mapped lane `u,l`):
     - prep switch: it is already bound as `M950 J{AFC_trigger_input_numbers[u][l]}` (lane trigger). Add
       `M581.1 T{AFC_monitor_triggers[u][0]} P{"sensors.gpIn["^prepJ^"].value == 0"} R1` (R1 = only while printing,
       same form as the existing buffer fault trigger).
     - hub break: bind the hub switch `M950 J{AFC_hub_input_numbers[u]} C{AFC_hub_switch[u]}` and the load switch
       `M950 J{AFC_load_input_numbers[u]} C{AFC_load_switch[u][l]}`;
       `M581.1 T{…[1]} P{"hub == 0 && prep == 1 && load == 1"} R1` (expand to the `sensors.gpIn[…]` terms).
     - toolhead break (only when K2-01's pre-gear sensor exists): `M581.1 T{…[2]} P{"toolhead == 0 && hub == 1"} R1`.
     - **remove** the `M591 P1 … C{load switch}` monitor when KD1 = "after the gears"; keep it when KD1 = "before".
     - tfree first lines: delete the three M581.1 triggers (`P-1`, as tfree already does for the buffer fault trigger)
       and free the hub/load J numbers **before** tfree uses those pins as `'f` endstops.
  2. **Generated trigger files** (Create System Files): each monitor trigger file only records the request and pauses:
     `if global.AFC_lane_state[u][l] == 2` → `set global.AFC_runout_request = [<tool>, <reason 0 prep|1 hub|2 toolhead>]`,
     `M25`. Nothing blocking runs in a trigger file (**(verify)** which channel runs trigger files and whether a
     blocking `M291` there would stall other triggers – if it would not, the daemon hop can be skipped).
  3. **daemon.g 1 s job:** if `AFC_runout_request[0] != -1` and `state.status == "paused"` → clear the request and
     `M98 P"0:/sys/AFC/Macros/runout.g" A<tool> R<reason>`.
  4. **runout.g** (rename of filament-error.g, which keeps working as the `M591` path and calls runout.g with `R0`):
     - re-read the switch after `G4 P200` (debounce); if filament is back, `M24` and stop (Klipper `debounce_delay`);
     - reason 1/2 (break/jam): message "break or jam at the hub/toolhead", LED red, stay paused (Klipper never swaps
       lanes on a break);
     - reason 0 (runout): today's flow, plus (a) infinite spool: after `T-1` **eject** the empty lane with
       `unload.g A<lane tool>` (Klipper ejects before loading the backup) – only now possible because the tail is still
       in the gears; (b) no backup: KD7 setting `Machine_runout_unload` (default true = today) chooses unload + menu vs
       pause only.
  5. **Settings:** `Machine_runout` = `[enable_prep_runout, enable_hub_break, enable_toolhead_break, unload_without_backup]`
     default `[true, true, true, true]` (Klipper `enable_hub_runout`, `enable_tool_runout`, `unload_on_runout`).
  6. **Suppression:** the trigger files check `AFC_lane_state == 2` so ejecting (5), calibrating (6) and loading (3)
     never trigger a runout.
- **Accept:** gates; `grep -n "M591" sys/AFC/Macros/tpost.g` matches KD1; tfree deletes every trigger tpost creates
  (compare the two lists in the commit message).
- **Docs:** ARCHITECTURE.md §6 rewritten, MACROS.md (runout.g, filament-error.g, tpost, tfree, daemon), HARDWARE_RESOURCES.
- **Hardware test (H14 replaces):** (a) cut the filament behind the prep switch during a print → pause, tail pulled
  back, empty lane ejected, backup lane loads, print resumes; (b) no backup → behaviour per `Machine_runout[3]`;
  (c) pull the filament out between hub and toolhead (prep, load still loaded) → pause with "break or jam at the hub",
  no lane swap; (d) `Lane - Unload` of an idle lane during a print never triggers anything.

### K1-03 Tip forming parity (B59)
- **Klipper reference:** `AFC_form_tip.tip_form`, `TEST_AFC_TIP_FORMING`, `GET_TIP_FORMING`.
- **File:** `tip_form.g`; new `macros/Test - Tip Forming`.
- **Change:**
  1. Ramming = the Klipper table, push only:
     `ratio = ramming_volume / 23`; 14 moves `E{c*ratio}` at `F{v}` mm/min with
     `(c, v) = (0.5784,299) (0.5834,302) (0.5918,306) (0.6169,319) (0.3393,350) (0.3363,350) (0.7577,392) (0.8382,434)
     (0.7776,469) (0.1293,469) (0.9673,501) (1.0176,527) (0.5956,544) (1.0662,552)`. Use `Machine_tip_ramming_volume`
     as is (mm³) – the table already converts. Store it as a two-row array literal and loop.
  2. Separation: `-15` at `Machine_tip_unloading_speed[0]`, then `-0.7·D`, `-0.2·D`, `-0.1·D` at 1.0/0.5/0.3 ×
     `[1]` where `D = cooling[0] + cooling[1] - 15` (skip when `D <= 0`). `AFC_tip_retracted` = 15 + D.
  3. Cooling moves: speed ramps linearly from `cooling[2]` to `cooling[3]` over `2*moves - 1` steps (Klipper formula).
  4. Temperature: remember the active temperature before step 2's change and restore it at the end (`M568 P<t> S… R…`).
  5. `Test - Tip Forming`: refuses unless a tool is loaded and hot; runs tip_form.g A{current tool} and prints the
     settings (GET_TIP_FORMING).
- **Accept:** gates; `grep -n "E{-var.ram_len}" sys/AFC/Macros/tip_form.g` returns nothing.
- **Hardware test (H18 extends):** cutter off, `Machine_tip_forming = true`, ramming 20 mm³: tip shape is a clean
  cone; after the unload the heater is back at its print temperature.

---

## Phase K2 – In-print sensing and buffer

### K2-01 Toolhead sensors before and after the gears (G18)
- **Klipper reference:** `AFC_extruder` (`pin_tool_start`, `pin_tool_end`, `tool_stn`, `tool_stn_unload`,
  `tool_sensor_after_extruder`), `load_sequence` (tool_start/tool_end loops), `unload_sequence` (retry loop).
- **Settings:** `Machine_extruder_switches = [pre, post]` (exists; `[1]` becomes live),
  `Machine_tool_unload` = `[attempts 4, after_sensor_mm 0]`, `Machine_tool_load_checks` 4 (Klipper
  `tool_max_unload_attempts`, `tool_sensor_after_extruder`, `tool_max_load_checks`).
- **Boot (AFC.g):** bind `pre` (already done for initial unload 1 – make it unconditional when the pin is not "nil")
  and `post` as `M950 J{AFC_toolhead_input_numbers[…]}`. Keep the `M574 E` binding of `pre` for initial unload 1.
- **Load (tpost, after the prime):** if `post` exists and reads 0, extrude 10 mm steps at
  `AFC_load_retract_speed[u][2]` until it reads 1, max `Machine_tool_load_checks × 5` steps; else afc_error Q1
  "filament did not reach the post-gear sensor".
  For load methods 0/1 with a `pre` sensor: after the hub→toolhead move, require `pre == 1` before syncing (method 2
  already homes to it).
- **Unload (tfree, after the hotend retraction):** if `pre` or `post` still reads 1 → retract another
  `Machine_extruder_measurements[0]` with the lane in the mix, up to `Machine_tool_unload[0]` times; then afc_error Q1 F1
  "filament stuck in the toolhead". Then retract `Machine_tool_unload[1]` more if > 0.
- **Runout:** the toolhead-break monitor in K1-02 uses `pre` (or `post` when only `post` exists).
- **Measure Main Length:** method 2 already uses `pre`; nothing to do.
- **Accept:** gates; with both pins "nil" the macros behave exactly as before (read the diff for every new branch being
  guarded by `!= "nil"`).
- **Hardware test:** with a toolhead sensor: (a) `T0` completes and `sensors.gpIn` shows the sensor active; (b) hold
  the filament in the extruder during `T-1` → retries, then a pause with "stuck in the toolhead"; (c) with only `post`
  configured, `T0` extrudes until it triggers.

### K2-02 Buffer parity: latch, factors, clog / not-feeding detection, LEDs, live control (G20, G12; KD3, KD5)
- **Klipper reference:** `AFC_buffer.AFCBuffer` (`advance_callback`, `trailing_callback`, `enable_buffer`,
  `extruder_pos_update_event`, `pause_on_error`, `get_fault_sensitivity`).
- **Settings (per unit):** `AFC_buffer_factors[u] = [low 0.9, high 1.1]` (KD3; today's values are 0.95/1.05 and
  "release → 1.0"), `AFC_buffer_latch[u]` true (KD3), `AFC_buffer_error_sensitivity[u]` 0 (0 = off, 1–10 as Klipper:
  threshold `(11 - s) * 10` mm), `AFC_buffer_led[u] = [-1, -1]` (strip number, LED index; -1 = none).
- **Runtime globals:** `AFC_buffer_enabled[u]` (set true at the end of tpost, false at the start of tfree),
  `AFC_buffer_state[u]` (0 neutral, 1 advancing = trailing switch hit, 2 trailing = advance switch hit),
  `AFC_buffer_edge_pos[u]` (= `AFC_extruded_fwd[t]` at the last switch edge), `AFC_buffer_fault_armed[u]`.
- **Generated trigger files** (Create System Files) – rising edge only when latching:
  advance active → factor `low`, state 2, `edge_pos` = odometer; trailing active → `high`, state 1. Falling edges: with
  `latch` false keep today's "back to 1.0"; with latch true only update `edge_pos`. With sensitivity > 0 apply Klipper's
  boost while detection runs (`low*2/5`, `high*1.5`).
- **Fault detection (daemon 1 s job):** when `AFC_buffer_enabled`, `AFC_buffer_fault_armed`, sensitivity > 0 and
  printing: if `AFC_extruded_fwd[t] - AFC_buffer_edge_pos[u] > (11-s)*10` → afc_error Q1 with
  "CLOG DETECTED" when `AFC_buffer_state[u] == 2` (the advance switch fired last: the lane is feeding more than the
  toolhead takes) or "AFC NOT FEEDING" when it is 1 (the trailing switch fired last), then reset `edge_pos`. This is
  Klipper's mapping (`advance_callback` sets "Trailing" → "CLOG DETECTED").
  Arm it at the end of tpost (after poop/purge – Klipper disables detection during purges) and disarm in tfree.
- **LEDs:** if `AFC_buffer_led[u][0] >= 0`, set advancing / trailing / disabled colours (K4-07 colour table).
- **Macros:** `Buffer - Settings` (menu or `A unit L low H high S sensitivity`; validate `low < 1 < high`; persists via
  K4-06), `Buffer - Enable` / `Buffer - Disable` (Klipper `ENABLE_BUFFER`/`DISABLE_BUFFER`: disabled = factor 1.0 and no
  fault check), `Test - Turtleneck` shows state, factor and sensitivity.
- **Keep:** the "both switches active" M581.1 fault trigger.
- **Accept:** gates; with `latch=false` and factors `[0.95, 1.05]` the generated files are equivalent to today's.
- **Hardware test (H16 replaces):** (a) during a print the TurtleNeck travels between both switches instead of resting
  on one; (b) sensitivity 5, hold the filament between hub and TurtleNeck → pause "AFC NOT FEEDING" after ~60 mm of
  extrusion; (c) `Buffer - Disable` → `M567 P<t>` shows 1:1 and nothing pauses.

---

## Phase K3 – Lane motion and spool hardware

### K3-01 Lane print current (G21) – in progress on the G21/G23/G24 branch; verify after K0-01.

### K3-02 Load speed profile and quiet mode (G23)
- **Part A** (two-stage load) – in progress on the G21/G23/G24 branch.
- **Part B – retries and quiet mode** (Klipper `load_then_home` retries, `AFC_QUIET_MODE`,
  `rev_long_moves_speed_factor`):
  - In `load_with_turtleneck.g` / `load_with_preload.g`: when the homing move ends without the endstop and the lane was
    measured, back off 100 mm, re-home once over `100 + 100` mm, then fail (Klipper "stopped short… backing up and
    retrying").
  - Settings `Machine_quiet` = `[enabled false, max speed 50 mm/s]`; every `'f` and lane-assisted `E` move in tpre,
    tfree, load_with_*, triggers.g, unload.g, Lane - Park/Unload to Hub uses `min(<speed>, quiet max)` when enabled.
    Put the speed choice in one helper `lane_speed.g A<unit> B<0 load|1 unload|2 extruder|3 long>` → sets
    `global.AFC_speed` (mm/min), so callers do not repeat the rule.
  - `AFC_load_retract_speed[u][1]` already separates unload speed; add nothing else.
  - Macro `AFC - Quiet Mode` (toggle + speed).
- **Hardware test:** quiet mode on → a tool change is audibly slower and every move ≤ 50 mm/s (`M122` / watch);
  block the bowden 50 mm short of the TN → one retry, then pause.

### K3-03 Espooler parity: print assist, proportional rewind, brake (G22; KD4)
- **Klipper reference:** `AFC_assist.Espooler` (`do_assist_move`, `timer_callback`, `assist`, `break_espooler`,
  `calculate_cruise_time`), `AFCLane.calculate_pwm_value`, `calculate_effective_diameter`.
- **Settings (per unit):** `AFC_espooler[u] = [assist_enable false, assist_below_g 500, delta_mm 150, kick_s 0.07,
  max_rpm 465, fwd_mult 0.5, rwd_mult 0.5, brake_s 0.2]`, `AFC_spool_dims[u] = [inner 75, outer 200, width 60]`.
- **Weight:** grams of the current lane = derived (KD4) from `spool_active_data[u][l][5]` (mm) × π(d/2)² ×
  density / 1000 (`Machine_filament_diameter`, density `[11]`); no spool record → assist off.
- **Print assist (daemon 1 s job):** when enabled, printing, not paused, not in a tool change, and
  `AFC_extruded_fwd[t] - last_assist_pos > delta_mm` and weight < threshold: DC forward at 1.0 for `kick_s`, then
  for a cruise time computed like `calculate_cruise_time` **(read the Klipper function and port it; it was not reviewed in
  detail)**, then off.
- **Proportional rewind (tfree / unload.g):** duty = Klipper `calculate_pwm_value(speed, rewind=True)` clamped 0–1,
  speed = the unload speed, effective diameter from the weight; replaces the fixed `AFC_dc_speed` when assist is enabled.
- **Brake:** `dc_motors.g A"O"`: SLP, DC1, DC2 all high for `brake_s`, then all low (Klipper "nSleep/FWD/RWD all 1" =
  brake on the AFC-Lite driver – **(verify)** against the AFC-Lite schematic / driver datasheet before shipping).
- **Pin safety:** dc_motors binds the shared outputs `AFC_dcm_out_no`; the daemon must not use them while a macro does –
  guard with `AFC_lane_state` (only state 2, never during 3/4/5).
- **Accept:** gates; with `assist_enable` false nothing changes.
- **Hardware test (H19 extends):** spool below the threshold: a short forward pulse about every 150 mm of extrusion;
  unload of a full spool: the respooler winds tight, no loose loops.

### K3-04 Lane removal while idle, live load check in tpre (G26)
- **Klipper reference:** `handle_prep_runout` (not printing → `set_unloaded`), `prep_callback`, `load_state`.
- **Files:** `AFC_setup.g`, `macros/Create System Files` (lane trigger files), `tpre.g`, `triggers.g`.
- **Change:**
  1. AFC_setup: add the falling edge to the existing lane trigger: `M581 P… R2 T… S0` next to `S1` (one trigger can hold
     both edges – RRF_NOTES).
  2. Generated `trigger<N>.g`: `if sensors.gpIn[prepJ].value == 1 && !AFC_lanes[u][l][0]` → triggers.g (today);
     `elif sensors.gpIn[prepJ].value == 0 && AFC_lanes[u][l][0] && AFC_lane_state[u][l] == 1` → new `lane_removed.g`:
     mark empty, LED red, unassign the spool unless `AFC_remember_spool[u]` (K6-05), save.
  3. tpre: before moving, bind the lane's load switch on the hub J (as startup_check.g does), read it, free it; if empty →
     afc_error Q1 F1 "Unit u Lane l has no filament at the load switch" and mark the lane empty.
- **Hardware test:** pull a parked spool out while idle → LED red within a second, lane empty; mark a lane loaded by hand
  with no filament, `T<n>` → pause with the message, nothing moves.

---

## Phase K4 – Operator tooling

### K4-01 Recovery macros (G24) – in progress on the G21/G23/G24 branch.

### K4-02 Bypass mode (G25)
- **Klipper reference:** `get_bypass_state`, `_check_bypass`, `virtual_bypass`, `pause_when_bypass_active`.
- **Settings:** `Machine_bypass_switch` "nil" (optional sensor pin), `Machine_bypass_pause` false.
- **Global:** `AFC_bypass` false (persisted in status.g).
- **Change:** macro `AFC - Bypass` (on/off; refuses "on" while a lane is tooled, like Klipper). When bypass is on:
  generated tpre/tpost/tfree wrappers call nothing (`if global.AFC_bypass` → `M99`, or with `Machine_bypass_pause` and a
  job running → afc_error Q1 "bypass active"); tools keep the AFC extruder at ratio 0 (`extruder_setup.g B0`) so only the
  printer extruder moves. With a bypass sensor, bind it as J and treat "filament present" as bypass on.
- **Hardware test:** bypass on, feed filament by hand, print a single-colour file with `T0`: no lane motor moves.

### K4-03 Load/unload stress test (G28)
- **Klipper reference:** `AFC_TEST_LANES`, `TEST_LANE_ITERATIONS`, `TEST_LANE`, `_safe_extrude`.
- **New macro:** `macros/Test - Lanes` (menu: lane or all loaded lanes, iterations 1–5). Refuses while printing or with a
  tool loaded. Per iteration: `T<t>` (through the tool map: use a tool whose lane is the target), `M83 G1 E10 F300`,
  `T-1`; stop and report on any change of `AFC_error_count`. "All" shuffles the order (`random(n)` – **(verify)**).
- **Hardware test:** 3 iterations on all lanes complete; unplug a hub switch → stops at the first failure with a report.

### K4-04 Statistics (G27)
- **Klipper reference:** `AFC_stats`, `AFCExtruderStats` (cut threshold warnings), `AFC_STATS`, `AFC_RESET_STATS`,
  `AFC_CHANGE_BLADE`.
- **Persistence:** `0:/sys/AFC/Status/stats.g` (echo per line, like status.g).
- **Globals:** `AFC_stats = [tool_changes, changes_since_error, load_s_total, loads, unload_s_total, unloads, cuts,
  cuts_since_blade, blade_changed_time]`, `AFC_lane_loads[u][l]`, `AFC_dc_runtime[u][l]`.
- **Writers:** tpost (load time, counts), tfree (unload time), cut.g (cuts), afc_error (reset `changes_since_error`),
  dc_motors (runtime).
- **Setting:** `Machine_cut_threshold` 10000: warn at threshold − 1000 and at the threshold (config_check + after a cut).
- **Macros:** `AFC - Stats` (one M291 summary), `AFC - Change Blade`, `AFC - Reset Stats` (asks).
- **Hardware test:** 3 tool changes → counts 3, averages plausible; survives a reboot.

### K4-05 Re-run the start-up checks without a reboot (Klipper `PREP`)
- **New macro:** `macros/AFC - Prep`: refuses while printing; runs `boot_check.g` and `startup_check.g` (regardless of
  `Machine_features[6]`), re-parks every lane whose prep switch sees filament but is not marked loaded (`Lane - Park`
  logic), repaints LEDs, prints a summary.
- **Hardware test:** move a lane by hand, run it → the record is corrected and the lane re-parked.

### K4-06 Live-tunable settings with save (G34; KD5)
- **Klipper reference:** `SET_HUB_DIST`/`SAVE_HUB_DIST`, `SET_BOWDEN_LENGTH`, `SET_LONG_MOVE_SPEED`,
  `SET_SPEED_MULTIPLIER`, `UPDATE_TOOLHEAD_SENSORS`/`SAVE_EXTRUDER_VALUES`, `SET_TIP_FORMING`, `AFC_TOGGLE_MACRO`,
  `ConfigRewrite`.
- **Mechanism:** `Status/overrides.g`, regenerated by `overrides_save.g` from a whitelist of globals (one `echo` per
  global, the R03 rules: ≤255 chars, no `"` in strings), executed by AFC.g **after** the user files. Document that it
  wins over the user files and how to delete it.
- **Macros:** `Lane - Adjust Lengths` (±mm or reset on `[1]` of one lane, or on the unit's `[2]-[1]` offset for every
  lane of a unit), `AFC - Speeds` (`AFC_load_retract_speed[u]`), `AFC - Toolhead Distances`
  (`Machine_extruder_measurements`), `AFC - Features` (toggle `Machine_features[0..5]`, tip forming – Klipper
  `AFC_TOGGLE_MACRO`), `AFC - Tip Forming Settings`. Each ends with "Save? yes/no" → `overrides_save.g`.
- **Hardware test:** change a speed, save, reboot → the new speed is used; delete overrides.g → defaults return.

### K4-07 LED states, colours, spool/toolhead LEDs, on/off (G14 remainder)
- **Klipper reference:** `led_*` options, `afcUnit.lane_*` LED methods, `led_spool_index`, `led_logo_index`,
  `AFC_extruder` status LEDs, `TURN_ON/OFF_AFC_LED`.
- **Change:** `AFC_led_colours` = table code → `[r,g,b,w]` (defaults = Klipper's `led_*` defaults); new codes
  `7 loading (white), 8 unloading (1,1,0.5), 9 tool loaded idle (0.4,0.4,0), 10 not ready (red)`; writers use them
  (tpre 7, tfree 8, tpost 2, other head's tooled lane 9). `AFC_neopixel` gets an optional spool-illumination LED per lane
  (Klipper `led_spool_index`, on while loaded). Optional `Machine_toolhead_led = [strip, first, count]` shows the tooled
  lane's colour. `AFC_led_enabled` + macro `AFC - LEDs On/Off` (leds.g writes black when off, keeps the array).
- **Hardware test:** each state shows its colour; LEDs off/on restores the last state.

---

## Phase K5 – Toolhead macro parity

### K5-01 Cut macro (G33)
- **Klipper reference:** `config/macros/Cut.cfg` (`AFC_CUT`, `_MOVE_TO_CUTTER_PIN`, `_CLEAR_PIN`, `_DO_CUT_MOTION`,
  `_CUTTER_SERVO`), `_AFC_CUT_TIP_VARS` in `AFC_Macro_Vars.cfg`.
- **Change in `cut.g`:**
  1. Safe approach/exit: use the unused `Machine_cut_safe_margin` as `[x, y]`; when > 0 and the head is on the pin's side
     of the margin, first move to the safe point (axis order from new `Machine_cut_safe_move_first` "x"/"y"/"xy"), then
     to the pin park position; same path back after the cut.
  2. Pin Z: optional `Machine_cut_location[2]` (keep 2-element arrays working: `#Machine_cut_location > 2`).
  3. Servo-extended pin: `Machine_cut_servo = [enable false, servo no., pin, angle_in, angle_out, dwell_ms 200]`
     (`M950 S` + `M280`, free afterwards).
  4. Restore position: use the unused `Machine_cut_restore_pos`; `G60 S<n>` before, `G1 R<n>` after (**(verify)** a free
     restore slot – RRF uses R0 pause, R1 … tool change R2; pick one and document it).
  5. Cut acceleration `Machine_cut_accel` 0 (0 = unchanged; `M204`, restored).
  6. Skew: if `move.compensation.skew` is active **(verify the OM path)**, disable during the cut and restore.
- **Hardware test (new):** cut with a safe margin from both sides of the bed; servo pin variant if available.

### K5-02 Park, poop, brush order, kick details
- **Park** (`park.g`, Klipper `AFC_PARK`): Z from **current Z + `Machine_park_zhop`** (new, default 0 = today's
  `max(park Z, current)` rule stays when `Machine_park[2]` is set), optional lower `Machine_park_z_low` after the XY move
  (Klipper `park_z`, reduces ooze).
- **Poop** (`poop.g`, Klipper `AFC_POOP`): `Machine_purge_cool_time` (s, default 0) pause after each blob,
  `Machine_purge_z` offset (default 0), `Machine_purge_restore_position` (the unused `Machine_purge_restore`).
- **Brush order** (tpost): Klipper wipes after the poop **and** after the kick. Add `Machine_brush_order`
  `0 = today (end of tpost), 1 = Klipper (after poop and after kick)`.
- **Kick**: Klipper checks that the end of the sweep is inside the axis limits; confirm kick.g does (it validates
  positions) and add the end-point check if not.
- **Hardware test:** each option on/off once.

### K5-03 Block a tool change on unset positions (Klipper `verify_macro_positions`)
- **Change:** at the start of tpre and tfree, for every enabled feature whose position is still -1, afc_error Q1 F1
  "<feature> is enabled but its position is not set" (config_check already warns at boot; this stops the move).
- **Hardware test (H9 extends):** kick enabled with -1 positions → the first tool change pauses with the message.

---

## Phase K6 – Temperatures, spool data, workflow

### K6-01 Per-filament defaults and temperature rules (G17)
- **Klipper reference:** `_get_default_material_temps`, `_check_extruder_temp`, `default_material_temps`,
  `common_density_values`, `lower_extruder_temp_on_change`, `temp_wait_tolerance`.
- **Settings:** `Machine_material_temps = [["default", 235], ["PLA", 210], ["PETG", 235], ["ABS", 235], ["ASA", 235]]`,
  `Machine_material_density` likewise (`PLA 1.24, PETG 1.23, ABS 1.04, ASA 1.07`), `Machine_temp_tolerance` 5,
  `Machine_lower_temp_on_change` true.
- **New helper:** `lane_temp.g A<tool>` → `global.AFC_temp_target`: lane temperature `AFC_extruder_temp[u][l]` if set →
  material match on `AFC_lanes[u][l][4][0]` (case-insensitive substring, `find()`) → "default" →
  `heat.coldExtrudeTemperature + 5` **(verify the OM path)**. While printing, only the slicer's temperature is used
  (Klipper `disable_print_temp_check` semantics).
- **Callers:** tpre, tpost, tfree replace every hard-coded `220`.
- **Density:** `Lane - Set Filament` and Spool - Create default the density from the material table.
- **Hardware test:** lane type "PETG", no slicer temp → tpre heats to 235.

### K6-02 User hooks and custom macros (G29)
- **Klipper reference:** `park_pre_load(_cmd)`, `post_load_macro`, `post_unload_macro`, `post_prep_macro`,
  `custom_load_cmd`, `custom_unload_cmd`, `tool_cut_cmd`/`park_cmd`/`poop_cmd`/`kick_cmd`/`wipe_cmd`/`form_tip_cmd`.
- **Mechanism:** optional files in `0:/sys/AFC/user/` (not shipped, so updates never overwrite them), each called with
  `A<tool> U<unit> L<lane>` when it exists (`fileexists()`):
  `pre_load.g` (start of tpre), `post_load.g` (end of tpost), `post_unload.g` (end of tfree), `post_prep.g` (end of
  triggers.g), `load_<u>_<l>.g` / `unload_<u>_<l>.g` (replace the hub↔toolhead part for one lane; they must leave the
  lane at the same end state and may set `Machine_tpre_failed`), and `cut.g`, `park.g`, `poop.g`, `kick.g`, `brush.g`,
  `tip_form.g` (used **instead of** the AFC macro when present).
- **Docs:** a "Hooks" section in DOCUMENTATION.md with the parameters and the rules (no `T`, no `abort`).
- **Hardware test:** a `post_load.g` with `M118 S"hook"` prints after every load.

### K6-03 Pause, resume, cancel (G38, G07 remainder)
- **Klipper reference:** `AFC_PAUSE`, `AFC_RESUME`, `z_hop`, `resume_speed`, `resume_z_speed`, `error_timeout`,
  `RESET_AFC_MAPPING` in PRINT_END.
- **Change:** ship `sys/pause.g.example` and `sys/resume.g.example`: pause raises Z by `Machine_zhop` (new, default 5),
  parks if park is enabled; resume moves to the R1 position X/Y at `Machine_travel_speed`, then Z, with the hop first
  (RRF stores R1 on pause – **(verify)**). README: filament-error/runout recovery needs these.
  `stop.g`: optional `Machine_reset_map_on_end` (default false) resets `AFC_tool_map` and backups (Klipper
  `RESET_AFC_MAPPING RUNOUT=yes`).
  Heater/motor timeouts while paused: document RRF's behaviour (no Klipper-style idle timeout applies) instead of porting
  `error_timeout`.
- **Hardware test:** runout during a print → after the fix and Resume, the first move is at the pause position and layer
  height.

### K6-04 Automatic spool switch at a threshold (G41)
- **Klipper reference:** `auto_spool_switch`, `auto_spool_switch_threshold`, `_handle_auto_spool_switch`.
- **Setting:** `Machine_auto_switch` = `[enable false, threshold_mm 10000]` (or grams with KD4's conversion).
- **Change (daemon 10 s job):** printing, not already triggered for this lane, the lane has a loaded backup, remaining ≤
  threshold → `AFC_runout_request = [tool, 3 low spool]` and `M25`; runout.g treats reason 3 like a runout (swap, eject
  the old lane, resume). Reset the trigger flag when a spool is assigned.
- **Hardware test:** set the threshold just below the spool's remaining length → the print switches to the backup lane.

### K6-05 Spool data parity (G10 local part, G37; KD4)
- **Klipper reference:** `AFC_spool` (`SET_WEIGHT`, `SET_NEXT_SPOOL_ID`, `AFC_SET_REMEMBER_SPOOL`, weight check,
  `clear_values`), `AFCLane.update_remaining_weight`.
- **Change (KD4 = keep 12 fields):**
  - weight in grams = derived helper `spool_weight.g U L` → `global.AFC_spool_weight`; `Spool - Report` and `Lane -`
    menus show grams and metres.
  - `Spool - Set Weight` (Klipper `SET_WEIGHT`): converts grams → mm and writes `[5]`.
  - `AFC_remember_spool[u]` false: when true, unload/removal keeps the lane's spool assignment and metadata.
  - `global.spool_next_id` -1 + macro `Spool - Set Next`: triggers.g assigns it to the next inserted lane, then resets
    it (scanner workflow).
  - `Spool - Assign to Lane` refuses a spool with remaining ≤ 0 unless confirmed (Klipper weight check).
- **Hardware test:** set next spool 3, insert into U0L2 → spool 3 assigned automatically.

### K6-06 Tool-change progress, homing options, generated-file freshness
- Progress (Klipper "Change n out of m"): `set global.AFC_toolchanges_total = <n>` from the slicer start G-code (Orca
  placeholder `{total_toolchanges}` – **(verify)**), tpost prints "Change k of n".
- Homing: `Machine_auto_home` true (today) – false → afc_error "home first" instead of `G28` in tpre/tfree/park;
  `Machine_auto_level_macro` "" – called after an automatic `G28` when set (Klipper `auto_level_macro`).
- Generated files: Create System Files writes `; afc-gen <version>` as the first line; config_check compares it with
  `global.AFC_gen_version` (bump it whenever the generator changes) using `fileread()` (**(verify)** signature) and warns
  "re-run Create System Files".
- **Hardware test:** each item once.

---

## Phase K7 – Topology and hardware add-ons (KD6: design note first, code only with a tester)

Each task starts with a design note appended to ARCHITECTURE.md (state, pins, flows touched, failure handling) and
stops there unless KD6 says "implement".

| Task | Gap | Klipper reference | Scope |
|---|---|---|---|
| K7-01 | G31 hubless / virtual hub / direct lanes | `afc_hub.is_virtual_pin`, `AFCLane.is_direct_hub`, `hub: direct/direct_load`, `use_dist_hub` | `AFC_hub_mode[u]` 0 switch (today), 1 virtual (any load switch of the unit = hub), 2 direct (lane to toolhead, no hub). tpre/tfree/Measure/startup_check branches; config_check |
| K7-02 | G32 hub cutter | `afc_hub.hub_cut`, `HUB_CUT_TEST`, `cut_*` hub options | `AFC_hub_cut[u] = [enable, servo pin, prep°, clip°, pass°, cut_dist, cut_clear, confirm]`, `hub_cut.g` port, called in tfree after the hub clears, `Test - Hub Cut` |
| K7-03 | G40 lane buttons | `AFC_button` | `AFC_button_pins[u][l]`, J + `M581` both edges, press time from `state.msUpTime` (**verify**); short = load/unload, long = eject; idle only |
| K7-04 | G39 toolchangers, G15 stage 2 | `AFC_Toolchanger`, per-extruder `_AFC_*_VARS_<extruder>` | Per-head macro variables (`Machine_*` arrays indexed by head), motion system 1 with an `'f` lock, standalone heads |

---

## Phase K8 – Host / ecosystem (KD2)

With KD2 = out of scope, each task is a short paragraph in KLIPPER_GAP_ANALYSIS.md §7 saying why and what it would take.
With KD2 = DSF plugin, start a separate design document (`docs/DSF_PLUGIN_DESIGN.md`) – do not mix it into the macros.

| Task | Gap | What it would take |
|---|---|---|
| K8-01 | G35 UI | Standalone part (do regardless of KD2): BtnCmd layout per unit (`btncmd.json` generator or one layout per unit count) and a `global.AFC_status` summary string for DWC; an install/update script (bash + PowerShell) that copies `sys/` and `macros/` without touching user files. Host part: DWC plugin with a lane panel |
| K8-02 | G10 Spoolman | SBC + DSF plugin: read `spool_tracking`/`spool_active_data` via the DSF API, call Spoolman REST (`/api/v1/spool/<id>/use`), write metadata back |
| K8-03 | slicer lane data | needs the slicer to read it from a Duet; no known consumer → document as not applicable |
| K8-04 | G36 TD-1 | USB device on the host; DSF plugin only |
| K8-05 | G42 other units | out of scope (data model is one driver per lane, one hub per unit) |
| K8-06 | runtime tests | Klipper has pytest + klippy tests. Optional: a meta-G-code simulator is not available – keep the lint/xref gates; add `xref_globals.py` checks for "declared but never read" to catch the `Machine_extruder_switches[1]` class |

---

## Recommended order

K0-01 → K0-02 → K0-03 → K0-04 → K1-01 (user) → K1-02 → K1-03 → K2-02 → K2-01 → K3-04 → K3-02 B → K5-03 → K6-01 →
K6-02 → K4-05 → K4-03 → K6-03 → K5-01 → K5-02 → K3-03 → K4-02 → K4-06 → K4-07 → K4-04 → K6-04 → K6-05 → K6-06 → K7 →
K8. Tasks in different phases that touch different files may run in parallel sessions; tasks touching `tpost.g`,
`tfree.g` or `Create System Files` must not run in parallel with each other.

---

## Appendix A – Gap ↔ task map (every gap, command and setting from KLIPPER_GAP_ANALYSIS.md)

| Gap / item | Task |
|---|---|
| B57 | K1-00 (branch), K0-01 |
| B58, G19 | K1-01, K1-02 |
| B59 | K1-03 |
| G07 (remainder), G38 | K6-03 |
| G10 | K6-05 (local), K8-02 (Spoolman) |
| G12 | K1-02 (hub/toolhead break), K2-02 (clog / not feeding) |
| G14 (remainder) | K4-07 |
| G15 stage 2, G39 | K7-04 |
| G17 | K6-01 |
| G18 | K2-01 |
| G20 | K2-02 |
| G21 | K3-01 |
| G22 | K3-03 |
| G23 | K3-02 |
| G24 | K4-01 |
| G25 | K4-02 |
| G26 | K3-04 |
| G27 | K4-04 |
| G28 | K4-03 |
| G29 | K6-02 |
| G31 | K7-01 |
| G32 | K7-02 |
| G33 | K5-01 |
| G34 | K4-06 |
| G35 | K8-01 |
| G36 | K8-04 |
| G37 | K6-05 |
| G40 | K7-03 |
| G41 | K6-04 |
| G42 | K8-05 |
| §5 `PREP`/`BT_PREP` | K4-05 |
| §5 `TEST_AFC_TIP_FORMING`, `GET/SET_TIP_FORMING` | K1-03, K4-06 |
| §5 `TURN_ON/OFF_AFC_LED`, `AFC_SET_EXTRUDER_LED` | K4-07 |
| §5 `AFC_TOGGLE_MACRO` | K4-06 |
| §5 `AFC_QUIET_MODE` | K3-02 |
| §5 `SET_WEIGHT`, `SET_NEXT_SPOOL_ID`, `AFC_SET_REMEMBER_SPOOL` | K6-05 |
| §5 buffer commands (`ENABLE/DISABLE_BUFFER`, `SET_BUFFER_MULTIPLIER`, `SET_ROTATION_FACTOR`, `AFC_SET_ERROR_SENSITIVITY`) | K2-02 |
| §5 `UPDATE_TOOLHEAD_SENSORS`, `SAVE_EXTRUDER_VALUES`, `SET_HUB_DIST`, `SAVE_HUB_DIST`, `SET_BOWDEN_LENGTH`, `SET_LONG_MOVE_SPEED`, `SET_SPEED_MULTIPLIER` | K4-06 |
| §5 espooler commands | K3-03 (settings), K4-06 (live) |
| §5 `AFC_STATS`, `AFC_RESET_STATS`, `AFC_CHANGE_BLADE` | K4-04 |
| §5 `AFC_PAUSE`, `AFC_RESUME` | K6-03 |
| §5 `HUB_CUT_TEST` | K7-02 |
| §5 `AFC_STEPPER_HOME` | not ported: RRF homes lanes inside every move (`G1 H4`); note in K4-06 docs |
| §5 `AFC_SELECT/UNSELECT_LANE`, `AFC_SELECT/UNSELECT_TOOL` | n/a (selector units) / K7-04 |
| §5 virtual sensors, bypass | K4-02 |
| §5 TD-1 commands | K8-04 |
| §5 skew disable in macros | K5-01 |
| §6 `default_material_temps`, `default_material_type`, `common_density_values`, `temp_wait_tolerance`, `lower_extruder_temp_on_change` | K6-01 |
| §6 `auto_spool_switch*` | K6-04 |
| §6 `led_*`, `led_spool_*`, `led_logo_*`, `led_use_filament_color` | K4-07 |
| §6 `tool_cut_threshold` | K4-04 |
| §6 `park_pre_load*`, `post_load_macro`, `post_unload_macro`, `post_prep_macro`, `custom_load_cmd`, `custom_unload_cmd`, `*_cmd` | K6-02 |
| §6 `auto_home`, `auto_level_macro` | K6-06 |
| §6 speeds/accels, `quiet_moves_speed`, `load_then_home`, `load_undershoot`, homing retries | K3-02 |
| §6 `tool_max_unload_attempts`, `tool_max_load_checks`, `tool_sensor_after_extruder` | K2-01 |
| §6 `z_hop`, `resume_*`, `error_timeout` | K6-03 |
| §6 `global_print_current`, `print_current` | K3-01 |
| §6 `enable_assist*`, `assisted_unload`, `n20_break_delay_time`, spool dimensions, `*_speed_multiplier` | K3-03 |
| §6 `enable_hub_runout`, `enable_tool_runout`, `unload_on_runout`, `debounce_delay` | K1-02 |
| §6 `enable_runout_in_bypass`, `pause_when_bypass_active` | K4-02 |
| §6 `enable_sensors_in_gui` | K8-01 |
| §6 `remember_spool` | K6-05 |
| §6 hub `switch_pin: virtual`, `use_dist_hub` | K7-01 |
| §6 hub `cut*` | K7-02 |
| §6 buffer `multiplier_*`, `filament_error_sensitivity`, `led_*`; `FPS_PSF` analog buffers | K2-02 (analog buffers: not ported, note in K2-02 docs) |
| §6 `afc_unload_bowden_length` | not needed: RRF unloads by homing to the hub switch (method 0) or by the measured `[1]` (method 1); note in K4-06 docs |
| §6 `enable_buffer_tool_check` | K2-01 (toolhead checks) |
| §4 Cut.cfg extras, Park/Poop/Brush/Kick extras | K5-01, K5-02 |
| §4 `verify_macro_positions` blocking | K5-03 |
| §4 `stop.g` map reset | K6-03 |
| §4 Create System Files automation | K6-06 |
| §4 daemon timers | K0-02 |
| §2 lane state model | K0-04 |
| §2 permanent sensor binding / live state | K1-02, K2-01, K3-04, K8-01 |

## Appendix B – Hardware test log template
Use the template in IMPLEMENTATION_PLAN.md Appendix B.
