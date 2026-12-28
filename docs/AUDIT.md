# BoxTurtle_RRF – Macro Audit (RRF only)

Baseline: branch `Next` @ `cb3c7ad`, audited 2026-10-04. Every file in `sys/`, `macros/`, root `daemon.g` and
`btncmd.json` was read. Architecture and references: [maintainers/](maintainers/). The Klipper comparison
(2026-10-20) is [KLIPPER_GAP_ANALYSIS.md](KLIPPER_GAP_ANALYSIS.md); it added B57–B59 and the gap register G18–G42.

**Status column:** `open` until fixed; when fixing, change it to `fixed <commit>` so this list stays the single tracker.
**Verification (2026-10-04):** every RRF-behaviour claim was checked against RRF source (`3.7-dev` @ `72032c5`), the
Duet wiki (`wiki-content`) and dwc-gcode-core 1.36.0 – see [maintainers/RRF_NOTES.md](maintainers/RRF_NOTES.md) for the
citations and §6 below for the outcome. The implementation plan is [IMPLEMENTATION_PLAN.md](IMPLEMENTATION_PLAN.md).
Lint baseline at audit time: `docs/maintainers/tools/lint.mjs` → 49 findings / 34 errors, all listed here. **After the implementation pass (IMPLEMENTATION_PLAN Phases 1-5): 0 findings, `check_locals.py` 0 – the remaining work is hardware verification (see §7).**

## 0. Fix-first shortlist

| # | ID | Why first |
|---|---|---|
| 1 | B01 | Generated `tfree.g` errors on every tool change |
| 2 | B06 | Printer's own extruder jerk & max speed set 60× too low at boot and on every load |
| 3 | B02 | Boot error whenever the printer was shut down with a tool loaded |
| 4 | B03 | Spool unassign corrupts the record shape → next assign/write errors |
| 5 | B51 / B52 | Copying the shipped example/dev configs breaks unload / declares 3 units |
| 6 | B05 | Spool tracking indexes arrays sized for the printer's original tool count |
| 7 | B44 | Any `abort` in a tool-change macro during a print cancels the whole print (verified in source) |
| 8 | B07 | tpost leaves the nozzle 5 mm high unless the slicer re-sends Z |
| 9 | B04 | Per-lane temperatures from the slicer never work (and can corrupt state) |
| 10 | B09/B10 | Runout handling is not wired and its logic loads the wrong lane |

---

## 1. Bugs

### 1.1 Critical

| ID | Location | Problem | Impact | Suggested fix | Status |
|---|---|---|---|---|---|
| B01 | `macros/Create System Files:41` | Generated `0:/sys/tfree.g` contains `if global.AFC_features[var.unit_number][0]` – `var.unit_number` does not exist when tfree.g runs. | "unknown variable" error on every tool unload (tool change / T-1 / stop.g). | Emit `if global.AFC_features[global.Tool_to_AFC[state.currentTool][0]][0]`. | fixed (P1-01) |
| B02 | `sys/AFC/Macros/tool_load_no_files.g:6-13`; written by `save_status.g:34-36` | Uses `var.tool_number` but never declares it (only `param.A` checked). status.g contains `T<n> P0` + this call whenever a tool was loaded. | Error during boot (inside config.g → AFC.g → status.g); lane→extruder mapping not restored; tool selected at boot without verification. | `var tool_number = param.A`. Also reconsider auto-reselecting a tool at boot without checking the hub/toolhead (G04). | fixed (P1-02) |
| B03 | `macros/Spool - Unassign:44` | Resets `spool_active_data[u][l]` to a **9**-element array; schema is 12. | `Spool - Assign to Lane:93-95` (`[9]..[11]`) and `spool_write.g:37-39` → index out of range. Unassign is auto-called by `unload.g`, `Lane - Mark Unloaded`, `startup_check`. | Reset to the full 12-element default (better: a single `global.spool_empty_record`). | fixed (P1-03) |
| B05 | `sys/AFC/AFC_Units_Setup.g:341,344` vs `AFC.g:13,34` | `spool_extrusion_baseline`/`spool_unsaved_extrusion` = `vector(#tools, …)` evaluated **before** `calculate_tools.g` creates one tool per lane. | With spool tracking on, `tpost.g:103`, `tfree.g:54`, `sys/daemon.g:20` index out of range for any tool ≥ printer's original tool count. | Size by `global.AFC_unit_total_available_lanes` (or create after calculate_tools). | fixed (P1-04) |
| B06 | `calculate_tools.g:59-75,103-107`; `extruder_setup.g:49-65,93-107,116-123` | Printer extruder params are read from the OM (`jerk`, `speed` in **mm/s**) and re-applied with `M566`/`M203` (expect **mm/min**). AFC lane values are correctly ×60. Interpolation flag is also dropped from `M350`. | Printer's own extruder(s) end up with jerk and max speed 1/60th of configured, at boot and every lane load: slow retractions, capped volumetric flow. | Multiply OM jerk/speed by 60 when re-applying (or avoid re-issuing params for untouched extruders: only `M584 E` remap + set params for the AFC extruder index). | fixed (P1-05) |
| B08 | `tfree.g:170-175` | ~~Unload method 1 binds `M574 'f2 … P<hub>` but clears `M574 'f1 P"nil"`, leaving the pin bound.~~ **Not a bug:** RRF keeps one endstop object per axis and any `M574 'f… P` replaces it (EndstopsManager::HandleM574), so the pin is released. Cosmetic only – use `'f2` for consistency. | none | Optional tidy-up. | invalid (verified in source) |
| B51 | `sys/AFC/Machine/Machine_user_vars.example` (`var initial_unload = 1`, `Machine_extruder_switches = "nil"`) → `tfree.g:125-129` | Example enables initial-unload-to-switch but leaves the switch unset. | `M950 J… C"!nil"` error, then `sensors.gpIn[...]` null → tfree fails for anyone who copies the example. | Default example to `initial_unload = 0`; validate switch ≠ "nil" when 1. | fixed (P1-06) |
| B52 | `sys/AFC/AFC_Unit_Count.g` (tracked) | Repo ships a developer config `{119,120,121}` / `{4,4,2}`; docs say copy the `.example`. | Users who copy `sys/` get 3 units → CAN timeouts/errors for absent boards. | Delete from repo; `.gitignore` user files (`AFC_Unit_Count.g`, `*/AFC_user_vars.g`, `Machine_user_vars.g`, `Status/`). | fixed (P1-06) |
### 1.2 High

| ID | Location | Problem | Impact | Suggested fix | Status |
|---|---|---|---|---|---|
| B04 | `set_temp_global.g:1`; `README.md:66`, `DOCUMENTATION.md:478`; `start_print.g:52` | (a) `set global.AFC_extruder_temp[param.A] = param.B` writes a scalar into the unit row (tool used as unit index). (b) README path `0:/sys/AFC/set_temp_global.g` doesn't exist (file is in `Macros/`). (c) start_print indexes `[unit][tool]` instead of `[unit][lane]`. | Slicer per-lane temps never apply (always 220 °C or first-tool temp); if the path were fixed, tpre/tpost would error indexing a number; multi-unit → index out of range at print start. | `set global.AFC_extruder_temp[global.Tool_to_AFC[param.A][0]][global.Tool_to_AFC[param.A][1]] = param.B`; fix README path; start_print use lane index. | fixed (P1-08) |
| B07 | `tpost.g:113` | `G1 R2 X0 Y0 Z5` – never returns to R2 Z. RRF ≥3.4 no longer restores position after tool change. | Prints resume 5 mm high unless the slicer emits Z after the change. | Append `G1 R2 Z0 F…` (Duet's recommended pattern). | fixed (P1-07) |
| B09 | `Create System Files:105-119`; `sys/AFC/Macros/filament-error.g` | RRF ≥3.4 only runs `0:/sys/filament-error.g` (no extruder suffix, no automatic pause). Generator writes `filament-error<N>.g`; handler lives in `sys/AFC/Macros/`. | AFC runout handler never runs; RRF just pauses. Feature advertised as "untested" is actually disconnected. | Generate `0:/sys/filament-error.g` forwarding to the AFC handler; handler must pause itself (`M25`). | fixed (P3-01) |
| B10 | `filament-error.g` | Treats `param.D` (extruder number – always the AFC extruder) as tool (L12); `&&` should be `||` (L42); uses failed lane instead of `curLane` (L45,48); hand-rolled tool-index `countdown` loops wrong for unit ≥2 (L47-51, 69-73, 93-97, 117-121); passes lane index instead of tool to tpre/tpost (L100-101, 124-125); string concat outside braces in `M291 R"…"^{…}` (L65, syntax error); no `break` after a swap (L52-55); loads via `M98 tpre/tpost` so RRF's current tool/mixing don't change – old tool has mix `E1:0` from tfree so the new lane motor is never driven; reload check depends on prep trigger which is R2 – **verified: R2 never fires while a job is paused** (PrintMonitor `isPrinting` stays true); menu cancel checks read `input` instead of `result`. | Runout recovery would load the wrong lane, error, or print with an undriven lane. | Rewrite: tool = `state.currentTool`; use `AFC_lane_to_tool`; use real `T<n>` (or remap tool→lane, G03); `M25` pause; poll switches directly. | fixed (P3-01) |
| B12 | root `daemon.g`; `DOCUMENTATION.md:148` | Two daemons. Root one has typos (`Macine_startup_check`, `itertions`, sets undeclared `AFC_startup_check`) so its body never runs; docs tell users to copy it to `0:/sys/daemon.g`, which would replace the spool tracker. | Lost spool tracking / confusion. | Delete root `daemon.g`; merge any needed logic into `sys/daemon.g`. | fixed (P3-02) |
| B13 | `sys/daemon.g:22-25` | Negative diff resets baseline; the following un-retract counts as consumption. | Spool usage over-counted by total un-retract distance (thousands of retracts → metres). | Track a high-water mark: count only `position - maxSeen` when positive; reset only on large negative jumps (G92). | fixed (P2-09) |
| B14 | `AFC.g:60-65`, root `daemon.g:14-15`, `spool_read_all.g:44`, `spool_write.g:56`, `AFC_Units_Setup.g:313` | `AFC_lanes[u][l][4]` is documented/used as `{type, colour}` by spool code but `AFC.g` copies `[4][0]` into `[4][1]` (old "previous type" change-detector). | Colour replaced by type on every boot. | Decide one meaning; if change detection is needed, add a separate field. | fixed (P2-07) |
| B15 | `tpre.g:31,63-100` | If lane not marked loaded, tpre does nothing and exits normally (`warning_text` unused). | tpost primes air; print continues without filament. | `else` → message + `Machine_tpre_failed` + pause. | fixed (P2-01) |
| B16 | `load_with_preload.g:12,16`; `load_with_turtleneck.g:21`; `tfree.g:148-150`; `Lane - Measure Main Length:78,96` | Homing-style moves up to `AFC_max_min_axes[1]` (20 m) with no check that the endstop actually triggered; preload method uses `Machine_extruder_switches[0]` which defaults to `"nil"`. | Lane motor can grind for minutes; wrong lengths saved. | Bound distance to expected length + margin; verify `sensors.endstops[…]`/position after move; validate pins at boot. | fixed (P2-03) |
| B17 | `tfree.g:127-129` | `while switch != 1 { G1 E-5 }` has no iteration cap. | Endless retraction if the switch fails. | Cap at (input→nozzle + margin)/5 iterations, then error. | fixed (P2-03) |
| B20 | `tpost.g:61`, `tfree.g:117,135,136,180`, `startup_check.g:102,106,122,128,178` | Wrong file-name case (`LEDs.g`, `Extruder_setup.g`, `Axis_setup.g`) / wrong folders. | Works on SD (FAT), fails in SBC mode (case-sensitive). | Use exact names. | fixed (P1-09, P3-02) |
| B23 | `brush_deploy.g`, `brush_retract.g`, `brush_safe_deploy.g`, `brush_safe_retract.g`; `brush.g:48,81`; `README.md:22` | Shipped files are the author's machine (U axis 59.5/1, `G1 X115 Y200`). brush.g runs them whenever `Machine_brush[8]` is true; README says to create them in `0:/sys/AFC/` but code looks in `Macros/`. safe_* move Z to `[2]` instead of `[18]`. | Servo-brush users get unexpected U/XY moves or errors. | Ship as `.example`; fix README path; use `[18]`. | fixed (P2-08) |
| B36 | `macros/Lane - Unload:40-49` | No check that the lane is the active tool. | Pulls filament through a loaded extruder. | If `state.currentTool == t` → `T-1` first (or refuse). | fixed (P2-01, in unload.g) |
| B44 | every `abort` in `tpre.g`, `tpost.g`, `tfree.g`, `cut.g`, `kick.g`, `load_with_*`, `extruder_setup.g`, `axis_setup.g` | **Verified:** `abort` → `GCodes::AbortPrint` aborts all nested files and, on the print-file channel (where tool-change macros run during a job), calls `StopPrint` – the print is **cancelled**, not paused. The abort paths also leave `'f` visible, pins/endstops bound, LED blue. | A recoverable failure mid-print destroys the job instead of letting the user fix it and resume. | Central error handler (I07): clean up, `M25` pause when printing, message; reserve `abort` for idle-only macros. | fixed (P2-01) |
| B58 | `tpost.g` (`M591 P1 D<AFC ext> C{AFC_load_switch[u][l]}`), `filament-error.g` | Runout is sensed on the lane **load** switch. On the BoxTurtle the load switch (`EXT1..4` = `SW7..10`) sits **after** the lane's drive gears (Klipper ejects by retracting until the load sensor clears and then a further `extruder_clear_dis` 50 mm "to clear the extruder gears"; its prep load drives the motor until the load sensor sees filament). When the switch opens, the tail has already left the gears. *(hardware check)* | `T-1` in filament-error.g cannot pull the tail back with the lane motor: the hub never clears → afc_error → the print stays paused with the tail in the bowden; infinite spool cannot load the backup lane (tpre refuses an occupied hub). | Sense runout on the **prep** switch (before the gears), as Klipper does (`handle_prep_runout`: prep open while load still sees filament). The prep pin is bound as a lane-trigger `M950 J` at boot, so either free/rebind it around the print for `M591`, or keep the J and use an `M581.1` trigger on `sensors.gpIn[prepJ].value == 0` with `R1`. See [KLIPPER_GAP_ANALYSIS.md](KLIPPER_GAP_ANALYSIS.md) G19. | open - K1-02 part 1 done (hub / toolhead break monitors); the load-switch `M591` runout stays until the K1-01 hardware check (KD1) |
| B41 | `park.g:15,32-33`, `poop.g:48`, `kick.g:28-29`, `cut.g:73`, `brush.g:55`; defaults `-1` in `Machine_Vars_Setup.g` | No validation of positions; `park.g` reads `param.A` without `exists`. RRF 3.7 makes unreachable G1 targets an **error** (previously clamped). | Feature enabled with defaults → crash into limits (3.6) or error mid tool-change (3.7). | Boot-time config validation (I05). | fixed (P2-04 config_check; park.g still reads param.A unchecked) |
### 1.3 Medium

| ID | Location | Problem | Suggested fix | Status |
|---|---|---|---|---|
| B11 | `startup_check.g` (whole file); root `daemon.g` | Undeclared `AFC_hub_input_number` (L40…), `var.curLane` (L157); paths `0:/sys/AFC/Motors/…`, `0:/sys/AFC/LEDs.g`; `M291 P"…"^…` outside braces (L58); scalar assigned to vector (L139); `iterations` used for lane in message (L196); only caller is the dead root daemon, which keys it off `Machine_features[7]` (spool tracking) instead of `[6]`. | Rewrite as a boot-time check called from AFC.g (or daemon first run) when `Machine_features[6]`. | fixed (P3-02) |
| B18 | `extruder_setup.g:76-84`, `:14,44-47` | `if !global.multiple_tools` followed by **non-indented** body, then `elif`. **Verified:** single-tool → the `if` is true, lines 77-83 run, `elif` is skipped (works by accident); multi-tool → RRF throws `'elif' did not follow 'if'` (gcode-core lint flags line 84). `var.count` is always 0 so `extra_to_add=1` even for multi-tool, then index `total_extruders+2` is written → out of range. | Indent; compute array with `^` (R02). | fixed (P2-06) |
| B19 | `calculate_tools.g:20-43,94-100,138` | Distinct-tool counting is order-dependent; `var.different_tool` (a tool number) used as a **unit** index into `AFC_steppers`; `var D = {…}:{…}` is not a valid expression; **verified:** re-declaring `var D` (line 138) while the loop-body `var D` (line 122) exists throws `variable 'D' already exists`. | IDEX / multi-tool path is broken – document as unsupported or rewrite. | fixed (P2-06) |
| B21 | `kick.g:33-38` | Drops to `Machine_kick[2]` (approach Z) instead of `[3]` (kick height); `[5]` accel and `[8]` post-kick Z unused. | Use `[3]` for the sweep, `[8]` after; apply `[5]` via M204. | fixed (P2-08) |
| B22 | `purge.g:6,11-23,30` | Contains brush servo deploy code (copy/paste), de-assigns the servo pin while deployed, uses unit 0's speed, extrudes wherever the head is. | Remove brush code; require park/poop location; use current unit's speed. | fixed (P2-08) |
| B24 | `Lane - Measure First:104-111` | "Hit max distance" check runs after the 35 mm back-off, so never true; message uses string concat outside braces. | Check before retract (`machinePosition >= safety_dist - 0.1`) or check endstop. | fixed (P1-09, P2-03) |
| B25 | `Lane - Measure Main Length:70-99,106` | No trigger verification (20 m could be stored); load method 1 (lengths, no sensor) still requires the TN switch; Longboi triggers not disabled during motion. | Verify; allow manual length entry for method 1. | fixed (P2-03) |
| B26 | `cut.g:49,120,26,53,203` | Unbalanced brace `R{"…cut.g" S1` (parse error on invalid-direction path); Y error says "X"; PA captured from obsolete `pressureAdvance` and restored with `M572 D0 S…` (loses 3.7 two-slope PA, hard-coded D0); `Machine_cut_safe_margin`/`_restore_pos` unused. | Fix brace/messages; restore with `pressAdv` k0/k1/d; implement or drop unused settings. | fixed (P1-09, P4-04: pressAdv restored) |
| B30 | `tpost.g:33,101-106` | Baseline snapshotted **before** `G92 E0`; `tpost_start_extrusion` unused; prime/purge consumption never counted. | Do `G92 E0` first (or snapshot after); include purge length in usage. | fixed (P2-09) |
| B31 | `tfree.g:43-45` | Heats only when `nextTool == -1` and uses the *setpoint* (`active[0]`) not actual temp; fixed 220 °C. | Check `heat.heaters[h].current`, use lane temp, always ensure min retract temp. | fixed (P2-09) |
| B32 | `tpost.g:72`, `tfree.g:134` | Monitor created on `tools[t].extruders[1]`, removed with hard-coded `M591 D1`. | Use the same computed index. | fixed (P2-09) |
| B33 | `triggers.g:43-61` | If filament already sits on the load switch, lane is not marked loaded; failed 500 mm search is silent; hard-coded 500 mm / F2100; uses `!==` (verified valid – RRF swallows the extra `=` – but non-idiomatic). | Handle both branches; message on failure; use configured speed; `!=`. | fixed (P2-02) |
| B34 | `triggers.g:43,46`, `unload.g:65,91`, `Lane - Measure First:110,120`, `Measure Main Length:106` | `'f` OM index taken from user-set `Machine_om_axis_number` (default 3, example 4). | Detect at runtime: find `move.axes[i].letter == "f"`. | fixed (P2-02) |
| B35 | `AFC_Units_Setup.g:302`, `dc_motors.g:14-16,32-34` | DC motor outputs default to `M950 P0/P1/P2` – usually already used in config.g; re-binding silently steals them. | Default to high numbers (e.g. 20-22) and document. | mitigated (P3-10: config_check warns when an output is already used; the default numbers are unchanged) |
| B38 | `Create System Files:63-93` | Buffer triggers set mix 0.95/1.05 on rising edges only; never return to 1:1. | Add falling-edge triggers (S0) that restore 1.0, or proportional logic (G08). | fixed (P2-09) |
| B39 | `start_after_delay.g:102`; `start_print.g:37-41` | Checks `global.Cancelled` (never declared) instead of `Machine_cancelled`; over-indented lines after `M291`. | Use `Machine_cancelled`; fix indentation. | fixed (P1-09) |
| B40 | `stop.g:7,17,21` | Hard-coded `M106 P0`, `G1 X60 Y115`, `M568 P0` only. | Use park location / tool fan / all tools. | fixed (P3-10) |
| B46 | `AFC_Units_Setup.g:185-186` | Default `hub_load_distance[0]` (35) equals `hub_retract_distance` (35); comment says it should be 5–10 mm larger. | Default `{45,5}`. | fixed (P2-04) |
| B47 | `tpost.g:45-48` | Prime of up to 125 mm at lane load speed (35 mm/s) straight through a hot nozzle when cut is disabled. | Fast to melt zone, then extruder-limited speed. | fixed (P2-09) |
| B48 | `tpost.g:45-46` + `poop.g:40-43` | With cut enabled, prime only reaches the cutter; the old stub (cutter→nozzle minus retract, ~60 mm) is pushed out first, so a 72 mm poop purges only ~12 mm of new filament. | Define purge as "new filament through nozzle" and add stub length. | fixed (P3-05) |
| B56 | `calculate_tools.g:122-141` | Every AFC tool is created with `G10 P<t> X0 Y0 Z0` and no `X`/`Y` axis mapping, so the printer tool's offsets (`tools[t].offsets`) and IDEX axis mapping (`tools[t].axes`, e.g. U used as X) are lost when the AFC tools replace it. | Copy both from the printer tool the unit feeds (plan P2-06). | fixed (P2-06, needs IDEX hardware check) |
| B57 | `sys/daemon.g` (`var u = global.Tool_to_AFC[move.motionSystems[0].currentTool][0]`) | Spool usage is deducted from the current tool's **native** lane (`Tool_to_AFC`) instead of the lane it draws from (`AFC_tool_map`). tfree.g and the low-spool block of the same daemon use `AFC_tool_map`. After `Lane - Map Tool` or an infinite-spool swap the wrong spool is debited and the wrong spool file is written; tfree then debits only the last chunk from the right spool. | Use `global.AFC_tool_map[currentTool]` for `u`/`l`. | fixed a7b6211 (daemon.g debits AFC_tool_map[t]'s lane; tool guarded < #AFC_tool_map) |
| B60 | `boot_check.g` ("Keep it loaded": `T{var.tool} P0` + `tool_load_no_files.g`) | The tool is reselected without tpost, so `tool_sensors.g B1` never runs: no buffer triggers, no buffer fault trigger, no runout monitor. A print started after "Keep it loaded" runs without buffer correction or runout detection (see B61). | Call `M98 P"0:/sys/AFC/Macros/tool_sensors.g" A{var.tool} B1` after `tool_load_no_files.g`, as `Lane - Set Loaded In Toolhead` does. | fixed (new `tool_rearm.g`: boot_check Keep, start_print, Lane - Set Loaded; K-plan B60/B61) |
| B61 | `sys/start_print.g` (`T{param.K}`) | When tool K is already selected (boot "Keep", `Lane - Set Loaded In Toolhead`, or a previous print), RRF does not run tpre/tpost, so nothing re-arms the in-print sensors or re-checks the lane – the same effect as B60 for any print whose first tool is already loaded. | Before `T{param.K}`: if `move.motionSystems[0].currentTool == param.K`, run `tool_sensors.g A{param.K} B1` (and the spool-tracking baseline from tpost) instead of relying on the tool change. | fixed (new `tool_rearm.g`: boot_check Keep, start_print, Lane - Set Loaded; K-plan B60/B61) |
| B62 | `AFC.g` (initial unload 1 binds `Machine_extruder_switches[0]` as `M950 J`) + `load_with_preload.g` / Measure Main Length (`M574 'f2 P{same pin}`) | RRF gives a pin to one user (`IoPort::Allocate`: shared input is only for `PinUsedBy::temporaryInput`, which nothing uses), so load method 2 together with initial unload 1 fails with "Pin is not free". Found while doing K2-01 | `config_check.g` now warns about the combination (K2-01); the toolhead sensor before the gears stays an input only with initial unload 1. A real fix would bind the `'f2` endstop by input number (not verified for axes) | warned (K2-01), open |
| B63 | `macros/Spool - Create` (density prompt, `M291 … S5`) | S5 is an integer input, so a density such as 1.24 was truncated to 1 | Use `S6` (float) - fixed in K6-01 together with the table suggestion | fixed (K6-01) |
| B49 | `tfree.g:173` vs `Lane - Measure First:105` | Method-1 unload backs off `hub_retract-10`; measurement used full `hub_retract` → park position differs from `[1]`. | Use the same distance. | fixed (P2-09) |
### 1.4 Low / cosmetic

| ID | Location | Problem | Status |
|---|---|---|---|
| B27 | `tfree.g:81` | Homing check tests X twice, never Z. | fixed (P1-09) |
| B28 | `Create System Files:137` | `M47 "0:/spools"` is not an RRF command (`M470 P"0:/spools"`). | fixed (P1-09) |
| B29 | `debug.g:4`, `AFC_Units_Setup.g:384`, `Machine_Vars_Setup.g:20` | debug.g reads `AFC_debug` (hard-coded false); user `Machine_debug` is never read. Messages prefixed "Line Number". | fixed (P5, debug.g reads Machine_debug) |
| B37 | `unload.g:2,37` | `param.B` documented but ignored; `first_length` holds total length. | fixed (P2: unload.g header documents that B is ignored) |
| B42 | `Spool - Assign to Lane:102` | `AFC_lanes[..][4]` sync commented out → type/colour show only after reboot or first spool write. | fixed (P2-07) |
| B43 | `AFC_setup.g:26-28` | Comment says R2 = rising edge; R2 = only when not printing. | fixed (P5) |
| B45 | `tpre.g:3-12`, `tpost.g:9-11`, `tfree.g:5-14`, `triggers.g:6-17`, `unload.g:4-15`, `startup_check.g:7-16`, `Lane - Unload:3-14`; `Lane - Mark Loaded:2,25,39`; `Lane - Measure First:28`, `Report*:37` | Header feature-index lists don't match `Machine_features`; copy/paste prompts ("mark as Empty" in Mark Loaded / Measure First); M291 `F0` comment wrong. | fixed (P5; the stale feature lists and copy/paste prompts were corrected) |
| B50 | `leds.g:104-107` | One `M150` per LED over CAN (24+ commands per refresh on Longboi). | fixed (P3-07) |
| B53 | `AFC_user_vars-*.example:111-135` | Commented example trigger/J numbers don't match the automatic allocation. | fixed (P2-04) |
| B54 | `sys/start_after_delay.g:99` | `M118 S"Print start time is " ^ var.RunTime` – concatenation outside braces; RRF reads the rest as parameters (gcode-core lint: unknown parameters V, A, U, N, I). | fixed (P1-09) |
| B59 | `tip_form.g` (ramming: `G1 E{var.ram_len}` then `G1 E{-var.ram_len}`) | Ramming extrudes the ramming length and immediately retracts the same length, and `AFC_tip_retracted` ignores it. The reference algorithm (Klipper `AFC_form_tip`, Prusa) only pushes, in 14 steps of rising speed, before the separation move; it also restores the temperature afterwards. | fixed (K1-03: tip_form.g ported from Klipper) |
| B55 | `AFC_Units_Setup.g:115`, user-vars examples:298 | **Keep the `+0.0001`.** RRF rounds `10*x` to the nearest driver (±0.002, so truncation was never the issue), but a number written without a decimal point is an **integer**, and an integer driver id inside an array (`M584 E{array}`) is read as main-board driver *N* (`ConvertToDriverId`: `DriverId(0, n)`) – `119` becomes driver `0.119`. The offset guarantees a float so the `.0` lane survives. Remaining gap: user overrides written as integers (`{0,1,2,3}`) break lanes 1-3 (119+1 = board 120) – document "always write `0.0, 0.1, …`" in the examples and check it in config_check (P2-04). | info |

---

## 2. Improvements (code quality, robustness, maintainability)

| ID | Improvement | Where |
|---|---|---|
| I01 | Replace every hand-rolled "countdown" tool-index loop with `global.AFC_lane_to_tool[u][l]`. | filament-error, startup_check |
| I02 | Precompute an LED→lane map once at boot; leds.g and Test - LEDs use it; batch contiguous LEDs per lane with `M150 … S<count>`. | leds.g, Test - LEDs |
| I03 | `lane_motion_begin.g A<t>` / `lane_motion_end.g`: axis_setup + unhide + Longboi trigger disable, and the inverse (free endstops, hide, re-arm triggers, M18). Removes ~8 copies and guarantees cleanup. | triggers, unload, Measure*, Unload to Hub, tpre, tfree |
| I04 | Auto-detect the `'f` axis index; drop `Machine_om_axis_number`. | B34 sites |
| I05 | `config_check.g` at boot: positions ≠ -1 for enabled features, pins ≠ "nil" for chosen load/unload methods, lengths measured for loaded lanes, unit count vs CAN boards present (`boards[]`), output/J/trigger collisions. | AFC.g |
| I06 | Bound every search move (expected length + margin) and verify the switch state afterwards. | load_with_*, tfree, Measure* |
| I07 | Single `afc_error.g A"<msg>" T<t>`: red LED, free pins/endstops, hide `'f`, `M25` if printing, M291 message. Replace bare `abort`. | all |
| I08 | Move spool unassign logic into `sys/AFC/Macros/spool_unassign.g` (sys code must not depend on `0:/macros/` names with spaces). | unload, Mark Unloaded, startup_check |
| I09 | Spool id index (`0:/spools/index.g` or `global.spool_next_id`) instead of 100 `fileexists()` per menu; allow ids >99. | Spool - * |
| I10 | daemon: high-water-mark accounting (B13), `while true` + `G4 S2` loop for finer tracking, flush on pause/stop. | sys/daemon.g |
| I11 | Rename the "spoolman" globals/flags to `spool_tracking` (no Spoolman integration exists); keep a migration shim for status files. | everywhere |
| I12 | Named index globals for magic indices (e.g. `global.MF_CUT = 1`) or at least one canonical table referenced from every header (remove the wrong copies, B45). | headers |
| I13 | Generated files: write correct tfree (B01), `0:/sys/filament-error.g` (B09), and optionally `pause.g`/`resume.g`/`cancel.g` hooks (G07). | Create System Files |
| I14 | Two-stage prime in tpost (B47); `G1 R2 Z0` finish (B07). | tpost |
| I15 | DC motors: PWM speed (`M950 P… Q<freq>`, `M42 S0.x`), also assist during loading. | dc_motors |
| I16 | Use `M291 … J2` and test **`result == -1`** on the next line (verified: J2 cancel sets `result` = -1, `input` is undefined; J1 cancel ends the macro, so current `if input == -1` checks after J1 are dead code). | all menus |
| I17 | Ship `Machine_user_vars.example` fully commented like the unit example, so copying it overrides nothing by default (B51). | example |
| I18 | Consolidate cut.g: compute direction vector once, final pass = last loop iteration with rip flag; delete the triplicated direction blocks. | cut.g |
| I19 | Remove unused globals/vars (`AFC_current_tool`, `AFC_unload_input_numbers`, `Machine_last_tool`, `Gcode_bed_temp`, `Gcode_hotend_temp`, unused locals) or implement them. | various |
| I20 | Calculate E-driver arrays by concatenation (R02) – removes `extra_to_add`/index arithmetic that caused B18/B19. | calculate_tools, extruder_setup |
| I21 | Avoid re-issuing `M584 E` + all E params on every load; only remap the AFC extruder driver and set its params (also fixes B06 exposure). *(verify M584 E partial remap semantics)* | extruder_setup |

## 3. Missing or incomplete features

**Implementation status (after the plan):** G01 tip forming (P3-09) · G02 runout + infinite spool (P3-01, P3-04) · G03 tool→lane map (P3-03) ·
G04 boot check + startup check (P2-11, P3-02) · G05 pre-print validation (P3-08) · G06 slicer purge length (P3-05) · G07 cancel behaviour
(`Machine_unload_on_cancel`, park position; pause/resume hooks left to the user's pause.g/resume.g) · G08 buffer control (both edges,
fault trigger; P3-06) · G09 lane metadata (`Lane - Set Filament`, LED colours; btncmd still unit 0) · G11 `Lane - Park` (auto-eject not
done) · G13 DC speed/PWM and load assist (the hub-recovery part of G13 is `boot_check`/`Lane - Unload to Hub`) · G14 LED states (red on
error, yellow attention, filament colour) · G15 IDEX stage 1 (one motion system) · G16 `afc.log` · open: G10 weight-based tracking /
Spoolman, G12 jam detection (only the buffer fault trigger), G17 per-filament defaults.

**Klipper comparison (2026-10-20):** gaps G18–G42 (toolhead sensors, prep-switch runout, buffer parity, print current,
espooler assist, load speed profile, recovery macros, bypass, removal detection, stats, stress test, hooks, …) are in
[KLIPPER_GAP_ANALYSIS.md](KLIPPER_GAP_ANALYSIS.md) §8 with priorities; §9 there is the recommended order.
**Implemented (2026-10-20, hardware checks H21–H23):** G21 lane print current (`AFC_print_current`), G23 two-stage load
(`AFC_long_move_speed`, `AFC_load_undershoot`; no quiet mode), G24 recovery macros (`Lane - Move`, `Lane - Set Loaded In Toolhead`,
`Lane - Clear Toolhead`; tpost/tfree now arm/disarm the in-print sensors through `tool_sensors.g`).

| ID | Gap | Notes |
|---|---|---|
| G01 | **Tip forming** for printers without a cutter | All `Machine_tip_*` settings exist but nothing uses them. README says "highly recommended to run with a cutter". |
| G02 | **Runout + infinite spool** end-to-end | Not wired (B09), broken logic (B10), `AFC_lanes[..][3]` continuous flag has no UI/config. |
| G03 | **Tool → lane remapping** | Tool n is hard-wired to lane n; no way to map slicer T0 to an arbitrary lane or swap lanes for a job. Needed for G02. |
| G04 | **Boot consistency / power-loss recovery** | startup_check broken (B11); status.g tool restore broken (B02); no interplay with `resurrect.g`. |
| G05 | **Pre-print validation** | start_print doesn't check that every tool the job uses has a loaded, measured lane with enough filament (could pass used tools from the slicer or use `job.file.customInfo`, R13). |
| G06 | **Slicer-driven purge volumes** | poop uses a fixed length; `purge_length_modifier/addition` unused; no flush matrix. |
| G07 | **Pause / resume / cancel awareness** | No AFC pause.g/resume.g/cancel.g handling; cancel → stop.g → T-1 full unload. |
| G08 | **Buffer control** | Bang-bang ±5 % mix only while printing, never returns to 1:1 (B38); no TN fault detection (both switches / stuck). |
| G09 | **Lane metadata UI** | No macro to set type/colour/temperature per lane; LED doesn't show filament colour (`hex` stored, unused); btncmd covers unit 0 only and needs `filamentList.json` (not in repo). |
| G10 | **Weight-based spool tracking / Spoolman** | density/empty weight stored but no mm→g conversion; DOCUMENTATION claims a Spoolman server integration that doesn't exist (RRF has no HTTP client; would need an SBC/DSF plugin). |
| G11 | **Lane convenience ops** | "Load all lanes to park", "Unload all", eject when prep switch released, re-park after manual handling. |
| G12 | **Jam/clog detection** during print | Only load-switch runout; no motion monitoring. |
| G13 | **Hub recovery in tpre** | Hub occupied → abort; could identify and retract the offending lane. |
| G14 | **LED states** | No error-red on failure paths, no blinking/attention, no distinct "loaded in toolhead". |
| G15 | **Multi-tool / IDEX / motion systems** | Partially scaffolded (`tool_and_motion`), broken (B19); RRF 3.7 drops multiple motion systems on Duet 3 Mini. |
| G16 | **Event logging** | No `M929`/file log of AFC events for diagnosis. |
| G17 | **Per-filament defaults** | No temperature/purge defaults by filament type when the slicer doesn't supply them. **Done: K6-01.** |

## 4. RRF 3.6 / 3.7 features to adopt

**Adopted:** R01/R02 `[ ]` literals everywhere in the macros (the maintained files; user files written in the old style still work), R03 per-lane
persistence with array `echo` (spool files keep their own escaping), R05 `M574 E` (initial unload), R07 `M581.1` (buffer fault, low spool),
R09 limit validation (config_check, cut/kick), R10 `pressAdv`, R11 `move.motionSystems[0]`. Not used: R04, R06, R08, R12-R15 (optional).

**Decided (D1, 2026-10-04): RRF 3.7 is the minimum firmware**, so everything below may be used. Order in IMPLEMENTATION_PLAN.md Phase 4.

| ID | Feature (version) | Use it for | Targets |
|---|---|---|---|
| R01 | `[ ]` array literals; empty `[]`; single `[x]` without trailing comma (3.7) | Remove the "must be followed by a comma" rule from user files; clearer defaults. | AFC_Unit_Count(.example), all user-vars examples, every `{…}` literal |
| R02 | `^` concatenates arrays (3.7) | Build arrays instead of pre-sizing + index arithmetic: `M291_data[2][u] = M291_data[1][u] ^ ["All"]`; E-driver lists `= printerDrivers ^ [laneDriver]`; spool id lists; LED runs. | AFC_Units_Setup, calculate_tools, extruder_setup (fixes B18/B19 class), Spool - * |
| R03 | `echo` writes arrays as `[…]` with quoted strings (3.7) | Per-**lane** persistence lines: `echo >>f "set global.AFC_lanes[0][1] = ", global.AFC_lanes[0][1]` → drops manual `""""` quoting. **Verified limits:** a string expression is capped at 256 chars and a line at 255, and embedded `"` are not escaped – so never echo a whole multi-unit array on one line, and keep `"` out of user strings. | save_status, spool_save_status, spool_write, Spool - Create |
| R04 | `exists(E[n])`/`exists(E.f)` return false; `null` propagation (3.7) | Simplify user-override merge loops and optional-field checks. | AFC_user_vars examples, OM probing |
| R05 | `M574 E` binds a `M950 J` input to stop `G1 H1 E` moves (3.7) | Native "extrude until toolhead sensor" / "retract until clear": replace tfree's unbounded `G1 E-5` loop (B17); allow loading to a toolhead sensor then a fixed distance to nozzle. | tfree, load_with_preload, tpost prime |
| R06 | `M950 J C"fm<N>.switch"`; `sensors.filamentMonitors[].filamentPresent` (3.7) | Read lane/toolhead presence through the filament-monitor object without re-binding pins. | tpost/tfree monitor handling, runout |
| R07 | `M581.1` trigger on an OM expression becoming true (3.7) | Event-driven: low-spool warning, buffer stuck detection, hub-occupied detection, replacing parts of daemon polling *(verify syntax)*. | sys/daemon.g, buffer |
| R08 | `M116 P` with multiple tools (3.7) | Wait for all tools a job uses at start. | start_print |
| R09 | Out-of-limit G1 is an error (3.7) | Must validate configured positions (B41/I05); check `'f` H4 moves past `M208`. | park, poop, kick, cut, brush, tfree |
| R10 | Two-slope PA `move.extruders[].pressAdv` (3.7) | Save/restore k0/k1/d in cut.g (B26). | cut.g |
| R11 | `move.motionSystems[]` (3.7; `state.currentTool` obsolete) | Future-proof tool queries (low priority). | all |
| R12 | `take/drop/find` (3.6), `M291 J2` (3.6) | Pin-prefix handling; graceful cancel (I16). | pins, menus |
| R13 | `;customInfo key=value` in job header → `job.file.customInfo` (3.6) | Slicer can pass used tools, purge volumes or lane mapping to start_print (G03, G05, G06). | start_print, poop |
| R14 | `fileread()` (3.5) | Read spool/index files without executing them. | spool macros |
| R15 | Error messages include file name (3.7) | Reduce the "Aborting macro. Line …" M291 boilerplate. | all |

## 5. Documentation inaccuracies (README.md / DOCUMENTATION.md)

| ID | Statement | Reality |
|---|---|---|
| D01 | Slicer change-filament G-code calls `0:/sys/AFC/set_temp_global.g` | File is `0:/sys/AFC/Macros/set_temp_global.g` and is broken (B04). Fixed in P1-08 (README/DOCUMENTATION path corrected). |
| D02 | Copy root `daemon.g` to `0:/sys/daemon.g` | Would replace the working `sys/daemon.g` (B12). **Fixed (P5).** |
| D03 | Feature flags `global.AFC_brush`, `global.AFC_cut`, …; `global.AFC_load_method`/`AFC_unload_method`; `global.AFC_debug` in Machine_user_vars | Real config: `Machine_features[0..8]` array; load/unload method per unit in `AFC_features[u][1..2]`; debug flag not user-settable (B29). **Fixed (P5).** |
| D04 | Boot sequence lists `startup_check.g` | Never runs (B11). **Fixed (P5).** |
| D05 | Spoolman server integration, "configure server address" | Local SD spool tracking only (G10). **Fixed (P5).** |
| D06 | cut.g "progressively increased motor current" | Fixed optional current boost. |
| D07 | Brush deploy/retract files go in `0:/sys/AFC/` | Code looks in `0:/sys/AFC/Macros/`; shipped files are machine-specific (B23). **Fixed (P5).** |
| D08 | Tool-change diagram shows tfree after tpost | RRF order is tfree → tpre → tpost. **Fixed (P5).** |
| D09 | README: rename `AFC_user_vars_example.g` in the AFC folder | Files are `sys/AFC/0/AFC_user_vars-<board>-4_lanes.example` → `sys/AFC/0/AFC_user_vars.g`. **Fixed (P5).** |
| D10 | Filament runout "implemented but untested" | Not connected (B09). **Fixed (P5).** |
| D11 | Copy all of `sys/` | Overwrites user config with the dev `AFC_Unit_Count.g` (B52). **Fixed (P5).** |
| D12 | Requires RRF 3.6+ | Now **RRF 3.7+** (decision D1); 3.7 also changes out-of-limit move behaviour (R09) – state the tested versionns. **Fixed (P5).** |

## 6. Verification results (RRF 3.7-dev @ 72032c5, wiki-content, dwc-gcode-core 1.36.0)

| # | Question | Result | Evidence |
|---|---|---|---|
| 1 | if / non-indented lines / elif (extruder_setup.g) | Works only when the `if` is true; throws `'elif' did not follow 'if'` otherwise (multi-tool). B18 confirmed. | StringParser.cpp 405-420, 630-653; gcode-core `structure/document-error` |
| 2 | `abort` in a tool-change macro during a print | **Cancels the print** (AbortPrint → StopPrint). B44 raised to High. | StringParser.cpp 851-878; GCodes.cpp 3507-3522 |
| 3 | `T-1 P0` inside tpost.g | No guard: starts a nested tool change and overwrites `newToolNumber`. Avoid (plan task P1-07). | GCodes2.cpp HandleTcode |
| 4 | `G1 H4 'f-20000` beyond `M208 'f-500` on 3.7 | Safe: H-moves skip limit checks. Normal G1 to out-of-limit targets now throws (B41). | GCodes.cpp 2598-2662 |
| 5 | Float driver ids | Rounded to nearest (`lrintf(10*x)`, ±0.002) since 3.4. An **integer** value in an array is board-0 driver N, so the `+0.0001` (which forces a float) stays (B55). | StringParser.cpp 2055-2080; ExpressionParser ConvertToDriverId; NumericConverter FitsInInt32 |
| 6 | echo round-trip of arrays (3.7) | Works with `[…]` and quoted strings, but 256-char expression / 255-char line limits and no `"` escaping (R03 revised). | ObjectModel.cpp 30-182; Configuration.h 165 |
| 7 | `M584 E` mid-print | M584 waits for standstill on all motion systems first. Effect on extruder 0 position/PA still needs a hardware check. | GCodes3.cpp DoDriveMapping |
| 8 | `var` inside `while` | Fine per iteration; re-declaring an outer name errors (B19). | GCodeMachineState.cpp 376-386; StringParser.cpp 738-746 |
| 9 | `M581 … R-1` disarm | Valid – sets condition -1, trigger skipped. R2 triggers don't fire while paused. | TriggerItem.cpp 39, 220-226; PrintMonitor.cpp 346-358 |
| 10 | `M574 'f1 P"nil"` after `'f2` | Releases the pin (one endstop per axis). B08 invalid. | EndstopsManager.cpp HandleM574 |
| 11 | filament-error.g | `0:/sys/filament-error.g`, D = extruder, no auto-pause. B09/B10 confirmed. | Event.cpp 91-112; GCodes3.cpp 1408-1450 |
| 12 | `M291` cancel | J1 ends the current macro (or stops the print from a job file); J2 → `result` = -1. I16 revised. | GCodes7.cpp 33-40, 151-154; GCodeBuffer.cpp 1306-1320 |
| 13 | `M47`, `M470` | `M47` unknown; `M470 P"…"` mkdir; file writes create folders anyway. B28 confirmed. | GCodes2.cpp 3380; FileStore.cpp 92 |
| 14 | `!==`, `&`, `{e}` vs `{e,}` | All as documented in RRF_NOTES §1. | ExpressionParser.cpp |
| 15 | `home'f.g`, `''` in strings | Correct. | Kinematics.cpp 184-195; StringParser InternalGetQuotedString |

Still hardware-only: #7; Longboi trigger/interrupt behaviour; actual mixing-extruder and buffer behaviour during a print;
CAN timing of per-LED `M150`; physical lengths and sensor polarities.

## 7. Hardware verification checklist (nothing below could be run without a printer)

Give each item to a tester with the template in IMPLEMENTATION_PLAN.md (Appendix B). Everything was checked by reading the RRF source
and with the linter only.

| # | Test | Covers |
|---|---|---|
| H1 | Run *Create System Files → tfree*, open `0:/sys/tfree.g`, `T0` → `T-1`: no "unknown variable" | B01 |
| H2 | Note `M566`/`M203` for E0 from config.g; reboot; same values at boot and after `T0` | B06 |
| H3 | Load `T0`, reboot: no error from status.g; boot dialog appears ~10 s after boot; each of Keep / Unload / Leave does what it says | B02, P2-11 |
| H4 | Spool: create → assign → unassign → assign again; `T3` + 50 mm extrusion + 15 s: no daemon error; `T-1` writes the spool file | B03, B05, B13 |
| H5 | Mid-print tool change: the first move after it prints at layer height | B07 |
| H6 | Slice two colours with different temperatures; tpre heats to each slicer temperature | B04 |
| H7 | Start a print with T1's lane marked empty: the print **pauses** at the change with a message and a red LED; mark loaded, resume | B44, B15 |
| H8 | Unplug the hub switch and run a load: it stops after first-length + 100 mm with an error, not grinding | B16 |
| H9 | Enable kick with the default `-1` positions: one boot message, no crash | B41 |
| H10 | With a 4th axis added (or `Machine_om_axis_number` wrong) the trigger load still stops at the load switch | B34 |
| H11 | Initial unload 1 with an extruder input switch: `G1 H1 E-x` stops when the switch clears (mixing tool!) | B17 |
| H12 | Boot with an old `spool_status.g`: assignments survive and the file is rewritten | D6 migration |
| H13 | Multi-tool/IDEX: `M584 E` with several AFC extruders, offsets and axis mapping per tool, `M567` per tool (T0 then T4) | B18/B19/B56 |
| H14 | Pull filament out of the current lane during a print: pause, unload, backup lane takes over (or the menu); resume prints again | B09/B10, P3-04 |
| H15 | `Lane - Map Tool` swap, then a print with both tools; a mapped tool debits the mapped lane's spool | P3-03, B57 |
| H16 | Buffer: advance switch → 0.95, released → 1.0; both switches at once → pause | B38, P3-06 |
| H17 | LEDs: colours per lane, reversed strip, filament colour, `Test - LEDs` | B50, P3-07 |
| H18 | Tip forming without a cutter; slicer purge length (`C`); low-spool warning | P3-09, P3-05, P4-05 |
| H19 | DC motor at `AFC_dc_speed` < 1 (PWM) and `AFC_dc_load_assist` | P3-10 |
| H20 | Cancel a print: stop.g unloads (or not with `Machine_unload_on_cancel = false`) | G07 |
| H21 | Set `AFC_print_current[0] = 400` (lane current 1000). Load T0: `M906` and the object model show 400 mA on the AFC extruder (E1) after tpre; the lane still feeds while printing a 50 mm extrude. `T-1`: 1000 mA again before the cut/retract (`extruder_setup.g B2`); the following `'f` unload runs at 1000. Boot-check *Keep it loaded* and `Lane - Set Loaded In Toolhead` also give 400. With 0: nothing changes | G21 |
| H22 | Measured lane, load method 0 and then 2: tpre first runs fast (`AFC_long_move_speed`, capped by `AFC_steppers[6]`) and slows to the load speed `AFC_load_undershoot` mm before the TN / extruder switch, then stops on it; load time drops. Shorten the undershoot until the switch triggers during the fast stage: the `H4` stops there, the second `H4` does not move, the load still passes and the filament is not pushed past the switch. An unmeasured lane and `AFC_long_move_speed = 0` home all the way at the load speed as before | G23 |
| H23 | `Lane - Move`: +50 and −50 mm per menu and with `A0 D-50` (DC motor rewinds when enabled); refused during a running print, works while paused and with `F1`; Longboi lane triggers still fire afterwards. Pause a print, run `Lane - Clear Toolhead`: `T-1 P0` without tfree, buffer J inputs freed (`M950 J<n>` free again), no `M591` monitor on the AFC extruder, `AFC_loaded_tool = -1` in status.g. Load the filament by hand, `Lane - Set Loaded In Toolhead`: tool selected without tpre/tpost, `M584`/`M567` show the lane driver at 1:1, buffer triggers + runout monitor active after resume (pull the filament: runout fires), status.g records the tool; with another tool selected it is cleared first | G24 |
| H24 | Boot-check *Keep it loaded*, then start a print whose first tool is that tool: buffer triggers and the runout monitor are armed (`M581`/`M591` visible in the object model; pull the filament → runout fires; advance the TurtleNeck → `M567` factor changes). Spool deduction starts from the print start (no deduction for the previous print's E position) | B60, B61 |
| H25 | `echo global.AFC_lane_state` after inserting a filament (1 for that lane), `T0` (2 once tpost is done), `T-1` (1), `Lane - Unload` (0); `Lane - Measure First` shows 6 while it runs and 1 afterwards; force a failure (unplug a switch) → 7 for that lane | K0-04 |
| H26 | K1-02 part 1: (a) pull the filament out between the hub and the toolhead during a print (prep and load still see filament): the print pauses within ~1 s, message *Break or jam between the lane and the hub*, lane LED red, `AFC_lane_state` 7, no lane swap and nothing unloaded; after fixing, Resume continues. (b) With the toolhead sensor bound (`Machine_features[8]=1`, `Machine_extruder_switches[0]`): hold the filament back at the toolhead → *between the hub and the toolhead*. (c) Cut the filament behind the lane (runout): the old `M591` flow still runs (T-1, backup lane or menu). (d) `Machine_runout[3] = false` and no backup lane: runout pauses and nothing is unloaded. (e) Run `Lane - Unload` / `Test - Hub Switch` on another unit during a print: no trigger fires. (f) After a print ends, `M581`/`M950` show the hub input free within a second (`echo sensors.gpIn[<hub J>]` is null) | B58 part, G19 |
| H27 | Tip forming without a cutter (`Machine_tip_forming = true`, ramming 20): run `Test - Tip Forming` hot and pull the filament: a clean cone tip, no blob; the heater returns to its previous temperature afterwards; `T-1` with it enabled unloads with the tip and the remaining retraction matches (no 5-10 mm of filament left in the hot zone) | B59, H18 |
| H28 | Buffer (K2-02): during a print the TurtleNeck travels between both switches instead of resting on one (`echo global.AFC_buffer_state` flips, `M567 P<t>` shows 0.9 / 1.1 and keeps it after release). `Buffer - Settings` sensitivity 5, hold the filament between hub and TurtleNeck: pause *AFC NOT FEEDING* after ~60 mm of extrusion; push so the advance switch stays hit: *CLOG DETECTED*. `Buffer - Disable` → `M567` shows 1:1 and nothing pauses; `Buffer - Enable` restores it. Latch false + factors 0.95 / 1.05 reproduces the old behaviour. Both switches at once still pause (fault trigger) | G20, replaces H16 |
| H29 | Toolhead sensors (K2-01): with `Machine_extruder_switches[1]` set, `T0` completes and `echo sensors.gpIn[<J>]` shows the sensor active; with only `[1]` configured the prime extrudes extra 10 mm steps until it triggers (set it to a pin that never triggers: pause *did not reach the toolhead sensor after the gears* after 40 mm); hold the filament in the extruder during `T-1`: retries (`Machine_tool_unload[0]`), then pause *stuck in the toolhead*; with initial unload 1 and a load method 0/1 a short lane length gives *did not reach the toolhead sensor* | G18, B62 |
| H30 | Kick (or park/poop/brush/cut) enabled with its position still -1: the first tool change pauses with *the kick feature is enabled but its position is not set* before any move; disabling the feature or setting the position lets it continue | K5-03, H9 |
| H31 | Pull the filament out of a parked, idle lane: within ~1 s its LED turns red, `AFC_lanes` shows it empty and the spool is unassigned; wiggle it without removing it: nothing changes; `Lane - Move` -50 past the prep switch and feed it back in: still loaded. Mark a lane loaded by hand with no filament and select its tool: pause *has no filament at the load switch*, the lane is marked empty, nothing moved. After re-running Create System Files, inserting filament still loads and parks it (rising edge) | G26, K3-04 |
| H32 | Quiet mode (`AFC - Quiet Mode` on, 30 mm/s): a tool change and `Lane - Move` are audibly slower and no lane move exceeds 30 mm/s; off restores the old speeds (`echo global.AFC_load_retract_speed`). Block the bowden 50 mm short of the TurtleNeck of a measured lane: *stopped short of the switch, backing up and retrying*, then a pause if it still fails (also for load method 2) | G23, K3-02 B |
| H33 | Lane type "PETG" and no slicer temperature: `T<n>` heats to 235 (PLA 210, unknown type 235); during a print the slicer's temperature is used; `Machine_lower_temp_on_change = false`: changing to a cooler lane leaves the nozzle hot. `Spool - Create` with density 0 uses the table value (1.23 for PETG) and 1.24 typed in is kept | G17, K6-01 |
| H34 | Create `0:/sys/AFC/user/post_load.g` with `M118 S{"hook " ^ param.A ^ " " ^ param.U ^ " " ^ param.L}`: it prints after every tool load; same for `pre_load`, `post_unload`, `post_prep` (insert a filament). A `park.g` in that folder replaces the AFC park (from tpost and tfree); `load_0_0.g` / `unload_0_0.g` replace the lane 0 load / retraction; without the files nothing changes | G29, K6-02 |
| H35 | `AFC - Prep`: pull a lane's filament by hand to its prep switch only (not parked) and run it: the lane is fed and parked, the summary says 1 lane; with a tool loaded it skips the hub check and does not touch the tool's lane; refused during a print. `Test - Lanes`: 3 rounds over all loaded lanes complete (order changes between rounds); unplug a hub switch: it stops at the first failure and names the lane | K4-05, G28 |
| H36 | Copy the two example files to `0:/sys/`. Pause a print: Z rises by `Machine_zhop`, the head goes to the park position. Runout (or any AFC error pause), fix, Resume: the head returns over the pause position at the hop height and lowers; the first moves continue at the same layer height. With `Machine_reset_map_on_end = true`: swap a tool with `Lane - Map Tool`, finish a print with unload on: the map and backups are back to defaults | G38, K6-03 |
| H37 | Cutter extras (K5-01), each on its own: `Machine_cut_safe_margin = [30,30]` and a head parked beyond the pin: it goes to the clear point first, and leaves through it; `Machine_cut_location` with a Z; the pin servo extends before and retracts after the cut and the pin is free afterwards; `Machine_cut_restore_pos = true` returns over the start position then down; `Machine_cut_accel`; with skew compensation set (`M556`), `echo move.compensation.skew` is identical before and after a cut | G33, K5-01 |
| H38 | Park/poop/brush extras (K5-02), each once: `Machine_park_zhop = 5` lifts before the park move; `Machine_park_z_low` lowers after; `Machine_purge_cool_time = 5` waits after each blob; `Machine_purge_restore = true` returns to the start; `Machine_brush_order = 1` brushes after the poop and after the kick (two wipes with both enabled), 0 once at the end | K5-02 |
| H39 | Espooler (K3-03, DC-motor units): with `AFC_espooler[0] = [true, 500, 150, ...]` and a spool record under 500 g, a short forward pulse about every 150 mm of extrusion (`echo global.AFC_espooler_last`), none while the lane is not tooled or the spool is heavier; unload of a full spool: the respooler winds tight, no loose loops (compare with `AFC_dc_speed`); brake: set `[7] = 0.2` and check the driver is not stressed (verify against the AFC-Lite schematic first) | G22, K3-03 |
| H40 | Bypass (K4-02): `AFC - Bypass` on, feed filament to the extruder by hand, print a single-colour file with `T0`: no lane motor moves, no AFC message, nothing is armed; with `Machine_bypass_pause = true` the print pauses at the first tool change; refused while a tool is loaded; with a bypass sensor, filament present alone switches it on; survives a reboot | G25, K4-02 |
| H41 | Live tuning (K4-06): change a speed with `AFC - Speeds`, save, reboot - the new speed is used (`echo global.AFC_load_retract_speed`); with quiet mode on and saved, the normal speeds (not the capped ones) are in overrides.g; `Buffer - Settings` / `AFC - Quiet Mode` / `AFC - Features` / `AFC - Tip Forming Settings` / `AFC - Toolhead Distances` / `Lane - Adjust Lengths` apply at once and survive a reboot after saving; delete `Status/overrides.g`, reboot - the user-file values return | G34, K4-06 |
| H42 | LEDs (K4-07): `Test - LEDs` cycles all 11 codes; a tool change shows white while loading and yellow-ish while unloading; `AFC - LEDs On Off` dark and back to the current states; with `Machine_toolhead_led` set the toolhead LED shows the loaded lane's colour and goes dark after `T-1` | G14, K4-07 |
| H43 | Statistics (K4-04): after 3 tool changes `AFC - Stats` shows 3 changes and plausible average times, survives a reboot; each cut counts; `Machine_cut_threshold = 3` warns at the third cut; `AFC - Change Blade` restarts the blade counter; an error sets "since the last error" back to 0; `AFC - Reset Stats` zeroes everything | G27, K4-04 |
| H44 | Automatic spool switch (K6-04): `Machine_auto_switch = [true, <just below the lane's remaining mm>]`, a loaded backup lane set with `Lane - Set Backup`: within ~10 s the print pauses, the tool is unloaded, the tool map swaps to the backup lane, it loads and the print resumes; the old lane stays loaded; no switch when the backup lane is also low | G41, K6-04 |
| H45 | Spool data (K6-05): `Spool - Set Next` 3, insert filament into U0L2: spool 3 is assigned on its own; `Spool - Set Weight` 500 g: `Spool - Report` shows ~500 g and the length matches the diameter / density; assigning a spool with 0 mm left asks first; with `AFC_remember_spool[0] = true`, `Lane - Unload` and pulling the filament out keep the spool assignment and colour | G10, G37, K6-05 |
| H46 | K6-06: after the update the first `T<n>` prints *generated system files are older than the AFC macros*; re-run Create System Files -> All and it stays quiet; `Machine_auto_home = false` with unhomed axes: tool change pauses with *home first*; `Machine_auto_level_macro` runs after the automatic G28; a slicer start G-code `set global.AFC_toolchanges_total = 12` shows *Tool change k of 12* | K6-06 |
