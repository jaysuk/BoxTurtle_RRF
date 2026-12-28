# Macro reference

One entry per file. Format: **purpose** · params · called by · calls · globals written · hardware side-effects · known issues (IDs in [../AUDIT.md](../AUDIT.md)).
Paths are repo paths; on the printer `sys/` = `0:/sys/`, `macros/` = `0:/macros/`.

---

## A. Boot & configuration

### `sys/AFC/AFC.g`
Boot entry (end of config.g). Loads defaults once (`AFC_settings_loaded` guard), user overrides, motor/trigger setup, tool creation, binds the extruder input switch (`M950 J` + `M574 E` for every extruder, when `Machine_features[8]==1`) and the switch after the gears (`M950 J AFC_toolhead_input_numbers[1]`, whenever `Machine_extruder_switches[1]` is set, K2-01), LEDs, restores status & spools (migrating an old `spool_status.g`, P2-10), paints LEDs, sets `AFC_boot_check_pending`, runs config_check.
Calls: gather_machine_info, AFC_Units_Setup, Machine_Vars_Setup, `<u>/AFC_user_vars.g A<u>`, `Machine/Machine_user_vars.g`, AFC_setup `A<u>`, calculate_tools, `M950 E` per LED port, `Status/status.g`, `Status/spool_status.g`, spool_read_all, spool_save_status (migration only), leds, config_check.
B14 fixed (P2-07): `AFC_lanes[..][4]` is `{type, colour}` everywhere; the old `[4][1]=[4][0]` loop is gone.

### `sys/AFC/AFC_Unit_Count.g` / `.example`
User file: `AFC_unit_CAN_ids`, `AFC_unit_total_lanes`. Copy the `.example` and edit it. The real `AFC_Unit_Count.g` is no longer tracked and is in `.gitignore` together with `*/AFC_user_vars.g`, `Machine/Machine_user_vars.g` and `Status/` (B52, fixed P1-06).

### `sys/AFC/AFC_Units_Setup.g`
Release defaults. Builds every `AFC_*` array (GLOBALS §1-5,8), numbering for triggers/inputs (HARDWARE_RESOURCES §2), pin strings, `M291_data`, spool arrays, `AFC_f_axis`, `AFC_head_extruder`, `AFC_loaded_tool`, `AFC_boot_check_pending`. Sets `AFC_debug=false`, `AFC_time=0`. `AFC_hub_load_distance` default is `{45,5}` (B46 fixed P2-04).
Issues: B35 (`AFC_dcm_out_no`).

### `sys/AFC/Machine_Vars_Setup.g`
Release defaults for `Machine_*`, `Gcode_*`; builds `Machine_features` from local vars; detects `Machine_axis_number` from `move.axes[].letter`. Contains commented-out `Machine_extruder` block.

### `sys/AFC/0/AFC_user_vars-*.example` (AFC-Lite, Longboi)
Per-unit override template, called with `A<u>`. `set` lines override whole per-unit entries; `var` arrays (driver_number, step_dir, microsteps, spm, current, jerk, max_speed, acc, SLP_pins, DC1/DC2_pins, p_s+p_s_p, l_s+l_s_p, turtleneck_switches+tn_s_p, hub_switch+h_s_p, neopixel_*) are merged lane-by-lane by the trailing block using `exists(var.x[i])`. Longboi example sets `AFC_mainboard=1`, its own switch map and 2 LED ports (12 LEDs, 6 per lane, port 0 reversed).
Issues: commented example trigger/J numbers (`{10,11}`, `{8,9}`, hub 10) don't match the auto-allocation (6,7 / 4,5 / 6 for one 4-lane unit) – B53.

### `sys/AFC/Machine/Machine_user_vars.example`
Printer override template; every line is active (copying it overrides all defaults). `initial_unload` is 0 (B51 fixed P1-06); `Machine_om_axis_number` is gone (the `'f` axis index is detected at run time).

### `sys/AFC/Macros/gather_machine_info.g`
Snapshots `tools[]` (extruders, fans, heaters, **axis mapping, offsets**) → `Machine_actual_tools`, `move.extruders[]` → `Machine_extruder_info`. Runs once (guarded by AFC.g), before calculate_tools redefines tools 0..N-1. Note OM units: extruder jerk/speed in **mm/s**.

### `sys/AFC/Macros/map_reset.g` – K6-03
Klipper `RESET_AFC_MAPPING RUNOUT=yes`: `AFC_tool_map = Tool_to_AFC`, `AFC_lane_backup` all -1, save_status, log. Does nothing while a tool is loaded. Called by stop.g when `Machine_reset_map_on_end` is true and no tool is selected (i.e. after `Machine_unload_on_cancel` unloaded it).

### `sys/pause.g.example`, `sys/resume.g.example` – K6-03
Not active until copied to `0:/sys/pause.g` / `resume.g`. pause: hop Z by `Machine_zhop` (if it fits under the Z maximum), then to `Machine_park` X/Y when the park feature is set up. resume: `G1 R1 X0 Y0 Z<hop>` (over the saved pause position, restore point 1 which RRF saves before pause.g runs - checked in `GCodes.cpp`), then `G1 R1 X0 Y0 Z0`. The runout / error recovery flows need them because the unload moves the head. Speeds: `Machine_travel_speed` [XY, Z] mm/s. Klipper `z_hop`, `resume_speed`, `resume_z_speed`; the Klipper `error_timeout` is not ported (RRF has no idle timeout while paused beyond the heater timeout settings of M911/M570).

### `sys/AFC/Macros/user_hook.g` (H name, A tool, U unit, L lane) – K6-02
Runs `0:/sys/AFC/user/<H>.g` with `A U L` when it exists. Called by tpre (`pre_load`, after the positions check), tpost (`post_load`), tfree (`post_unload`), triggers.g (`post_prep`). Also in K6-02: tpre runs `user/load_<u>_<l>.g` instead of the load methods, tfree runs `user/unload_<u>_<l>.g` instead of the main retraction sequence (the whole sequence is now an `else` branch), and `cut.g`, `park.g`, `poop.g`, `kick.g`, `brush.g`, `tip_form.g` start with `if fileexists(user/<name>.g)` → run that and `M99`. See DOCUMENTATION.md "Hooks and your own macros".

### dc_motors.g – K3-03 additions
Parameter `C1` with `A"O"` brakes first (all three logic pins high for `AFC_espooler[u][7]` s, like Klipper `break_espooler`; **not checked against the AFC-Lite driver data sheet** as the plan required) - tfree, unload.g and Lane - Unload to Hub pass it. A rewind (`A"R"`) with the unit's assist on uses the calculated duty instead of `AFC_dc_speed`.

### `sys/AFC/Macros/spool_weight.g` (U, L) – K3-03 / K6-05
KD4: grams of filament left = remaining mm × π(Machine_filament_diameter/2)² × density(record [11], 1.24 if 0) / 1000 → `AFC_spool_weight`, -1 without a spool record. The 12-field record is unchanged.

### `sys/AFC/Macros/espooler_calc.g` (U, L, K1 cruise time / K2 rewind duty + D feed mm/s) – K3-03
Ports of Klipper `Espooler.calculate_cruise_time` and `AFCLane.calculate_pwm_value` / `calculate_effective_diameter` (formulas read from the Klipper source at `5ea84ea`). Result `AFC_espooler_value`, -1 without a spool record. Uses `AFC_espooler[u]`, `AFC_spool_dims[u]`, `AFC_espooler_gear[u]`.

### `sys/AFC/Macros/espooler_pulse.g` (B native tool, S seconds) – K3-03
One full-duty forward pulse through dc_motors.g (F, wait, O with brake). Called only by daemon.g.

### leds.g – K4-07 additions
Colours now come from `AFC_led_colours` (codes 0-6 unchanged, new 7 loading, 8 unloading, 9 tool loaded idle, 10 not ready); `AFC_led_enabled` false paints everything dark; `Machine_toolhead_led` `[strip, first, count]` shows the colour of the lane in the toolhead (filament colour, else the busy colour). tpre now writes 7 (loading, white) and tfree 8 (unloading) instead of blue 2; set `AFC_led_colours[7]` / `[8]` to `[0,0,255]` to get the old look.

### K6-05 changes to existing macros
`Spool - Assign to Lane` takes an optional `C` spool id (no listing / prompt; errors → message and stop) and refuses a spool with no filament left (silently for `C`, with a confirmation otherwise). `triggers.g` assigns `spool_next_id` after a lane was fed. `lane_removed.g` and `unload.g` keep the spool assignment and colour when `AFC_remember_spool[u]` is true (only the length is written to the spool file). `Spool - Report` shows the remaining grams (spool_weight.g).

### `sys/AFC/Macros/home_if_needed.g` – K6-06
Klipper `auto_home` / `auto_level_macro`: nothing when X, Y, Z are homed; else with `Machine_auto_home` `G28`, `M400` and the optional `Machine_auto_level_macro`; without it `afc_error.g … Q1 F1` "home first". Replaces the `G28` in tpre, tfree and park.g (the callers compare `AFC_error_count` and `M99`). start_print.g keeps its own G28.

Other K6-06 pieces: tpost counts `AFC_toolchanges_done` and prints "Tool change k of n" when the slicer start G-code set `AFC_toolchanges_total`; start_print.g clears the counter. Create System Files writes `set global.AFC_gen_seen = AFC_gen_version` into the generated tpre.g; tpre warns once per boot (M118 + log) when it differs from `AFC_gen_version` (bump it whenever the generator changes). A tpre.g generated before K6-06 has no such line, so the warning also tells the user to regenerate now.

### `sys/AFC/Macros/status_summary.g` – K8-01
Builds `global.AFC_status`, e.g. `T2 | U0 .LT. | U1 L.L!`: the loaded tool, then per unit one letter per lane from `AFC_lane_state` (`.` empty, `L` loaded, `T` tooled, `>` loading, `<` unloading, `E` ejecting, `M` measuring, `!` error). Called at the end of save_status.g. Read it with `echo global.AFC_status` or a DWC object-model widget on `global.AFC_status`.

### Install scripts – K8-01
`install.sh` / `install.ps1` in the repository root copy `sys/` and `macros/` to the SD card (or a mounted copy) and never overwrite `sys/AFC/*/AFC_user_vars.g`, `sys/AFC/Machine/Machine_user_vars.g`, `sys/AFC/AFC_Unit_Count.g`, `sys/AFC/Status/`, `sys/AFC/user/` or `spools/`; a changed file is saved as `.bak` first; `--dry` / `-DryRun` only lists. Not run in this repository's checks (no shell tests here).

### `sys/AFC/Macros/stats_save.g` – K4-04
Writes `Status/stats.g` (`AFC_stats`, `AFC_lane_loads[u]`, `AFC_dc_runtime[u]`); AFC.g runs it at boot. Counters: tpost (tool changes, since error, load seconds, loads, lane loads), tfree (unload seconds, unloads), cut.g (cuts, cuts on this blade + the `Machine_cut_threshold` warning at limit−1000, the limit and every 500 after), afc_error (resets "since the last error"), dc_motors (`AFC_dc_runtime`, whole seconds from `state.upTime`, so short assist pulses count roughly). config_check also warns at boot.

### `sys/AFC/Macros/overrides_save.g` – K4-06 (KD5)
Writes `0:/sys/AFC/Status/overrides.g`, one `set global…` line per setting, from a fixed whitelist: per unit `AFC_load_retract_speed`, `AFC_long_move_speed` (the normal values from `AFC_quiet_saved` while quiet mode caps them), `AFC_hub_retract_distance`, `AFC_buffer_factors/_latch/_error_sensitivity`; machine `Machine_extruder_measurements`, `Machine_features`, `Machine_tip_*`, `Machine_quiet`. AFC.g runs overrides.g **after** the user files and before quiet mode is applied, so a saved value wins over `AFC_user_vars.g` / `Machine_user_vars.g`; deleting the file (and rebooting) returns to the user files. Called by the tuning macros after a "Save / Keep until reboot" question.

### `sys/AFC/Macros/bypass_check.g` – K4-02
`AFC_bypass_active = AFC_bypass || (Machine_bypass_switch set && sensor input AFC_bypass_input reads 1)`. Called at the start of tpre (after the failed-tfree exit), tpost and tfree: when active tpre calls `extruder_setup.g B0` (lane motor mix ratio 0) and, with `Machine_bypass_pause` during a print, `afc_error.g … Q1` + `Machine_tpre_failed`, then all three `M99` - no lane is loaded or unloaded and no monitor is armed. The generated tpre/tpost/tfree files are unchanged.

### `sys/AFC/Macros/lane_temp.g` (A = RRF tool) – K6-01
Klipper `_get_default_material_temps` / `_check_extruder_temp`. Result `AFC_temp_target`: the lane's `AFC_extruder_temp[u][l]` if set; else (job running) the tool's active target; else `Machine_material_temps` by the lane type (`material_lookup.g`), else `heat.coldExtrudeTemperature + 5`; with `Machine_lower_temp_on_change` false never below the tool's current target. Replaces the hard-coded 220 in tpre, tpost and tfree (tfree keeps its "heat only if more than 20 below / below 180" rule). tpre / tpost wait with `M116 S<Machine_temp_tolerance>`.

### `sys/AFC/Macros/material_lookup.g` (A = text, B0 temps / B1 density) – K6-01
Result `AFC_material_value`: first table entry whose key is a (case-sensitive) substring of the text, else the "default" entry, else -1. Used by lane_temp.g and the density suggestion in Spool - Create (input 0 = use the table value; the prompt now takes a float, it was an integer input so 1.24 was lost).

### `sys/AFC/Macros/quiet_apply.g` (B1 on / B0 off) – K3-02 B
Quiet mode (Klipper `AFC_QUIET_MODE`): B1 caps `AFC_load_retract_speed[u][0..2]` and `AFC_long_move_speed[u]` at `Machine_quiet[1]` mm/s (a lower speed stays), keeping the normal values in `AFC_quiet_saved[u]`; B0 restores them. Capping the arrays in place covers every lane move without touching the ~40 call sites (the plan's per-call `lane_speed.g` helper was not built). Called by AFC.g (after the user files, when `Machine_quiet[0]`) and `AFC - Quiet Mode`. Anything that edits these speeds while quiet mode is on must edit `AFC_quiet_saved` (K4-06).

### `sys/AFC/Macros/lane_removed.g` (A = native tool of the lane) – K3-04
Klipper `handle_prep_runout` while idle. Called by the generated lane `trigger<N>.g` on the **falling** edge of the prep switch for a lane that is recorded as loaded and parked (`AFC_lane_state` 1). `G4 P500`, re-reads the prep switch (Longboi: input unbound = ignore); if still empty: `AFC_lanes[..][0] = false`, state 0, type "None", LED red, `Spool - Unassign` (the `remember_spool` exception arrives with K6-05), save, log. Lane triggers are R2, so never during a print.

### `sys/AFC/Macros/AFC_setup.g` (A = unit)
Per lane: `M569 P<driver> S<dir>`; `M950 J<laneJ> C<prep pin>`; `M581 P<laneJ> R2 T<laneTrigger> S1` **and `S0`** (K3-04: the falling edge tells lane_removed.g) (R2 = only when **not** printing; comment says "rising edge" – wrong).
Note: only direction is set; current/microstepping are applied later per use.

### `sys/AFC/Macros/calculate_tools.g`
Rewritten in P2-06 (ARCHITECTURE §1.2). 1. Finds the printer tools that have AFC units (`tool_and_motion[u][0]`, order of first use) and gives each its own AFC extruder (`AFC_head_extruder[printerTool]`, appended after the printer's extruders; `multiple_tools` = more than one head). 2. Builds the E arrays (printer extruders from `Machine_extruder_info`, jerk/speed ×60; AFC extruders from the first unit of each head, lane 0) and applies `M584/M350/M92/M906/M566/M203/M201 E…`, `M83`. 3. For every lane: `M563 P<t> D<printer tool's extruders…, head AFC ext> H F X Y` (heater, fans and **axis mapping of the printer tool**), `G10 P<t> X Y Z` (**its offsets**), `G10 P<t> R0 S0`.
Fixes B06, B18/B19 (no `extra_to_add`, no second `var D`), B56. Arrays are filled by index (pre-sized with `vector`) instead of `^` so the driver ids keep their OM type (hardware check).

### `sys/AFC/Macros/extruder_setup.g` (A = tool, B = 1 map / 0 unmap / 2 lane current only)
B1: rebuild the full E list (`M584 E` always needs all extruders): the AFC extruder of the tool's head (`AFC_head_extruder[tool_and_motion[u][0]]`) gets the lane's driver and params, every other extruder keeps what the object model reports now (jerk/speed ×60); then `M567 P<t> E<1 per drive>`. The AFC extruder's current is `AFC_print_current[u]` when that is > 0 (G21, lane synced for printing), else the lane current `AFC_steppers[u][l][4]`. B0: lane current back (when a print current is set; full `M906 E` list from the object model, because one value would set every extruder), then `M567 P<t>` with the AFC extruder (the tool's last drive) at 0, `M83`. B2: only the lane current back, nothing else (tfree calls it first, so cut / tip forming / the toolhead retract run at the lane current).
Called by: load_with_* (B1), tool_load_no_files (B1), tfree (B2, B0), Lane - Clear Toolhead (B0). Errors → afc_error (never abort). Fixes B06, B18.

### `sys/AFC/Macros/axis_setup.g` (A = tool)
`M584 'f<driver>`, `M350/M92/M906/M566/M203/M201 'f…`, `M208 'f<min> s1`, `M208 'f<max> s0`; leaves `'f` hidden (it starts and ends with the `M584 P` unhide/hide pair). Normally called through lane_motion_begin.g. Missing A → afc_error. Commented-out `'e` axis variant for motion system 1.

### `sys/AFC/Macros/tool_load_no_files.g` (A = tool)
Restores lane→extruder mapping for a tool that was selected without tpre/tpost (`T<n> P0`); `extruder_setup.g B1`, so the print current applies too. Called by boot_check.g, Lane - Set Loaded In Toolhead (and by an old-format `status.g`). `var tool_number = param.A` is declared (B02, fixed P1-02); a missing A ends the macro with `M99`.

### `sys/AFC/Macros/afc_error.g` (S message, T lane tool, Q1 = pause, F1 = tool change failed) – P2-01
(`T` is the *native* tool number of the lane, i.e. lane identity, not a remapped tool. Each call also increments `AFC_error_count`, so a caller that ran a nested step can tell whether it failed, and writes the message to the AFC log.)
The one error exit. Never aborts. With T: stops the lane's DC motor, deletes the unit's break-monitor triggers and frees its hub J, lane state 7 (K0-04), LED red. Always: lane_motion_end (frees the `'f` endstop, hides `'f`, re-arms Longboi triggers), leds, `M118 "AFC error: …"`. F1 sets `Machine_tpre_failed` (so the rest of the tool change skips). Q1 during a print (the flag is `Q`, not `P`: `M98` uses `P` for the file name, so a `P` parameter is never passed on): `M226` on the job channel (deferred until the tool-change macros return) / `M25` on other channels. Finally an `M291 S1 T0` box. Callers do their own cleanup of pins they bound, call this, then `M99`.

### `sys/AFC/Macros/lane_motion_begin.g` (A = tool) / `lane_motion_end.g` (A = tool, optional) – P2-02
begin: axis_setup, `M584 P{#move.axes}` (unhide `'f`), Longboi: `M581 R-1` + `M950 J C"nil"` for the unit's lane triggers, sets `AFC_f_axis` by searching `move.axes[].letter == "f"`. end: if `'f` is visible `M574 'f1 P"nil" S1` (frees any `'f` endstop, one per axis) and `M584 P{#move.axes-1}`; re-arms the Longboi triggers (the tool's unit, or every Longboi unit without A). Every exit path of a macro that called begin must call end (afc_error does).
Used by: tpre, tfree, triggers, unload, Lane - Measure First / Main Length / Unload to Hub / Move.

### `sys/AFC/Macros/config_check.g` – P2-04
Last step of AFC.g. One `M118 "AFC config: …"` per problem and one non-blocking summary box. Checks: enabled feature positions not -1 and inside the X/Y limits (brush, cut, kick, park, poop); extruder switch for load method 2 / initial unload 1; `hub_load_distance[0] > hub_retract_distance`; loaded lanes measured (`[1]>0`, `[2]>[1]`); load method 2 together with initial unload 1 (both need `Machine_extruder_switches[0]`: B62); driver ids keep the `+0.0001` float offset (B55); the highest trigger number (`AFC_monitor_triggers`) and input number (`AFC_toolhead_input_numbers[1]`) fit the main board (32/16 triggers, 56/20 inputs by `boards[0].shortName`, K0-03); unit CAN ids present in `boards[]`; `tool_and_motion[u][0]` is a printer tool; motion system ≠ 0 (unsupported).

### `sys/AFC/Macros/boot_check.g` – P2-11
Run once by `sys/daemon.g` (≥10 s after boot, no job running) while `AFC_boot_check_pending`. Reads every hub switch. If `AFC_loaded_tool` ≠ -1 (or an old status.g reselected a tool): dialog **Keep it loaded** (`T<n> P0` + tool_load_no_files + `tool_rearm.g`, B60) / **Unload it now** (same, then `T-1`) / **Leave it** (`AFC_loaded_tool=-1`, LED yellow). If only a hub is occupied: offer `Lane - Unload to Hub`.

## B. Tool change

### `sys/AFC/Macros/positions_check.g` – K5-03
Klipper `verify_macro_positions`: for every enabled feature (`Machine_features[0..4]` brush, cut, kick, park, poop) whose X or Y position is still -1, `afc_error.g … Q1 F1` and `M99`. Called at the start of tpre.g and of tfree.g (not when tfree has `C`, no X/Y/Z moves); the caller compares `AFC_error_count` and ends itself. config_check.g reports the same at boot.

### `sys/AFC/Macros/tpre.g` (A = tool) – see ARCHITECTURE §4.2
Writes: `AFC_time`, `AFC_LED_array`, `AFC_lane_state`, `Machine_tpre_failed`. Pins: hub switch mapped/unmapped as `J<hubJ>`. Calls lane_motion_begin/end, debug, load_with_*, afc_error. K2-01: after load methods 0 / 1, when the sensor before the gears is bound (`Machine_features[8] == 1`) it must read 1, else afc_error "did not reach the toolhead sensor" (method 2 homes to it).
Skips itself when `Machine_tpre_failed` is set (tfree failed). Then `positions_check.g` (K5-03). K3-04: after the record check the lane's **load switch is read live** (the hub J is borrowed, as startup_check does); if it sees nothing the lane is marked empty and afc_error Q1 "has no filament at the load switch" pauses before anything moves. Lane not loaded → afc_error (B15 fixed); hub occupied / hub not reached → afc_error; load macro failure → returns without touching `'f` (afc_error already cleaned up). B44 fixed: no `abort`.

### `sys/AFC/Macros/load_with_turtleneck.g` (A = tool) – load method 0
`M574 'f2 P<TN advance> S1`; **two-stage load (G23)**: a measured lane whose position is short of `[2] - AFC_load_undershoot[u]` first moves there with `G1 H4` at `AFC_long_move_speed[u]` (0 = off), then `G1 H4 'f<[2]+100>` (the full `AFC_max_min_axes[1]` only if the lane is unmeasured) at load speed (an H4 that starts on a triggered switch does not move, so an early trigger in the fast stage still passes); **verifies `sensors.endstops[AFC_f_axis].triggered`**; `G91 G1 H2 'f-tn_retract`; clear endstop; extruder_setup B1. B16 fixed (P2-03).

### `sys/AFC/Macros/load_with_length.g` (A = tool) – load method 1
`G1 'f{AFC_lanes[u][l][2]}` absolute at load speed (afc_error if `[2]` is 0); extruder_setup B1.

### `sys/AFC/Macros/load_with_preload.g` (A = tool) – load method 2
afc_error if `Machine_extruder_switches[0]` is `"nil"`; `M574 'f2 P<switch> S1`; the same two-stage load as method 0 (fast `H4` to `[2] - AFC_load_undershoot` at `AFC_long_move_speed`, then the bounded `G1 H4` at load speed) + trigger verification; clear; extruder_setup B1. B16 fixed (P2-03).

### `sys/AFC/Macros/tpost.g` (A = tool, B1 = skip heat) – see ARCHITECTURE §4.3
Writes: `AFC_LED_array`, `spool_tracking[u][l][1]`, `spool_extrusion_baseline`, `spool_unsaved_extrusion`, `Machine_tpre_failed`. Pins (through `tool_sensors.g B1`): TN switches → buffer J inputs + `M581 R1 S1` **and `S0`** triggers (both edges, B38), buffer fault trigger; `M591 P1 D<the tool's last drive>` with the lane load switch (B32).
K2-01: after the prime, when `Machine_extruder_switches[1]` (after the gears) is bound and still reads 0: up to `Machine_tool_load_checks` extra `G1 E10` steps at `AFC_load_retract_speed[u][2]`, then afc_error Q1 F1.
A failed earlier step (`Machine_tpre_failed`): clears it, tool to standby, message, `M99` (no `T`, no abort). Spool baseline is snapshotted after `G92 E0` and *before* the prime so prime/poop filament is counted (B30). Prime = fast to `distance-10`, last 10 mm at `AFC_load_retract_speed[u][2]` (B47). purge.g only runs with park/poop enabled. Last move: `G1 R2 X0 Y0 Z5` then `G1 R2 Z0` (B07). Open: B48.

### `sys/AFC/Macros/tfree.g` (A = tool or current, B1 = DC assist, C = skip XYZ moves) – see ARCHITECTURE §4.1
Writes: spool data, `AFC_LED_array`, `Machine_last_tool`, `Machine_tpre_failed` (cleared at start; set by afc_error F when a tool is loaded afterwards). First puts the lane current back (`extruder_setup.g B2`, G21). K2-01: after the hotend retraction, while a toolhead sensor (`Machine_extruder_switches[0]` bound with initial unload 1, `[1]` bound at boot) still reads 1: extra retractions of `Machine_extruder_measurements[0]` up to `Machine_tool_unload[0]` times (lane still in the mix), then afc_error Q1 F "stuck in the toolhead"; then `Machine_tool_unload[1]` more mm. Pins: `tool_sensors.g B0` unmaps the buffer J/triggers/fault trigger and removes the runout monitor (before the toolhead retract; it used to be removed after it); `'f` endstops on the hub switch via lane_motion_begin/end. Heats from the *actual* nozzle temperature to the lane temp (B31). Initial unload 1: one `G1 H1 E-x` to the extruder input switch bound at boot to every extruder (`J = AFC_unload_input_numbers[0]`, `M574 E<i> P<J>` for each, so a mixing tool's AFC extruder does not fall back to stall detection), then verifies the switch is clear (B17). Hub unload bounded to `[2]-[1]+100` mm with trigger verification; method 1 re-references the hub and backs off `hub_retract_distance` (B49). Monitor removed from the tool's last drive (B32, now inside tool_sensors.g). Needs hardware check: `G1 H1 E` on a mixing tool.

### `sys/AFC/Macros/tool_sensors_break.g` (A = RRF tool, B = 1 arm / 0 disarm) – K1-02
The hub / toolhead break monitors. Arm (only while a job runs, called by `tool_sensors.g B1`): `M950 J<AFC_hub_input_numbers[u]> C<hub switch>`, `M581.1 T<AFC_monitor_triggers[u][1]>` (`hub == 0 && prep == 1`, `Machine_runout[1]`) and `[2]` (`toolhead == 0 && hub == 1`, `Machine_runout[2]`, only when the extruder input switch `Machine_extruder_switches[0]` is bound), both `R1`; sets `AFC_break_armed`. Disarm: deletes both triggers (`P-1`), frees the hub J, clears `AFC_break_armed`. The prep switch of the tool's mapped lane is `AFC_trigger_input_numbers[u][l]`.

### `sys/AFC/Macros/tool_sensors.g` (A = tool, B = 1 arm / 0 disarm / 2 disarm the break monitors only)
The in-print sensors of a loaded tool, resolved through `AFC_tool_map`. B1: TN switches → `AFC_buffer_input_numbers[u]` J inputs (then `AFC_buffer_enabled[u] = true` and `buffer_apply.g`; B0 clears `enabled`, `fault_armed`, `edge_pos`), `M581 R1` triggers on both edges, the `M581.1` buffer fault trigger, `M591 P1 D<tool's last drive> C<lane load switch> S1` (only with `Machine_runout[0]`), then `tool_sensors_break.g B1` while a job runs. B0: first `tool_sensors_break.g B0`, then deletes the fault trigger, `M581 R-1` both triggers, frees both J, `M591 … P0`. Called by tpost (B1), tool_rearm.g (B1), tfree (B0), Lane - Clear Toolhead (B0), daemon.g (B2, when the job has ended). Missing A/B → M118 + `M99`.

### `sys/AFC/Macros/tool_rearm.g` (A = tool)
Arms the in-print state of a tool that was selected without tpre/tpost: `tool_sensors.g B1` and, with spool tracking, `spool_extrusion_baseline[t]` = current E position, `spool_unsaved_extrusion[t] = 0`, `spool_tracking[u][l][1] = true`. Also sets the lane state to 2 (tooled). Called by boot_check.g (Keep), start_print.g (tool already loaded and selected) and Lane - Set Loaded In Toolhead. B60, B61.

### `sys/AFC/Macros/set_temp_global.g` (A = tool, B = temp)
Sets `AFC_extruder_temp[u][l]` for tool A (resolved through the tool map) to B and, with the optional C, `Machine_slicer_purge` (the slicer's purge length in mm for this tool change); M118 + `M99` if A/B are missing or A is not an AFC tool (B04, fixed P1-08). The slicer calls it as `M98 P"0:/sys/AFC/Macros/set_temp_global.g" A.. B.. [C..]`.

## C. Toolhead operations

### `cut.g`
Rewritten (P2-01, P4-04). Validates direction and that run-up/cut end/pin position are inside the axis limits **before** any state change (afc_error F1 + `M99`, no abort mid-move). Lift Z5 & retract 1; optional pre-retract (+quick tip); run-up position; optional current boost; one loop of `Machine_cut_move[6]` passes (the last one rips); restore currents; optional pushback; restores pressure advance from `move.extruders[e].pressAdv.k0/k1/d` (`M572 D<e> S<k0>[,<k1>] L<d>`). B26 fixed.

K5-01 (Klipper Cut.cfg): optional pin Z (`Machine_cut_location[2]`); clear-point approach when the head starts between the pin and the bed edge and exit through it (`Machine_cut_safe_margin`, `Machine_cut_safe_move_first`); cutter-pin servo (`Machine_cut_servo`); `Machine_cut_restore_pos` (`G60 S3` / `G1 R3`); `Machine_cut_accel` (`M204`, restored from `motionSystems[0].printingAcceleration`/`travelAcceleration`); skew compensation off during the cut (`M556 S100 X0 Y0 Z0`, restored from `move.compensation.skew.tanXY/XZ/YZ` and `compensateXY`). The M556 restore and the servo moves need hardware checks (H37).

### `park.g` (A = 1 from tpost, 0 from tfree) – K5-02 additions
Z = `max(Machine_park[2], current Z) + Machine_park_zhop` (capped at the Z maximum); after the XY move, `Machine_park_z_low` > 0 lowers to that Z (Klipper `park_z`). poop.g: `Machine_purge_z` offset on the start height, `Machine_purge_cool_time` added to the blob dwell, `Machine_purge_restore` (`G60 S4` / `G1 R4`, restore point 4). tpost: `Machine_brush_order` 1 = brush after the poop and after the kick instead of once at the end. kick.g already checks the sweep end point against the axis limits (nothing added).

### `park.g` (A = 1 from tpost, 0 from tfree)
If A=1 and `Machine_brush[15]`: brush_safe_deploy. Home if needed; Z to max(park Z, current); XY to park.
Issues: param.A unchecked; defaults -1 not validated (B41).

### `poop.g`
Fan to configured speed; M220 100; purge length = the slicer's value (`Machine_slicer_purge`, set by `set_temp_global.g C`) × `Machine_purge_length_modifier` + `Machine_purge_length_addition`, else `purge_length[0]`; at least `[1]`; **plus the old filament stub (cutter→nozzle minus the pre-cut retract) when the cutter is on** (B48, P3-05); XY to purge location (no Z-lift first); segmented E+Z blob loop (40 mm segments, 3 steps per blob, triangular Z taper; F computed in mm/min – correct despite the "seconds" comment); fast Z lift; restore fan/M220.
Issues: modifier/addition/restore unused, no slicer purge volume (G06), first-tool fan hard-coded `tools[0].fans[0]`.

### `kick.g`
Validates the configuration first (afc_error F1). Z to `kick[2]` (approach), XY to kick start, drop to `kick[3]`, optional `M204` with `kick[5]` (restored afterwards), sweep `kick[7]` mm, raise to `kick[8]`. B21 fixed (P2-08).

### `purge.g`
A = 1 only when park or poop ran for this tool change (otherwise it skips with a message), B = tool. Extrudes `Machine_extruder_measurements[2]` at that unit's `AFC_load_retract_speed[u][2]`. The brush servo code is gone (B22 fixed P2-08).

### `brush.g`
Optional Z raise, deploy (custom `brush_deploy.g` or servo via M950 S/M280), centre, Y passes (optional), X passes, return to entry XY, retract, optional brush_safe_retract.

### `brush_deploy.g`, `brush_retract.g`, `brush_safe_deploy.g`, `brush_safe_retract.g`
Shipped as **`.g.example`** (author's machine: U-axis 59.5/1, `G1 X115 Y200`). Copy to `.g` in `sys/AFC/Macros/` and edit; brush.g only calls them if they exist. `brush_safe_*` use `Machine_brush[18]` for Z (B23 fixed P2-08).

## D. Lane mechanics & state

### `triggers.g` (A = tool) – prep-switch auto load (ARCHITECTURE §5)
Rewritten on lane_motion_begin/end: load switch as `'f1`; if the filament is already on the switch the lane is marked loaded too; otherwise a bounded `G1 H1 'f300` at the configured load speed; a message when the switch is not reached; parks at `[1]`. B33/B34 fixed.

### `unload.g` (A = tool, B documented but ignored)
Full unload lane → spool (idle only): refuses when the tool is the current tool (B36); lane_motion_begin; `M574 'f1` inverted load switch, `G92 'f{[2]+50}`, optional DC reverse, `H4 'f0` until load switch opens, 120 mm more; verify via `sensors.endstops[AFC_f_axis]`; one loop with 5 retries; on success mark empty, `Spool - Unassign`, LED red, type "None", save_status; lane_motion_end. Issues: B37; depends on user macro `0:/macros/Spool - Unassign`.

### `dc_motors.g` (A = "F"/"R"/"O", B = tool)
F/R/O: `M950 P0/1/2` = SLP/DC1/DC2 pins (also for O, so `M42` never hits an unassigned pin), `M42` levels. O: all low, free pins. Full power only (no PWM). Issues: B35.

### `leds.g` – P3-07 (rewritten)
For each unit/port: `floor(LEDs/perLane)` lane segments in lane order (reverse order when the port is reversed, ports continue each other), colour from `AFC_LED_array` (0 red, 1 green **or the lane's `AFC_lane_hex`**, 2 blue, 3 white, 4 yellow, 5 magenta, 6 cyan, else off), **one `M150 … S<perLane> F1` per segment** (F0 on the last). B50 fixed; the layout code is shared with `Test - LEDs`.

### `debug.g` (A = message)
`M118` when `global.AFC_debug` (always false, B29). Prefixes "Line Number " to every message.

### `step_through_macro.g` (A = line)
M291 pause if `Machine_step_through_macro`. No callers.

### `startup_check.g` – P3-02 (rewritten)
Run by `sys/daemon.g` right after boot_check.g when `Machine_features[6]` is on. Per lane (except the current tool's): compares the load switch (the hub J is borrowed to read it) with `AFC_lanes[u][l][0]` and corrects the record; probes a loaded, measured lane (hub empty) with a bounded `H4` to the hub switch and backs off to park. One summary box. B11 fixed.

### `filament-error.g` (D = extruder) – P3-01/P3-04, split in K1-02
Run by the generated `0:/sys/filament-error.g` when the AFC extruder's filament monitor (`M591`, lane load switch, `Machine_runout[0]`) fires. Only during a print, only for the current AFC tool. `M25` + wait for `paused`, then `runout.g A<tool> R0` (below).

### `sys/AFC/Macros/runout.g` (A = RRF tool, R = reason 0 runout / 1 hub break / 2 toolhead break) – K1-02
Handles a paused print after a lane problem (reason 3, K6-04: `T-1`, `tool_map_swap.g` to the backup lane, `T<n>`, `M24`; the old lane keeps its filament and stays marked loaded - ejecting it waits for K1-02 part 2); resolves the lane through `AFC_tool_map`; needs `state.status == "paused"`. Called by `filament-error.g` (R0) and by `sys/daemon.g` for an `AFC_runout_request` (R1/R2). **R1/R2** (break or jam): `afc_error.g S… T<lane tool>` (lane state 7, LED red, message, log), nothing is unloaded or swapped, the print stays paused. **R0** (the old filament-error flow): with no *loaded* backup lane and `Machine_runout[3]` false, message and stay paused (KD7, Klipper); otherwise `T-1` (checked through `AFC_error_count`); marks the lane empty (LED red, spool unassigned, status saved); **infinite spool**: if `AFC_lane_backup[u][l]` names a loaded lane, `tool_map_swap.g` makes the same T number use it; otherwise a menu (J2/`result`): *Reload this lane* (up to 3 tries; detects the new filament by reading the prep switch, then `triggers.g`), *Use another lane* (swap), *Leave it paused*. Then `T<n>` (normal tpre/tpost) and `M24`. B09/B10 fixed. Needs a `resume.g` that returns the head to the pause position. Part 2 of K1-02 (prep-switch runout replacing the `M591` monitor, ejecting the empty lane before the backup loads) waits for the K1-01 hardware check (KD1).

### `tool_map_swap.g` (A = RRF tool, B = native tool of the target lane) – P3-03
Maps tool A to the lane of tool B; the tool that used that lane gets A's old lane (permutation). Both lanes must feed the same head (`tool_and_motion[u][0]`); neither tool may be the current tool. Failures → afc_error. Saves the status.

### `buffer_mix.g` (A = tool, B = factor) – P3-06
`M567 P<tool> E<ratios>` with 1 for every drive and B for the tool's last drive (the AFC extruder). Called by buffer_event.g, buffer_apply.g and Buffer - Disable.

### `buffer_event.g` (U = unit, E = 0 advance / 1 trailing) – K2-02
Called by the generated buffer `trigger<N>.g` files on both edges. Ignored while `AFC_buffer_enabled[u]` is false or when the current tool draws from another unit. Switch hit: state (`AFC_buffer_state`: 2 advance, 1 trailing), mix = `AFC_buffer_factors[u][E]` (low/high, KD3 defaults 0.9/1.1), with `AFC_buffer_error_sensitivity` > 0 boosted (low ×0.4, high ×1.5, Klipper) and `AFC_buffer_edge_pos[u]` = `AFC_extruded_fwd[t]`. Released: watch stops (`edge_pos = -1`); with `AFC_buffer_latch` the mix stays (plain factor), without it back to 1.0 and state 0. Klipper `advance_callback` / `trailing_callback`.

### `buffer_apply.g` (U = unit) – K2-02
Sets the current tool's mix from the switch that is hit now (via buffer_event.g), else from the remembered state with the latch (low after state 2, high after 1), else 1.0. Called by tool_sensors.g B1 and Buffer - Enable (Klipper `enable_buffer`).

### `hex_to_rgb.g` (A = "#RRGGBB") – P3-07
Sets `AFC_rgb = [r,g,b]` or `[-1,-1,-1]` (uses `find`/`take`/`drop`).

### `validate_job.g` (L optional) – P3-08
Called by start_print.g. Used tools come from `job.file.filament[t] > 0` (slicer header) or the optional `L"1011"` string. Each used tool's lane (tool map) must be loaded and measured and, with spool tracking, have more spool left than the job needs. One dialog; Cancel sets `Machine_cancelled` and start_print stops the print.

### `tip_form.g` (A = tool) – P3-09
Used by tfree when `Machine_tip_forming` is on and the cutter is off, and by `Test - Tip Forming`. Port of Klipper `AFC_form_tip.tip_form` (K1-03, B59): (1) ramming = the Prusa 14-move table, push only, scaled by `Machine_tip_ramming_volume / 23` (feed rates in mm/min); (2) separation: −15 mm at `unloading_speed[0]`, then 70/20/10 % of `cooling[0] + cooling[1] − 15` at 100/50/30 % of `unloading_speed[1]`; (3) `Machine_tip_toolchange_temp` (waits unless a skinny dip follows); (4) cooling moves with the speed rising linearly from `cooling[2]` to `cooling[3]` over `2·moves − 1` steps; (5) skinny dip; (6) the previous active/standby temperatures are restored (no wait). Sets `AFC_tip_retracted` = net retraction = 15 + rest − ramming push (the plan's `15 + D` ignored the ramming push), so tfree retracts only the remainder.

### `afc_log.g` (S message) – P3-10
Appends a time-stamped line to `0:/sys/AFC/Status/afc.log` when `Machine_log` is true (AFC.g keeps the previous file as `afc.old.log`). Called by afc_error, tpost, tfree.

## E. Persistence

### `save_status.g` (A present = called from tfree, suppresses tool line)
Rewrites `Status/status.g` (lanes, LED array, `set global.AFC_loaded_tool = <n>`), then spool_save_status. It no longer writes `T<n> P0` / tool_load_no_files (D3: nothing is reselected silently; boot_check.g asks). While `AFC_boot_check_pending` the value restored at boot is kept.

### `spool_save_status.g`
Rewrites `Status/spool_status.g` with `set global.spool_tracking[u][l] = {id, flag}`.

### `spool_read_all.g`
For assigned lanes, executes `0:/spools/<id>.g` into `spool_load_temp`, copies 12 fields to `spool_active_data`, syncs `AFC_lanes[..][4]`.

### `spool_write.g` (U = unit, L = lane)
Serialises `spool_active_data[u][l]` to `0:/spools/<id>.g` (JSON comment + `set global.spool_load_temp = {…}`) and syncs `AFC_lanes[..][4]`. Missing params / no spool → message and `M99` (it runs inside tool changes, so it never aborts). Strings containing `"` would break the file.

### `sys/daemon.g` (repo **sys/**daemon.g)
**Loops forever with a 1 s tick** (K0-02; RRF restarts a daemon.g that ended only 10 s later, a looping one is never restarted, so a changed file needs a reboot/`M999`). Every second: advances the forward odometer `AFC_extruded_fwd[t]`/`AFC_extruded_mark[t]` of the active AFC tool (high-water-mark rule, B13); 10 s job (K6-04): automatic spool switch - `Machine_auto_switch[0]`, spool tracking, printing, the tool's lane in state 2, `AFC_spool_left <= Machine_auto_switch[1]`, a loaded backup lane (`AFC_lane_backup`) whose own spool has more than the threshold left (so two low lanes do not ping-pong) and not yet switched (`AFC_auto_switched[t]`, cleared by tpre) → `AFC_runout_request = [t, 3]` + `M25`. 1 s jobs: (00) espooler assist (K3-03): printing, `AFC_espooler[u][0]`, the unit has a DC motor and the tool's lane is in state 2: every `AFC_espooler[u][2]` mm of `AFC_extruded_fwd` and while `spool_weight < AFC_espooler[u][1]` it runs `espooler_pulse.g` for kick start + cruise time (`AFC_espooler_last[t]` is the odometer snapshot, -1 while the lane is not in state 2); (0) buffer clog / not-feeding watch (K2-02): printing (`state.status == "processing"`), buffer enabled + `AFC_buffer_fault_armed` (set at the end of tpost / by tool_rearm.g) + `AFC_buffer_edge_pos >= 0` + sensitivity > 0, and `AFC_extruded_fwd[t] - edge_pos > (11 - sensitivity) * 10` → `afc_error.g … T<lane tool> Q1` with "CLOG DETECTED" (state 2) or "AFC NOT FEEDING" (state 1), then `edge_pos` restarts; (a) `AFC_runout_request` – when set and the print is `paused`, clears it and runs `runout.g A<tool> R<reason>`; dropped when the job has ended (K1-02); (b) disarms the break monitors (`tool_sensors.g B2`) when `AFC_break_armed >= 0` and no job runs; empty hooks for the later buffer-fault and espooler jobs. Every 10th tick (the old ~10 s job): (1) once after boot, runs boot_check.g (see above); (2) if spool tracking and an AFC tool (`< #AFC_tool_map`) is active, deduct from the spool of the lane the tool draws from (`AFC_tool_map[t]`, not its native lane) the extrusion beyond the **high-water mark** `spool_extrusion_baseline` (retract + un-retract is not counted; a jump of more than 50 mm back = `G92 E0`, restart without deducting), update first/last-used dates, flush to SD each 1000 mm. B13, B57 fixed.

### `daemon.g` (repo root) – **deleted** (dead duplicate with typos, B12 fixed in P3-02).

## F. Print workflow (`sys/`)

### `start_print.g` (A bed, B type, C hotend, D nozzle, E/F/H/J first-layer bbox – unused, K initial tool, L optional used-tools string)
Resets `Machine_cancelled`, runs validate_job.g (P3-08), nozzle check (abort), M190 bed (override aware), soak via start_after_delay for listed types, home, sets `AFC_extruder_temp[u][l]` through the tool map (B04), `T<K>` (when K is already selected *and* recorded as `AFC_loaded_tool` RRF runs no tool-change files, so `G92 E0` + `tool_rearm.g` re-arm the in-print sensors and the spool baseline instead, B61), M568/M116.

### `start_after_delay.g` (S minutes, H hours, R datetime, X test loops)
Third-party countdown/soak macro. Cancel flag mismatch (B39).

### `stop.g`
All fans off, reset factors, retract 5, raise Z, XY to `Machine_park` (only when park is enabled), `T-1` (→ tfree full unload, skipped when `Machine_unload_on_cancel` is false), all tools off, M18, reset overrides and `AFC_extruder_temp`. B40 fixed (P3-10).

## G. User macros (`macros/`)
Unless noted: `A` = tool number (btncmd passes lane index, which equals tool only for unit 0); with no A the macro asks for unit (if >1) then lane via `M291 S4 K{M291_data…}`.

| Macro | What it does | Calls | Issues |
|---|---|---|---|
| Create System Files | Menu: generates `tpre.g`, `tpost.g`, `tfree.g` (checks `AFC_features` through `Tool_to_AFC[currentTool]`, B01), lane `trigger<N>.g` (**both edges**, K3-04: rising + empty record -> `triggers.g`; falling + loaded + state 1 -> `lane_removed.g`), buffer `trigger<N>.g` (**both edges**: M567 0.95/1.05 while the switch is active, 1.0 when released, B38), `home'f.g`, **`0:/sys/filament-error.g`** (B09), plus the buffer fault, low-spool and (K1-02) hub-break / toolhead-break trigger files (`trigger<AFC_monitor_triggers[u][1|2]>.g`: re-check lane state 2 and the sensors after `G4 P200`, then set `AFC_runout_request = [tool, reason]` and `M25`); renames `tpre0/tpost0/tfree0.g` to `.unused`; (the `0:/spools` folder is created by the first spool file written) | – | B09 |
| Lane - Mark Loaded | set `[0]=true`, LED green, save | leds, save_status | prompts say "Empty" (copy/paste) |
| Lane - Mark Unloaded | set `[0]=false`, unassign spool, LED red, save | Spool - Unassign, leds, save_status | |
| Lane - Measure First | home back to load switch (=0, verified), forward to hub (verified, max 300 mm), back off, store `[1]` | lane_motion_begin/end, dc_motors, save_status, afc_error | B24, B34 fixed |
| Lane - Measure Main Length | from park to TN (method 0/1) or extruder switch (2) (bounded, trigger verified); offset applied to all lanes of unit → `[2]`; retract to park. Method 1 can also take the length typed in (`M291 S6`); method 2 refuses without `Machine_extruder_switches[0]` | lane_motion_begin/end, dc_motors, save_status, afc_error | B25 fixed |
| Lane - Report First / Main Lengths | M291 list of `[1]` / `[2]` | – | |
| Lane - Reset First Length | zero `[1]` for a lane or all | save_status | |
| Lane - Map Tool | menu / A,B,C: tool → lane (swap), show, reset (P3-03) | tool_map_swap, save_status | |
| Lane - Set Backup | menu / A,B: infinite-spool backup lane of a lane (P3-04) | save_status | |
| Lane - Set Filament | type, colour name, `#RRGGBB`, temperature of a lane without a spool record (P3-07) | hex_to_rgb, leds, save_status | |
| Lane - Park | re-park one lane or every lane whose prep switch sees filament (P3-10, G11) | triggers | |
| Lane - Unload | unload.g for lane or all | unload | B36 |
| Lane - Unload to Hub | retract from hub to hub_retract behind it (hub clear verified); lane stays loaded | lane_motion_begin/end, dc_motors, leds, save_status, afc_error | |
| Lane - Move (A, D mm, F1 force) | jog one lane by ±D mm (Klipper `LANE_MOVE`): `+` at the load speed, `-` at the unload speed with the DC motor rewinding (`AFC_features[u][0]`); `'f` is set so both ends stay inside the M208 limits; at most `AFC_max_min_axes[u][1]` mm. Lane state untouched. Refused while a print runs (allowed while paused) unless `F1`. Menus: unit, lane, distance (`M291 S6`) (G24) | lane_motion_begin/end, dc_motors | |
| Lane - Set Loaded In Toolhead (A) | declare a lane loaded in the toolhead without moving filament (Klipper `SET_LANE_LOADED`): lane must be marked loaded; the tool drawing from it (searched in `AFC_tool_map`); another selected tool is cleared first (asks in the menu path); `T<n> P0` + tool_load_no_files (sync, print current), `tool_rearm.g` (`tool_sensors.g B1` + spool tracking baseline = current E position, no `G92`), `AFC_loaded_tool`, LED blue, save. Stops if extruder_setup reported an error (`AFC_error_count`). Refused while a print runs (allowed while paused) (G24) | Lane - Clear Toolhead, tool_load_no_files, tool_sensors, leds, save_status, afc_log | |
| Lane - Clear Toolhead (S1 = silent) | clear the toolhead state without moving filament (Klipper `UNSET_LANE_LOADED`): spool tracking stopped and written, `tool_sensors.g B0`, `extruder_setup.g B0` (ratio 0, lane current), `T-1 P0`, `AFC_loaded_tool = -1`, `Machine_tpre_failed` cleared, LED green (lane loaded) or red, save. With no tool selected it only clears a stale `AFC_loaded_tool`. Refused while a print runs (allowed while paused) (G24) | tool_sensors, extruder_setup, spool_write, leds, save_status, afc_log | |
| Spool - Create | prompts id(0-99)/type/colour/manuf/hex/length/density; writes `0:/spools/<id>.g` | – | |
| Spool - Assign to Lane (A unit, B lane) | requires lane loaded; id not already used; load file → `spool_active_data`; set `spool_tracking`; syncs `AFC_lanes[..][4]` | spool file, save_status | B03, B42 fixed |
| Spool - Unassign (A unit, B lane = silent) | clear spool data, `[4]` = None, spool_tracking id -1 | save_status | writes the last remaining length with `spool_write.g` first, then resets to `spool_empty_record` (B03, fixed P1-03) |
| Spool - Delete | refuse if assigned; `M30` | – | |
| Spool - Inventory | execute each spool file, M118 details | – | |
| Spool - Report | per-lane active spool summary (M291 list) | – | |
| Test - DC Motor | timed/continuous F/R/both per lane or all | dc_motors | |
| Test - Hub Switch | interactive empty/present check | – | |
| Test - LEDs | 4 test modes (selected lane / all lanes cycle the status colours, lane sequence, colours per lane) through `AFC_LED_array` + leds.g, state restored afterwards | leds | |
| Test - Turtleneck | interactive advance/trail check | – | |
| AFC - Quiet Mode (S speed, B0/B1) | Klipper `AFC_QUIET_MODE`: menu or parameters; toggles/sets `Machine_quiet` and applies it through quiet_apply.g; RAM only until K4-06 | quiet_apply | G23 |
| AFC - Speeds | Klipper `SET_LONG_MOVE_SPEED` / `SET_SPEED_MULTIPLIER`: per-unit load / unload / extruder-limited / long-move speeds (mm/s), edits `AFC_quiet_saved` while quiet mode is on; offers to save | quiet_apply, overrides_save | G34 |
| AFC - Toolhead Distances | Klipper `UPDATE_TOOLHEAD_SENSORS` / `SAVE_EXTRUDER_VALUES`: `Machine_extruder_measurements[0..2]`; offers to save | overrides_save | G34 |
| AFC - Features | Klipper `AFC_TOGGLE_MACRO`: toggles `Machine_features[0..5]` and `Machine_tip_forming`; refuses an unset position; offers to save | overrides_save | G34 |
| AFC - Tip Forming Settings | Klipper `SET_TIP_FORMING` / `GET_TIP_FORMING`: the `Machine_tip_*` numbers one by one (Cancel keeps); offers to save | overrides_save | G34 |
| Lane - Adjust Lengths | Klipper `SET_HUB_DIST` / `SET_BOWDEN_LENGTH`: ± mm on a lane's `[1]` or `[2]`, on `[2]` of every lane of a unit, or on `AFC_hub_retract_distance`; lane lengths saved by save_status, the hub distance via overrides_save | save_status, overrides_save | G34 |
| AFC - Bypass (B1/B0) | Klipper virtual bypass: switches `AFC_bypass` (persisted in status.g); refused while a tool is loaded (K4-02) | save_status, afc_log | G25 |
| AFC - LEDs On Off (B1/B0) | Klipper `TURN_ON/OFF_AFC_LED`: `AFC_led_enabled`, repaints (dark when off, states kept) (K4-07) | leds | G14 |
| AFC - Stats / AFC - Change Blade / AFC - Reset Stats | Klipper `AFC_STATS`, `AFC_CHANGE_BLADE`, `AFC_RESET_STATS` (K4-04): summary box + console lines; blade counter reset with date; reset everything (asks) | stats_save | G27 |
| Spool - Set Weight (A, B, C g) | Klipper `SET_WEIGHT`: grams → remaining mm (density of the record, filament diameter), spool file written (K6-05) | spool_write | G10 |
| Spool - Set Next (C id) | Klipper `SET_NEXT_SPOOL_ID`: `spool_next_id`; triggers.g assigns it to the next inserted lane (spool - assign with C) and clears it | – | G37 |
| AFC - Prep | Klipper `PREP`: idle only; boot_check.g when no tool is loaded, startup_check.g (regardless of `Machine_features[6]`), `Lane - Park` for every lane whose prep switch sees filament but is not marked loaded, leds, summary (K4-05) | boot_check, startup_check, Lane - Park, leds, afc_log | G28 |
| Test - Lanes | Klipper `AFC_TEST_LANES` / `TEST_LANE` / `TEST_LANE_ITERATIONS`: menu (one lane / all loaded lanes, 1-5 rounds); per lane `T<n>` (the tool that draws from it, via `AFC_tool_map`), `G1 E10`, `T-1`; all-lanes order shuffled each round (`random()`); stops at the first `AFC_error_count` change and reports tool / round; heaters off at the end. Refused while printing or with a tool loaded (K4-03) | tpre / tpost / tfree via T | G28 |
| Buffer - Settings (A, L, H, S, C) | Klipper `SET_BUFFER_MULTIPLIER` / `SET_ROTATION_FACTOR` / `AFC_SET_ERROR_SENSITIVITY`: menu or parameters; validates low < 1 < high, sensitivity 0-10; RAM only until K4-06 | afc_log | G20 |
| Buffer - Enable / Buffer - Disable (A) | Klipper `ENABLE_BUFFER` / `DISABLE_BUFFER` for the unit's loaded tool: disabled = mix 1.0, no events, no fault watch | buffer_apply, buffer_mix | G20 |
| Test - Tip Forming | Klipper `TEST_AFC_TIP_FORMING` + `GET_TIP_FORMING`: prints the tip settings, asks, runs `tip_form.g` on the loaded hot tool; refused while printing / cold / no tool | tip_form | B59 |

## H. Other repo files
* `btncmd.json` – BtnCmd (DWC plugin) layout "BoxTurtle 1": per lane Unload / Mark Unloaded / Measure buttons (`M98 P"0:/macros/Lane - …" A<lane>`), Measure Main Length, `AFC_lanes[0][l][0]` displays and `[4][0]` type selectors (from `filamentList.json`, not in repo). Unit 0 / 4 lanes only.
* `README.md`, `DOCUMENTATION.md` – user docs; several inaccuracies (AUDIT §5).
