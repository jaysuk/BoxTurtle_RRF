# BoxTurtle on RRF vs BoxTurtle on Klipper – audit and gap analysis

**Compared**
| Side | Source | Version |
|---|---|---|
| RRF (this repo) | branch `implementation-plan` @ `758383c` (2026-10-20), every file in `sys/`, `macros/` | macros, RRF 3.7 minimum |
| Klipper | [AFCProject/AFC-Klipper-Add-On](https://github.com/AFCProject/AFC-Klipper-Add-On) `main` @ `5ea84ea` (2026-08-23) | `AFC_VERSION = "1.2.0"` |

**Method.** Every Klipper module that a BoxTurtle uses was read (`extras/AFC.py`, `AFC_lane.py`, `AFC_unit.py`,
`AFC_BoxTurtle.py`, `AFC_stepper.py`, `AFC_hub.py`, `AFC_extruder.py`, `AFC_buffer.py`, `AFC_prep.py`, `AFC_error.py`,
`AFC_spool.py`, `AFC_functions.py`, `AFC_assist.py`, `AFC_form_tip.py`, `AFC_led.py`, `AFC_button.py`, `AFC_utils.py`,
`AFC_stats.py`, `AFC_logger.py`, `AFC_respond.py`, `AFC_poop.py`, `AFC_Toolchanger.py`), plus `config/AFC.cfg`,
`config/AFC_Macro_Vars.cfg`, `config/macros/*.cfg`, `templates/AFC_Turtle_1.cfg`, `templates/AFC_Hardware-AFC.cfg`,
`config/mcu/AFC_Lite.cfg`. The Klipper `docs/` folder only points to afcproject.dev, so the **code is the reference**.
Modules for other hardware (NightOwl, HTLF, QuattroBox, ViViD, EMU, OpenAMS/OAMS, Claymore, Snapmaker U1) were only
inventoried (§7). The RRF side was read from the macros themselves, with [maintainers/](maintainers/) for context.

**Nothing here was run on a printer.** Statements about the BoxTurtle's physical layout come from pin names and
Klipper's movement logic and are marked *(hardware check)* where they matter.

**How to use this file.** §1 is the summary. §2 compares the two implementations as a whole, §3 flow by flow, §4 file by
file (every RRF file, with its Klipper counterpart), §5 lists every Klipper command and §6 every Klipper setting with
the RRF equivalent. §8 is the gap register (IDs `G18`–`G42`, continuing [AUDIT.md](AUDIT.md) §3) and §9 the
recommended order. New defects found during this comparison are `B57`–`B59` in [AUDIT.md](AUDIT.md).

---

## 1. Summary

### 1.1 Where the RRF port stands

The RRF port covers the **core BoxTurtle cycle** – insert → park, tool load, tool unload (cut / tip form), prime, poop,
kick, brush, runout with infinite spool, TurtleNeck buffer, per-lane LEDs, tool→lane remapping, local spool tracking,
boot recovery – and adds things Klipper does not have (pre-print job validation, per-lane RRF tools with native
temperatures/offsets, a lengths-only load method that needs no toolhead sensor, a startup probe of every parked lane).

What it lacks compared with Klipper falls into five groups:

1. **Sensing during a print.** Klipper watches prep, load, hub, toolhead-start and toolhead-end sensors all the time and
   tells a runout from a break or jam. RRF watches one switch (the lane's load switch, through `M591`). It has no
   toolhead sensor, no hub runout, no jam detection and no buffer clog detection (`G18`, `G19`, `G20`).
2. **Buffer control.** Klipper latches ±10 % (configurable, live-tunable) and pauses when the buffer stays at one end
   for too long. RRF uses fixed ±5 %, drops back to 1:1 on release, and only detects "both switches active" (`G20`).
3. **Spool hardware.** No print-time espooler assist, no PWM rewind scaled to the spool, no lower stepper current while
   printing (`G22`; the print current `G21` is now implemented).
4. **Recovery and operator tooling.** No manual lane jog, no "set/unset loaded in toolhead", no bypass mode, no
   load/unload stress test, no statistics, no live-tunable settings with save (`G25`–`G28`, `G34`; the jog and set/unset
   loaded in toolhead commands `G24` are now implemented).
5. **Ecosystem.** Spoolman, Moonraker lane data for the slicer, Mainsail/Fluidd AFC panel, TD-1, NFC "next spool",
   toolchangers and other unit types (`G10`, `G35`–`G41`). Most of these need a host, which RRF standalone does not have.

### 1.2 New defects found by this comparison (added to AUDIT.md)

| ID | Severity | Summary |
|---|---|---|
| **B58** | High *(hardware check)* | Runout is sensed on the lane **load** switch, which sits **after** the lane's drive gears. When it opens, the filament tail has already left the gears, so the `T-1` in `filament-error.g` cannot pull it back with the lane motor: the hub never clears, the unload fails and infinite spool cannot load the backup lane (tpre refuses an occupied hub). Klipper senses runout at the **prep** switch, before the gears. |
| **B57** | Medium | `sys/daemon.g` deducts spool usage from `Tool_to_AFC[currentTool]` (the tool's *native* lane) instead of `AFC_tool_map[currentTool]`. After `Lane - Map Tool` or an infinite-spool swap the wrong spool is debited and the wrong spool file is written; `tfree.g` then debits only the remainder from the right one. |
| **B59** | Low | `tip_form.g` ramming extrudes the ramming length and immediately retracts the same length. Klipper's (Prusa) ramming only pushes, in 14 steps of rising speed, before the separation move. |

### 1.3 Top gaps by value

| # | Gap | Why it matters | Effort |
|---|---|---|---|
| 1 | B58 + `G19` runout on the prep switch, hub/toolhead break detection | Infinite spool and runout recovery depend on it | M |
| 2 | `G20` buffer: latching multiplier, configurable/tunable factors, clog/not-feeding detection | Print quality and jam detection; Klipper's main in-print safety net | M |
| 3 | `G18` toolhead sensors (pre/post gears) for load verification, unload verification and runout | Today a load is only verified up to the TurtleNeck/extruder input switch, and an unload never checks that the toolhead is empty | M |
| 4 | `G24` manual recovery commands (lane jog, set/unset loaded in toolhead) | Recovery after a pause currently needs console G-code – **done** `Lane - Move`, `Lane - Set Loaded In Toolhead`, `Lane - Clear Toolhead` | S |
| 5 | `G21` lane print current | Lane steppers run at load current for the whole print – **done** `AFC_print_current` | S |
| 6 | `G23` two-stage load (fast bowden move, slow homing) | Default load is 35 mm/s homing all the way; Klipper 150 mm/s then homes – **done** `AFC_long_move_speed`/`AFC_load_undershoot` (no quiet mode) | S |
| 7 | `G26` lane removal detection when idle | A lane emptied by hand stays "loaded" until marked | S |
| 8 | `G29` user hooks (post load/unload, pre-load park, per-lane custom load/unload) | Customisation without editing release macros | S |
| 9 | `G22` espooler assist / proportional rewind | Full spools, loose windings | M |
| 10 | `G27` statistics, `G28` stress test | Diagnostics, blade wear | M |

---

## 2. Whole-implementation comparison

### 2.1 Architecture

| Aspect | Klipper AFC | RRF port | Consequence |
|---|---|---|---|
| Runtime | Python add-on in the Klippy host (event callbacks, reactor timers, threads to Moonraker) | RRF meta-G-code macros on the Duet; event files (`tpre/tpost/tfree`, `trigger<N>.g`, `filament-error.g`, `daemon.g`) | RRF has no timers below `daemon.g`'s ~10 s, no callbacks on arbitrary pin changes except `M581`/`M581.1`, no network client |
| Object model | Unit → lane → hub/extruder/buffer objects; every lane has an `AFCLaneState` (`None, Loaded, Tooled, Tool Loading, Tool Unloading, HUB Loading, Ejecting, Calibrating, Infinite Runout, Error`) | Parallel global arrays indexed `[u][l]`; lane state = `AFC_lanes[u][l][0]` (bool) + `AFC_LED_array` colour + `Machine_tpre_failed` | RRF cannot tell "loaded in lane" from "loaded to hub" from "tooled" from "ejecting"; runout logic can't suppress itself during an eject or calibration (Klipper does) |
| Lane drive | `AFC_stepper` = Klipper `extruder_stepper`; `SYNC_EXTRUDER_MOTION` to the toolhead extruder while printing, own trapq for moves, homing to any registered sensor | Each lane is a driver of one **AFC extruder** per head in a **mixing tool** (`M584 E` remap + `M567`); filament moves on a temporary `'f` axis (`lane_motion_begin/end`) | Equivalent sync. RRF has one endstop per axis (one sensor per move) and must rebind pins for every move |
| Buffer correction | Changes the lane stepper's `rotation_distance` | Changes the mixing ratio (`M567`) | Equivalent mechanism |
| Sensors | All pins registered permanently as buttons **and** endstops (`allow_multi_use_pin`); live state of every switch at any time; optional filament-sensor entries in the GUI | A pin can be bound to one resource at a time; prep switches are bound permanently (`M950 J` + `M581 R2`), hub/TN/load switches only while needed | RRF has no live hub/load state outside moves; this is the root of `G18`, `G19`, `G26` and of the missing live UI |
| Toolhead detection | `pin_tool_start` (before gears), `pin_tool_end` (after gears), or `buffer` (ramming on the TurtleNeck) | Load method 0 TurtleNeck advance switch (= Klipper `buffer` ramming), 1 lengths only, 2 extruder input switch (= `pin_tool_start`) | RRF has no post-gear sensor (`Machine_extruder_switches[1]` exists but is never read) and no in-print toolhead runout |
| Error handling | `AFC_error()` logs, sets `error_state`, saves position, pauses through renamed `PAUSE`; `AFC_RESUME` (renamed `RESUME`) restores position; `error_timeout` stretches the idle timeout | `afc_error.g`: stops DC motor, frees pins, hides `'f`, LED red, `M226` (job channel) / `M25`; `Machine_tpre_failed` makes the rest of the change skip | Equivalent pause semantics; RRF relies on the user's `pause.g`/`resume.g` for head position and Z-hop (`G38`) |
| Persistence | `AFC.var.unit` JSON (lanes, map, runout lane, spool, material, colour, weight, temps, tool loaded, bypass) written on every state change; calibrations written into the `.cfg` files (`ConfigRewrite`, `AFC_auto_vars.cfg`) | `Status/status.g` (lanes, LEDs, loaded tool, tool map, backups, hex), `Status/spool_status.g`, `0:/spools/<id>.g` | RRF keeps lengths in `status.g`, not in the user config – a lost status file loses calibration |
| Config | Layered: `[AFC]` → `[AFC_BoxTurtle]` → `[AFC_stepper]`, any lane may override unit/global values | `AFC_Units_Setup.g` / `Machine_Vars_Setup.g` defaults, `<u>/AFC_user_vars.g` and `Machine_user_vars.g` overrides | RRF overrides are per unit or per lane array entry; fewer settings exist (§6) |
| Tool numbering | `T<n>` macros generated per lane (`TcmdAssign`), `SET_MAP` reassigns | One RRF tool per lane (`M563`), `AFC_tool_map` reassigns | RRF tools give native per-tool temps, standby temps, offsets and `M116 P` |
| Slicer integration | Moonraker file metadata: toolchange count, per-tool temperatures; `lane_data` namespace read by OrcaSlicer | `set_temp_global.g` from the slicer's change G-code, `job.file.filament[]`, `L` string | RRF cannot publish lane data to a slicer |
| UI | Mainsail/Fluidd AFC panel (`printer.AFC*` status), `afc/status` webhook, prompts (`AFCprompt`), KlipperScreen | DWC + `M291` menus, BtnCmd layout (unit 0) | `G35` |
| Testing | pytest unit tests for every module + klippy integration tests in CI | lint (`dwc-gcode-core`), `check_locals.py`, `xref_globals.py`; no runtime tests | RRF changes can only be verified on hardware |
| Size | ~25.7 k Python lines (≈19 k without other unit types), ~1.1 k lines of macros | ~5.5 k lines of macros | |

### 2.2 Filament coordinate model

| Quantity | Klipper | RRF | Notes |
|---|---|---|---|
| Load switch → hub (park) | `dist_hub` per lane (calibrated: load switch → hub switch − `hub_clear_move_dis`) | `AFC_lanes[u][l][1]` "first length" (load switch → hub − `AFC_hub_retract_distance`) | Same definition |
| Hub clearance | `hub_clear_move_dis` 65 mm (per hub) | `AFC_hub_retract_distance` 35 mm (per unit) | |
| Hub probe step | `move_dis` 75 mm (per hub), `short_move_dis` 10 mm retries (≤20) | `AFC_hub_load_distance` {45, 5} (≤5 retries) | |
| Hub → toolhead | `afc_bowden_length` per hub (hub → `tool_start` sensor), `afc_unload_bowden_length` separately | `[2] − [1]`: one offset per unit measured once and added to every lane | RRF has no separate unload length |
| Toolhead sensor → nozzle | `tool_stn` 72 mm, `tool_stn_unload` 100 mm, `tool_sensor_after_extruder` | `Machine_extruder_measurements` {input→nozzle 125, input→cutter 40, cutter→nozzle 80} | RRF splits by cutter, Klipper by sensor |
| Idle position | filament `hub_clear_move_dis` before the hub (`loaded_to_hub = True`) | filament at `[1]` | Same |

### 2.3 What RRF does that Klipper does not

| RRF feature | File | Klipper |
|---|---|---|
| Pre-print job check: every used tool's lane loaded, measured, spool long enough | `validate_job.g` | none (only `verify_macro_positions` at load time) |
| Load method 1: lengths only, no toolhead sensor | `load_with_length.g` | bowden calibration and load need `pin_tool_start` or `buffer` |
| One RRF tool per lane: per-lane active/standby temps, offsets, `M116 P`, native `T<n>` | `calculate_tools.g` | `AFC_M104/M109` override with `T` and an "ooze check" |
| Startup probe: each parked, measured lane is pushed to the hub switch and backed off; records corrected from the load switches | `startup_check.g` | PREP wiggles each lane ±5 mm and reads the load sensor (`[AFC_prep] enable`, off in code, on in the shipped `AFC.cfg`) |
| Boot dialog for a tool that was loaded at power-off (keep / unload / leave) | `boot_check.g` | PREP restores `lane_loaded` and checks the toolhead sensor; `error.fix('toolhead')` resets the lane |
| Separate post-load purge at the park position (`purge.g`) and park after load | `tpost.g` | poop/wipe/kick only |
| Brush deploy/retract hooks and safe pre-positions | `brush.g`, `brush_*.g.example` | servo deploy only |
| Low-spool warning trigger (M581.1) | `Create System Files`, `daemon.g` | `auto_spool_switch` (weight threshold → actually switches) |
| Unload on cancel (`Machine_unload_on_cancel`) | `stop.g` | left to the user's `PRINT_END`/`CANCEL_PRINT` |
| No host dependency | – | needs Moonraker for stats, Spoolman, metadata, TD-1 |

---

## 3. Flow-by-flow comparison

### 3.1 Start-up

| Step | Klipper (`PREP`, `delayed_gcode afc_welcome` 2 s after ready) | RRF (`config.g` → `AFC.g`, `daemon.g` ≥10 s) |
|---|---|---|
| Connect services | Moonraker, Spoolman, TD-1, stats DB, file metadata | – |
| Rename user macros | `RESUME`→`AFC_RESUME`, `PAUSE`→`AFC_PAUSE`, `UNLOAD_FILAMENT`→`TOOL_UNLOAD`, `M104/M109`→`AFC_M104/M109` | Generated `tpre/tpost/tfree.g`, `filament-error.g`; user keeps `pause.g`/`resume.g` |
| Restore state | `AFC.var.unit`: per-lane spool/material/colour/weight/temps/map/runout lane/hub loaded/tool loaded; per-extruder `lane_loaded`; bypass | `status.g`, `spool_status.g`, spool files |
| Verify lanes | `system_Test` per lane: wiggle ±5 mm, check prep/load, toolhead sensor for the tooled lane, sync it, enable buffer; `error.fix('toolhead')` resets a lane whose toolhead sensor is empty | `boot_check.g` asks about the recorded tool; `startup_check.g` (opt-in, `Machine_features[6]`) corrects records and probes parked lanes |
| Report | Logo per unit (ready / error), warnings (both buffer switches, macro positions, multiple hubs) | `config_check.g`: one `M118` per problem + summary box |
| Tool commands | `T<n>` assigned per lane on first PREP | tools created at boot by `calculate_tools.g` |

Gap: RRF does not re-sync / re-arm anything for a recorded tool unless the user answers the boot dialog; Klipper does it
automatically when the toolhead sensor confirms the filament (RRF's choice is decision D3 and intentional).

### 3.2 Filament inserted into a lane

| | Klipper (`prep_callback` → `prep_load` → `prep_post_load`) | RRF (`trigger<N>.g` → `triggers.g`) |
|---|---|---|
| Trigger | prep switch change, any time `printer is ready` and PREP done; refused with a message while printing/moving | `M581 R2` – only when not printing (silently ignored during a print or pause) |
| To load switch | homing move up to `short_move_dis × 40` (400 mm) to the load sensor, then 10 mm steps | `G1 H1 'f300` to the load switch |
| To park | `dist_hub` at long or short speed (`load_to_hub`, per lane overridable) | `[1]` at load speed |
| Already on the load switch | refused: "Cannot load, load sensor is triggered" | marked loaded and parked |
| Spool data | `_set_values`: default material, 1000 g, `SET_NEXT_SPOOL_ID` from a scanner, Spoolman lookup | none (assign a spool record by hand) |
| Hooks | `post_prep_macro` (default `AFC_POST_PREP`), TD-1 capture, `afc:lane_inserted` event | none |
| Direct-to-toolhead lanes | `direct_load` hub loads straight to the toolhead | none |
| Filament **removed** while idle | `handle_prep_runout`: lane set unloaded, spool cleared (unless `remember_spool`), LED | not detected – lane stays "loaded" (`G26`) |

### 3.3 Tool load

| Step | Klipper `TOOL_LOAD` / `load_sequence` | RRF `tpre.g` + `load_with_*.g` + `tpost.g` |
|---|---|---|
| Preconditions | homed (or `auto_home` + `auto_level_macro`), macro positions set, bypass empty, absolute mode, lane load sensor **live** state, hub clear | homes if needed, lane **record** `AFC_lanes[u][l][0]`, hub switch read live |
| Heat | `_check_extruder_temp`: lane temp → Spoolman temp → `default_material_temps` by material name → min extrude + 5; during a print only the slicer's per-tool temperature; `lower_extruder_temp_on_change` | `AFC_extruder_temp[u][l]` or 220 °C, `M116` |
| Optional | `park_pre_load` macro | – |
| Lane → hub | homing move to the hub sensor (`dist_hub + move_dis`, long speed) then up to 20 `move_dis` steps | `hub_load_distance[0]` then up to 5 × `[1]` at load speed |
| Hub → toolhead | `load_then_home`: (buffer ramming) move `bowden − load_undershoot` at long speed, then home slowly; (sensor) home at long speed; retries back off 100 mm and re-home | method 0: one `G1 H4` to the TN advance switch at load speed, bounded to `[2]+100`; method 1: `G1` to `[2]`; method 2: `G1 H4` to the extruder input switch |
| Verify toolhead | `tool_start` triggered (retries `tool_homing_distance/short_move_dis`), then `tool_end` while extruding 10 mm steps (≤20) | endstop triggered (methods 0/2); none (method 1) |
| Sync | `sync_to_extruder`, set print current | `extruder_setup.g B1` (M584 E remap + M567 1:1) |
| To nozzle | `tool_stn` with the extruder at `tool_load_speed`; ramming mode retracts the lane until the advance switch releases (≤ `tool_max_load_checks`) | tpost primes input→nozzle (or →cutter): fast to −10 mm, last 10 mm at extruder speed |
| Cleanup | poop (with `PURGE_LENGTH`), wipe, kick, wipe | poop (slicer length via `set_temp_global C`), kick, park, purge, brush |
| After | enable buffer (fault detection off until after purge), weight timer, espooler assist kick, Spoolman active spool, TD-1 capture, stats, `post_load_macro`, restore position with `z_hop` | buffer triggers + fault trigger, `M591` on the load switch, spool baseline, `G1 R2` restore |

### 3.4 Tool unload

| Step | Klipper `TOOL_UNLOAD` / `unload_sequence` | RRF `tfree.g` |
|---|---|---|
| Start | bypass → user `UNLOAD_FILAMENT`; homed; macro positions; `z_hop`; heat as for load | heat if the actual temperature is below lane temp − 20 |
| Anti-ooze | quick pull −2 mm | cut.g lifts Z 5 and retracts 1 |
| Cut / park / tip | `tool_cut` → `AFC_CUT`, then `park`; or `park` + `form_tip` (AFC routine or macro); cut counter + blade warning | `cut.g`, `park.g A0`; `tip_form.g` when cutting is off |
| Out of the toolhead | ramming: retract the lane until the trailing switch triggers (≤`tool_max_unload_attempts`), then extruder `tool_stn_unload`; sensor: extruder `tool_stn_unload` with the lane synced and the espooler rewinding, repeated until `tool_start` and `tool_end` are clear (≤ attempts), then `tool_sensor_after_extruder` | `G1 E−(input→cutter or nozzle + 5)` with the lane still in the mix; initial unload 1: `G1 H1 E` to the extruder input switch, verified |
| Verify toolhead empty | yes (sensors) | only with initial unload 1 |
| Back to hub | homing to the hub sensor over `afc_unload_bowden_length` at long speed, then up to 2 (homing) or bowden/10 short steps until the hub clears | method 0: `H4` to the inverted hub switch (bounded `[2]−[1]+100`), back off `hub_retract`; method 1: `G1 'f[1]`, re-home forward to the hub and back off |
| Clear the hub | `hub_clear_move_dis`; optional **hub cutter** | included in the back-off |
| Spool | espooler PWM rewind proportional to speed and spool diameter (`assisted_unload`) | DC motor reverse at `AFC_dc_speed` (`AFC_features[u][0]`) |
| After | `post_unload_macro`, stats, LED | LED green, status save, log |

### 3.5 Tool change

| | Klipper `CHANGE_TOOL` | RRF (RRF's own `tfree → tpre → tpost`) |
|---|---|---|
| Position | saves full G-code state once (not during an error), restores after a successful load with `z_hop` | RRF's restore point R2 (tool change) – `G1 R2` in tpost |
| Same lane already loaded | no-op, re-sync | RRF does not run the macros |
| Next extruder (multi-head) | heats the next head first, cools the old one by `toolchange_temp_drop` | native standby temps (`M568 R`) |
| Progress | "Change n out of m" from file metadata | – |
| Failure | `error.fix` → pause, position kept for `AFC_RESUME` | `afc_error F1` → tpre/tpost skip, pause (`M226`) |
| Unexpected exception | caught, reported, paused | n/a (meta-G-code error → RRF aborts the macro; `abort` is not used) |

### 3.6 Runout and infinite spool

| | Klipper | RRF |
|---|---|---|
| Sensor | **prep** switch opens while the load switch still sees filament (`handle_prep_runout`); BoxTurtle does not use the load switch for runout | lane **load** switch through `M591 P1` on the AFC extruder (B58) |
| Hub runout | hub opens while prep and load still see filament → "break/jam at the hub", pause | none |
| Toolhead runout | tool_start/tool_end opens while all upstream sensors see filament → "break/jam at the toolhead", pause | none |
| Weight threshold | `auto_spool_switch`: weight ≤ threshold (25 g) during a print triggers the same runout path | `Machine_low_spool`: warning only |
| With backup lane | pause → save position → `CHANGE_TOOL` to the runout lane (infinite-runout state forces the unload and **ejects** the empty lane) → `SET_MAP` gives the new lane the old T number → restore position → resume, all automatic | `M25` → `T-1` → lane marked empty → `tool_map_swap` → `T<n>` → `M24` |
| Without backup | pause with instructions; optional `unload_on_runout` unloads and ejects first | menu: reload this lane / use another lane / leave paused |
| Suppression | ignored while ejecting, calibrating, in a tool change, when the sensor is disabled in the GUI | ignored when no job runs or the tool is not an AFC tool |

### 3.7 Buffer (TurtleNeck)

| | Klipper `AFC_buffer` (type `switched`) | RRF (`tpost` + generated `trigger<N>.g` + `buffer_mix.g`) |
|---|---|---|
| Advance switch active | multiplier_low 0.9 (feed less) | 0.95 |
| Trailing switch active | multiplier_high 1.1 (feed more) | 1.05 |
| Switch released | **keeps** the last multiplier until the other switch fires (hysteresis between the two switches) | back to 1.0 |
| Fault detection | `filament_error_sensitivity` 1–10: if the extruder advances (11−s)×10 mm without the buffer changing state → "CLOG DETECTED" (trailing) / "AFC NOT FEEDING" (advancing), pause; multipliers boosted (×0.4 / ×1.5) while detection runs; disabled during load/purge | M581.1: both switches active at once → pause |
| Live tuning | `SET_BUFFER_MULTIPLIER`, `SET_ROTATION_FACTOR`, `AFC_SET_ERROR_SENSITIVITY`, `ENABLE/DISABLE_BUFFER`, `QUERY_BUFFER` | none (factors are written into the generated files) |
| LEDs | advancing / trailing / neutral / disabled colours | none |
| Analog sensors | `FPS_PSF` proportional control with deadband, smoothing, integral term | none |
| Ramming as toolhead sensor | `pin_tool_start: buffer` | load method 0 |

With a 1.0 mix on release, any steps/mm mismatch drives the buffer back to the same switch, so the RRF buffer sits at one
end and toggles there instead of travelling between the switches. Klipper's latch avoids that (`G20`).

### 3.8 Spool tracking

| | Klipper | RRF |
|---|---|---|
| Unit | grams (`weight`), from extruded length × diameter × density | millimetres (`spool_active_data[5]`) |
| Update | every 10 s while the lane is loaded, forward movement only; saved every 2 min | `daemon.g` ~10 s, high-water mark; SD write every 1000 mm and on unload |
| Source of truth | Spoolman (remaining weight, material, colour, temps, vendor, name, multi-colour) via Moonraker; Spoolman's own usage tracking through `SET_ACTIVE_SPOOL` | local `0:/spools/<id>.g` records (ids 0–99) |
| Without Spoolman | manual `SET_COLOR`, `SET_MATERIAL`, `SET_WEIGHT`, `AFC_SET_SPOOL_TEMP` | `Lane - Set Filament` (no spool record) or `Spool - Create/Assign` |
| Extras | `remember_spool`, `SET_NEXT_SPOOL_ID` (scanner), weight check on assign, density by material | first/last-used dates, price, empty weight stored (unused) |
| Bug | – | B57 (daemon uses the native lane) |

### 3.9 Calibration

| | Klipper | RRF |
|---|---|---|
| Entry | `AFC_CALIBRATION` prompt → unit → lanes / bowden / TD-1 | `Lane - Measure First`, `Lane - Measure Main Length` |
| Lane | `CALIBRATE_AFC LANE=` (all lanes possible): back to the load sensor, to the hub, fine tolerance search (±`TOLERANCE`), `dist_hub` written into the config file | load switch = 0, to the hub (verified, ≤300 mm), back off, store `[1]` in status.g |
| Bowden | `CALIBRATE_AFC BOWDEN=` one lane per hub to `tool_start` (or buffer), `afc_bowden_length` and `afc_unload_bowden_length` written to the config | park → TN switch / extruder switch, or typed in (method 1); offset applied to every lane of the unit |
| Failure | prompt with "Reset lane" (`AFC_LANE_RESET`) | `afc_error` |
| Adjust | `SET_HUB_DIST`, `SET_BOWDEN_LENGTH` (+/−/reset), `SAVE_HUB_DIST` | `Lane - Reset First Length`; re-measure |

### 3.10 Pause, resume, cancel

| | Klipper | RRF |
|---|---|---|
| Pause | `AFC_PAUSE`: save position, pause, Z-hop, user's PAUSE, idle timeout ≥ `error_timeout` (10 h) | user's `pause.g` |
| Resume | `AFC_RESUME`: raise to saved Z + hop, user's RESUME, restore position if AFC caused the pause | user's `resume.g` (filament-error.g needs one that returns to the pause position) |
| Cancel | user's macro (`RESET_AFC_MAPPING` suggested in PRINT_END) | `stop.g`: park, `T-1` unless `Machine_unload_on_cancel` is false |
| New print | `virtual_sdcard:reset_file` clears error state and pause, reads metadata | `start_print.g` resets `Machine_cancelled`, runs `validate_job.g` |

---

## 4. File-by-file gap analysis

Legend for the **Gap** column: ✅ parity or better · ◐ partial · ✗ missing. IDs refer to §8 and [AUDIT.md](AUDIT.md).

### 4.1 Boot and configuration (`sys/AFC/`)

| RRF file | Klipper counterpart | Differences | Gap |
|---|---|---|---|
| `AFC.g` | `AFC_prep.PREP` + object construction in every module | Klipper re-runs PREP on demand (`PREP`, `BT_PREP`) and assigns T commands; RRF's boot runs once per power cycle. Klipper verifies each lane physically during PREP; RRF only if `Machine_features[6]` | ◐ `G26` |
| `AFC_Unit_Count.g(.example)` | `[AFC_BoxTurtle <name>]` sections, `unit_order_list` | Klipper identifies units by name and CAN UUID; RRF by CAN id and position | ✅ |
| `AFC_Units_Setup.g` | defaults in `config.get*()` calls of `AFC.py`, `AFC_unit.py`, `AFC_lane.py`, `AFC_hub.py`, `AFC_extruder.py`, `AFC_buffer.py` | Klipper resolves defaults global → unit → lane for ~40 settings; RRF has one value per unit for speeds/distances and per lane for steppers/pins. Missing settings: §6 | ◐ |
| `Machine_Vars_Setup.g` | `[AFC]` options + `AFC_Macro_Vars.cfg` (`_AFC_GLOBAL_VARS`, `_AFC_CUT_TIP_VARS`, `_AFC_POOP_VARS`, `_AFC_KICK_VARS`, `_AFC_BRUSH_VARS`, `_AFC_PARK_VARS`) | Klipper macro vars can be overridden per extruder (`_AFC_*_VARS_<extruder>`) for multi-head machines; RRF has one set | ◐ `G39` |
| `0/AFC_user_vars-*.example` | `templates/AFC_Turtle_1.cfg`, `config/mcu/AFC_Lite.cfg` | Pin assignments agree (prep = `SW2..5` = `TRG1..4`, load = `SW7..10` = `EXT1..4`, hub `SW1`, TN `SW11/12`). Klipper's template has espooler PWM pins `MOT*_FWD/RWD/EN` with hardware PWM; RRF uses `SLP`/`dc1x`/`dc2x` with optional software PWM. Klipper `run_current` 0.8 A, RRF 1.0 A | ◐ `G22` |
| `Machine/Machine_user_vars.example` | `AFC.cfg` + `AFC_Macro_Vars.cfg` | Klipper ships enabled-by-default cut/park/poop/kick/wipe with `-99` placeholders that **block** a tool load until set; RRF ships features off and warns at boot | ✅ |
| `sys/AFC/Status/status.g`, `spool_status.g` (generated) | `AFC.var.unit` | Klipper also stores material, colour, weight, temps, `need_purge`, TD-1 data, bypass per lane | ◐ |

### 4.2 Macros (`sys/AFC/Macros/`)

| RRF file | Klipper counterpart | Differences | Gap |
|---|---|---|---|
| `AFC_setup.g` | `AFCLane.__init__` (buttons + endstops), `AFC_stepper` | RRF binds the prep switch as a trigger input only (rising edge, not printing). Klipper registers prep and load as buttons, filament switches (optional GUI) and homing endstops, with debounce | ◐ `G26` |
| `afc_error.g` | `AFC_error.AFC_error`, `handle_lane_failure`, `pause_print`, `PauseUserIntervention` | Equivalent: message, LED fault, pause only in a print. Klipper also sets lane state `Error`, keeps a message queue for the GUI, saves position | ✅ |
| `afc_log.g` | `AFC_logger` (rotating `AFC.log`, debug with stack names, console colours) | RRF: one line per event in `afc.log` (+`.old`) | ◐ |
| `axis_setup.g`, `lane_motion_begin.g`, `lane_motion_end.g` | `AFCExtruderStepper._move`, `home_to`, `do_homing_move` | RRF needs these to map the lane to `'f`, one endstop per move. Klipper homes to any sensor, checks the travelled distance against the expected one (`homing_delta` 300 mm warning) | ✅ (platform difference) |
| `boot_check.g` | `PREP` + `system_Test` + `afcError.ToolHeadFix` | Klipper decides automatically from the toolhead sensor; RRF asks (decision D3) | ✅ by design |
| `startup_check.g` | `afcBoxTurtle.system_Test` (`_move_lane` ±5 mm when `[AFC_prep] enable`) | RRF's hub probe is a stronger check; Klipper checks on every PREP, RRF only with `Machine_features[6]` | ✅ |
| `brush.g`, `brush_*.g.example` | `macros/Brush.cfg` (`AFC_BRUSH`, `_BRUSH_SERVO`) | RRF: deploy hooks, servo/motor, safe positions, Y-then-X. Klipper: per-extruder vars, IDEX carriage limits, accel override, called **twice** (after poop and after kick) | ✅ |
| `buffer_mix.g` | `AFCBuffer.set_multiplier` → `update_rotation_distance` | Same role. Factor values: §3.7 | ◐ `G20` |
| `calculate_tools.g` | `AFC_extruder` + `TcmdAssign` | RRF must redefine the printer's tools as mixing tools; Klipper only syncs a stepper | ✅ (platform) |
| `config_check.g` | `verify_macro_positions` (blocks loads) + config errors at start-up (missing hub/extruder/buffer, duplicate extruder mapping, LED overlap) | RRF checks more (CAN boards, driver floats, lengths, positions in limits) but never blocks | ✅ |
| `cut.g` | `macros/Cut.cfg` (`AFC_CUT`, `_MOVE_TO_CUTTER_PIN`, `_DO_CUT_MOTION`, `_CLEAR_PIN`, `_CUTTER_SERVO`) | Missing in RRF: safe approach/exit around the pin (`safe_margin_xy`, `safe_move_first` – RRF's `Machine_cut_safe_margin` is unused), pin Z location, servo-extended pin, restore position (`Machine_cut_restore_pos` unused), cut accel, AWD/IDEX currents, negative rip with lane assist, skew disable. Same: count, fast/slow, dwell, rip, pushback, PA restore, current boost | ◐ `G33` |
| `dc_motors.g` | `AFC_assist.Espooler` | Klipper: forward assist during the print when the spool is below 500 g (kick start 70 ms, cruise time from weight), rewind PWM proportional to speed and spool diameter, N20 brake then coast, runtime stats. RRF: on/off (optional fixed PWM) only during unload / optional load assist; `O` lets the motor coast | ◐ `G22` |
| `debug.g` | `logger.debug` | ✅ | ✅ |
| `extruder_setup.g` | `sync_to_extruder` / `unsync_to_extruder` (+ print/load current) | Klipper switches TMC current between load and print current. RRF: `B1` applies `AFC_print_current[u]`, `B0`/`B2` restore the lane current | ✅ `G21` |
| `filament-error.g` | `AFCLane._perform_infinite_runout`, `_perform_pause_runout`, `handle_prep_runout`, `handle_hub_runout`, `handle_toolhead_runout` | Sensor position (B58); no hub/toolhead break detection; Klipper ejects the empty lane and resumes without user action; RRF leaves the tail for the user. RRF offers an interactive reload/other-lane menu (Klipper only pauses) | ◐ B58 `G19` |
| `gather_machine_info.g` | – (Klipper reads extruder objects directly) | platform | ✅ |
| `hex_to_rgb.g` | `AFC_functions.HexConvert`, `HexToLedString` | ✅ | ✅ |
| `kick.g` | `macros/Kick.cfg` | Equivalent; Klipper checks the end point against axis limits and dual-carriage limits; RRF validates positions | ✅ |
| `leds.g` | `AFC_led` + unit `lane_*` LED methods | RRF: 7 colour codes, filament colour for "ready". Klipper: configurable RGBW per state (fault, ready, not ready, loading, unloading, tool loaded, tool loaded idle, tool unloaded), spool illumination LED, logo LEDs, buffer LED, toolhead status/nozzle LEDs, `TURN_ON/OFF_AFC_LED`, look-ahead-timed updates | ◐ `G14` |
| `load_with_turtleneck.g` | `load_sequence` with `pin_tool_start: buffer` | Klipper: fast move then slow homing (`load_then_home`, `load_undershoot` 20 mm), retries with 100 mm back-off, then retract until the advance switch releases to confirm. RRF: fast `H4` to `[2] − AFC_load_undershoot` at `AFC_long_move_speed`, then homing at load speed, then fixed `tn_retract` back-off; no retries, no release check | ◐ `G23` done, retries open |
| `load_with_length.g` | – | Klipper has no sensorless load | ✅ RRF only |
| `load_with_preload.g` | `load_sequence` with `pin_tool_start` sensor | Klipper also uses a `tool_end` sensor and retries. Two-stage load as in load_with_turtleneck (`G23`) | ◐ `G18` |
| `park.g` | `macros/Park.cfg` | Klipper: Z hop from current Z, optional lower `park_z` after the move (less ooze), per-extruder vars | ◐ |
| `poop.g` | `macros/Poop.cfg` (+ `AFC_poop.py`) | Same algorithm (segmented blobs, triangular Z taper). Klipper adds `purge_cool_time` per blob, `purge_z`, `restore_position`; RRF adds the old-stub length when cutting (B48) | ✅ |
| `purge.g` | – | RRF only | ✅ |
| `save_status.g`, `spool_save_status.g` | `afc.save_vars()` | Klipper saves after nearly every state change, incl. the in-print weight every 2 min | ✅ |
| `set_temp_global.g` | `AFC_M104/AFC_M109` (`T`, `D` deadband, ooze check), metadata temperatures, `AFC_SET_SPOOL_TEMP` | RRF tools already have per-tool temps; this macro also takes the slicer purge length | ✅ |
| `spool_read_all.g`, `spool_write.g` | `AFC_spool.set_spoolID`, Spoolman via Moonraker | local files vs Spoolman | ◐ `G10` |
| `step_through_macro.g` | – | dead code (no callers) | – |
| `tfree.g` | `TOOL_UNLOAD` / `unload_sequence` / `do_tool_cut_tip_form` | §3.4. Missing: verify the toolhead is empty (sensor), unload attempts, espooler-assisted rewind, separate unload bowden length, hub cutter, `post_unload_macro`, z-hop | ◐ `G18` `G22` `G29` `G32` |
| `tip_form.g` | `AFC_form_tip.tip_form` | Same parameters. Differences: B59 ramming; Klipper's separation is −15 mm then 70/20/10 % of the rest at falling speeds, RRF two moves; Klipper ramps cooling speeds linearly, RRF first slow then fast; Klipper restores the temperature afterwards; `TEST/GET/SET_TIP_FORMING` commands | ✅ (K1-03) |
| `tool_load_no_files.g` | `SET_LANE_LOADED` (sync + set tooled) | Wrapped by `Lane - Set Loaded In Toolhead` (`G24`) | ✅ |
| `tool_map_swap.g` | `SET_MAP` | Equivalent permutation. RRF restricts to lanes of the same head | ✅ |
| `tpost.g` | tail of `TOOL_LOAD` + `restore_pos` | §3.3; missing wipe between poop and kick, `post_load_macro`, z-hop restore, toolchange counter | ◐ `G29` |
| `tpre.g` | `TOOL_LOAD` + first half of `load_sequence` | §3.3; checks the lane **record** instead of the live load switch; no `park_pre_load`; no per-lane `custom_load_cmd` | ◐ `G26` `G29` |
| `triggers.g` | `prep_callback` + `afcBoxTurtle.prep_load/prep_post_load` | §3.2; no removal handling, no spool defaults/scanner, no `post_prep_macro` | ◐ `G26` `G29` |
| `unload.g` | `LANE_UNLOAD` + `afcBoxTurtle.eject_lane` | Equivalent (back to the load switch + clearance); Klipper uses the espooler rewind, RRF the DC motor | ✅ |
| `validate_job.g` | – | RRF only | ✅ RRF only |

### 4.3 Print workflow (`sys/`)

| RRF file | Klipper counterpart | Differences | Gap |
|---|---|---|---|
| `daemon.g` | `AFCLane.update_weight_callback`, `Espooler.timer_callback`, buffer fault timer | 10 s polling vs Klipper's timers (10 s weight, 5 s assist, 0.5 s buffer fault). B57 | ◐ B57 |
| `start_print.g` | user `PRINT_START` (not part of AFC); AFC reads metadata on `reset_file` | RRF ships a start macro with soak, job validation, initial tool | ✅ |
| `start_after_delay.g` | – | third-party soak timer | – |
| `stop.g` | user `PRINT_END`/`CANCEL_PRINT` (`RESET_AFC_MAPPING` suggested) | RRF unloads on cancel and resets temps; it does **not** reset the tool map (Klipper's suggested `RESET_AFC_MAPPING` does) | ◐ |
| generated `tpre/tpost/tfree.g`, `trigger<N>.g`, `home'f.g`, `filament-error.g` | `TcmdAssign` + `_rename` of `PAUSE`, `RESUME`, `UNLOAD_FILAMENT`, `M104`, `M109` | platform | ✅ |

### 4.4 User macros (`macros/`)

| RRF macro | Klipper equivalent | Differences | Gap |
|---|---|---|---|
| `Create System Files` | automatic at start-up | RRF needs a manual run after every config change that renumbers lanes | ◐ |
| `Lane - Map Tool` | `SET_MAP`, `RESET_AFC_MAPPING` | Klipper can also reset runout lanes in the same call and remembers manual maps (`map:` in config) | ✅ |
| `Lane - Mark Loaded` | `HUB_LOAD`-less state fix; closest `SET_LANE_LOADED` (toolhead) | RRF marks the lane present only; the toolhead variant is `Lane - Set Loaded In Toolhead` | ✅ `G24` |
| `Lane - Mark Unloaded` | `AFC_RECOVER_LANE`, `UNSET_LANE_LOADED` | RRF clears lane presence; "loaded in toolhead" is cleared by `Lane - Clear Toolhead` | ✅ `G24` |
| `Lane - Measure First` | `CALIBRATE_AFC LANE=` | Klipper: tolerance search, writes the config, "all lanes" in one go | ◐ |
| `Lane - Measure Main Length` | `CALIBRATE_AFC BOWDEN=` | Klipper writes `afc_bowden_length` **and** `afc_unload_bowden_length` per hub | ✅ |
| `Lane - Report First/Main Lengths` | `SET_HUB_DIST` / `SET_BOWDEN_LENGTH` print current values | ✅ | ✅ |
| `Lane - Reset First Length` | `SET_HUB_DIST LENGTH=reset` | Klipper can also adjust by ±mm and save | ◐ `G34` |
| `Lane - Set Backup` | `SET_RUNOUT` | ✅ | ✅ |
| `Lane - Set Filament` | `SET_COLOR`, `SET_MATERIAL` (density, diameter, empty weight), `AFC_SET_SPOOL_TEMP` (bed + nozzle) | RRF: no bed temperature, no density per lane without a spool record | ◐ |
| `Lane - Park` | `HUB_LOAD` | ✅ | ✅ |
| `Lane - Unload` | `LANE_UNLOAD`, `BT_LANE_EJECT` | ✅ | ✅ |
| `Lane - Unload to Hub` | `AFC_RESET` / `AFC_LANE_RESET` | ✅ | ✅ |
| `Spool - Create/Assign/Unassign/Delete/Inventory/Report` | `SET_SPOOL_ID` + Spoolman UI, `SET_WEIGHT`, `SET_NEXT_SPOOL_ID`, `AFC_SET_REMEMBER_SPOOL` | RRF manages its own records (ids 0–99); no weight, no "next spool", no remember-spool | ◐ `G10` `G37` |
| `Test - DC Motor` | `TEST LANE=` (rewind 100/50/30/10 %), `TEST_ESPOOLER_ASSIST` | ✅ | ✅ |
| `Test - Hub Switch`, `Test - Turtleneck` | `QUERY_BUFFER`, sensors in the GUI (`enable_sensors_in_gui`) | Klipper shows live states permanently | ◐ `G35` |
| `Test - LEDs` | – (`TURN_ON/OFF_AFC_LED`) | RRF better for testing | ✅ |
| `Lane - Move` | `LANE_MOVE`, `BT_LANE_MOVE` | manual lane jog (`A`, `D` ±mm, `F1` force while printing) | ✅ `G24` |
| *(none)* | `AFC_TEST_LANES`, `TEST_LANE` | load/unload stress test | ✗ `G28` |
| *(none)* | `AFC_STATS`, `AFC_RESET_STATS`, `AFC_CHANGE_BLADE` | statistics | ✗ `G27` |
| *(none)* | `AFC_QUIET_MODE` | slow lane moves at night | ✗ `G23` |
| *(none)* | `AFC_TOGGLE_MACRO` | toggle cut/park/poop/kick/wipe/tip at run time | ◐ (`set global.Machine_features[i]` from the console, not persisted) |

### 4.5 Other repo files

| File | Klipper | Notes |
|---|---|---|
| `btncmd.json` | Mainsail/Fluidd AFC panel, KlipperScreen AFC panel | unit 0 only (`G35`) |
| `docs/maintainers/tools/*` | `tests/` (pytest per module, klippy integration tests), `.github/workflows` lint + tests | RRF has static checks only |
| `README.md`, `DOCUMENTATION.md` | afcproject.dev, `utilities/generate_docs.py` builds the command reference from docstrings | RRF docs are hand-written |
| – | `install-afc.sh`, `update-afc.sh`, `troubleshooting/afc-debug.sh` | installer/updater/debug bundle; RRF is copied by hand (`G35`) |

---

## 5. Klipper command inventory → RRF

Every BoxTurtle-relevant command the add-on registers. "Internal" = prompt helpers.

| Klipper command | Purpose | RRF equivalent |
|---|---|---|
| `T<n>` (generated), `CHANGE_TOOL LANE= PURGE_LENGTH= NEW_EXTRUDER_TEMP=` | tool change | `T<n>` (purge via `set_temp_global C`) |
| `TOOL_LOAD LANE= PURGE_LENGTH=` | load a lane to the toolhead | `T<n>` |
| `TOOL_UNLOAD LANE=` (also `UNLOAD_FILAMENT`) | unload the toolhead | `T-1` |
| `LANE_UNLOAD LANE=`, `BT_LANE_EJECT` | eject a lane | `Lane - Unload` |
| `LANE_MOVE LANE= DISTANCE= FORCE=`, `BT_LANE_MOVE` | jog a lane | ✅ `Lane - Move A<lane tool> D<mm> [F1]` (`G24`) |
| `HUB_LOAD LANE=` | load a lane to the hub/park | `Lane - Park` |
| `SET_LANE_LOADED LANE=` | declare a lane loaded in the toolhead | ✅ `Lane - Set Loaded In Toolhead A<lane tool>` (`G24`) |
| `UNSET_LANE_LOADED` | clear the toolhead-loaded state | ✅ `Lane - Clear Toolhead` (`G24`) |
| `AFC_RECOVER_LANE LANE=` | reset a lane's state | `Lane - Mark Unloaded` |
| `PREP`, `BT_PREP` | re-run start-up checks | ✗ (reboot, or `startup_check.g` by hand) |
| `AFC_CALIBRATION`, `UNIT_CALIBRATION`, `UNIT_LANE_CALIBRATION`, `UNIT_BOW_CALIBRATION`, `ALL_CALIBRATION`, `CALIBRATE_AFC`, `AFC_CALI_FAIL`*, `AFC_HAPPY_P`* | calibration wizard | `Lane - Measure First`, `Lane - Measure Main Length` |
| `SET_HUB_DIST`, `SAVE_HUB_DIST` | adjust/save `dist_hub` | ◐ `Lane - Reset First Length` (`G34`) |
| `SET_BOWDEN_LENGTH HUB= LENGTH= UNLOAD_LENGTH=` | adjust bowden | ◐ Measure Main Length method 1 typed value (`G34`) |
| `AFC_RESET`, `AFC_LANE_RESET` | pull a lane back behind the hub | `Lane - Unload to Hub` |
| `AFC_TEST_LANES`, `TEST_LANE_ITERATIONS`*, `TEST_LANE` | stress test | ✗ `G28` |
| `TEST LANE=` | espooler rewind test | `Test - DC Motor` |
| `SET_ESPOOLER_VALUES`, `TEST_ESPOOLER_ASSIST`, `ENABLE_ESPOOLER_ASSIST`, `DISABLE_ESPOOLER_ASSIST`, `AFC_RESET_MOTOR_TIME` | espooler tuning | ✗ `G22` |
| `SET_LONG_MOVE_SPEED`, `SET_SPEED_MULTIPLIER`, `SAVE_SPEED_MULTIPLIER` | lane speed / espooler multipliers live | ✗ `G34` |
| `AFC_QUIET_MODE SPEED= ENABLE=` | quiet mode | ✗ `G23` |
| `AFC_TOGGLE_MACRO` | toggle cut/park/poop/kick/wipe/tip | ◐ |
| `SET_MAP`, `RESET_AFC_MAPPING RUNOUT=` | tool → lane map | `Lane - Map Tool` |
| `SET_RUNOUT LANE= RUNOUT=` | infinite-spool backup | `Lane - Set Backup` |
| `SET_COLOR`, `SET_MATERIAL`, `AFC_SET_SPOOL_TEMP` | lane metadata | `Lane - Set Filament` |
| `SET_WEIGHT` | remaining weight | ✗ (length in spool records) |
| `SET_SPOOL_ID`, `SET_NEXT_SPOOL_ID`, `AFC_SET_REMEMBER_SPOOL` | Spoolman / scanner | `Spool - Assign to Lane`; ✗ next spool, remember spool (`G37`) |
| `QUERY_BUFFER`, `ENABLE_BUFFER`, `DISABLE_BUFFER`, `SET_BUFFER_MULTIPLIER`, `SET_ROTATION_FACTOR`, `AFC_SET_ERROR_SENSITIVITY`, `AFC_SET_FPS_SET_POINT` | buffer | `Test - Turtleneck`; rest ✗ `G20` |
| `UPDATE_TOOLHEAD_SENSORS`, `SAVE_EXTRUDER_VALUES` | `tool_stn` etc. live + save | ✗ `G34` |
| `TEST_AFC_TIP_FORMING`, `GET_TIP_FORMING`, `SET_TIP_FORMING` | tip forming | ✗ (call `tip_form.g` by hand) |
| `AFC_STATS`, `AFC_RESET_STATS`, `AFC_CHANGE_BLADE` | statistics, blade wear | ✗ `G27` |
| `TURN_ON_AFC_LED`, `TURN_OFF_AFC_LED`, `AFC_SET_EXTRUDER_LED` | LEDs | ✗ (`Test - LEDs` only) `G14` |
| `AFC_M104`, `AFC_M109` (`T`, `D`) | per-tool temps with lane map | native `M104 T`/`M109 T`/`M568` |
| `AFC_PAUSE`, `AFC_RESUME`, `BT_RESUME`, `RESET_FAILURE` | pause/resume with position restore | user `pause.g`/`resume.g` `G38` |
| `AFC_CLEAR_MESSAGE`, `_AFC_TEST_MESSAGES` | GUI message queue | n/a |
| `SET_AFC_TOOLCHANGES` | deprecated | n/a |
| `AFC_GET_TD_ONE_DATA`, `AFC_GET_TD_ONE_LANE_DATA`, `AFC_RESET_TD1`, `AFC_UNIT_TD_ONE_CALIBRATION` | TD-1 colour/TD sensor | ✗ `G36` |
| `HUB_CUT_TEST` | hub cutter | ✗ `G32` |
| `AFC_STEPPER_HOME` | home a lane stepper to an endstop | ✗ |
| `AFC_SELECT_LANE`, `AFC_UNSELECT_LANE` | selector units | n/a for BoxTurtle |
| `AFC_SELECT_TOOL`, `AFC_UNSELECT_TOOL`, `AFC_SET_TOOLHEAD_LED` | toolchangers | ✗ `G39` |
| `QUERY_FILAMENT_SENSOR`, `SET_FILAMENT_SENSOR` (virtual sensors), bypass / quiet switches | GUI switches | ✗ `G25` |
| `AFC_PARK`, `AFC_KICK`, `AFC_CUT`, `AFC_POOP`, `AFC_BRUSH`, `AFC_DISABLE_SKEW`, `AFC_ENABLE_SKEW` | toolhead macros | `park.g`, `kick.g`, `cut.g`, `poop.g`, `brush.g` (no skew handling; RRF `M556` skew is not touched) |

---

## 6. Klipper setting inventory → RRF

Grouped; defaults in brackets (code default / shipped `AFC.cfg`). Settings that exist only for other unit types,
Snapmaker, Moonraker or TD-1 are left out.

### 6.1 `[AFC]` (global; most can be overridden per unit and lane)

| Klipper | RRF | Gap |
|---|---|---|
| `VarFile` | `Status/status.g` | ✅ |
| `default_material_temps` [default 235, PLA 210, PETG 235, ABS 235, ASA 235], `default_material_type`, `common_density_values` | `Machine_material_temps` / `_density` | ✅ (K6-01) |
| `temp_wait_tolerance` [5], `lower_extruder_temp_on_change`, `restore_extruder_temp_on_load_or_unload`, `toolchange_temp_drop` | `M116`, RRF standby temps | ◐ |
| `disable_weight_check`, `disable_ooze_check`, `disable_print_temp_check` | – | n/a |
| `auto_spool_switch` [False], `auto_spool_switch_threshold` [25 g] | `Machine_low_spool` (warning) | ◐ `G41` |
| `led_*` (12 colours) | fixed colour codes | ◐ `G14` |
| `tool_cut` [True], `tool_cut_cmd`, `tool_cut_threshold` [10000] | `Machine_features[1]`; no counter | ◐ `G27` |
| `park`, `kick`, `wipe`, `poop` (+ `_cmd`), `form_tip`, `form_tip_cmd` | `Machine_features[0..5]`, `Machine_tip_forming` (no custom macro names) | ◐ `G29` |
| `park_pre_load`, `park_pre_load_cmd`, `post_load_macro`, `post_unload_macro` | – | ✗ `G29` |
| `auto_home` [False], `auto_level_macro`, `disable_homing_check` | always `G28` when not homed | ◐ |
| `long_moves_speed` [100/150], `long_moves_accel` [400/250], `short_moves_speed` [25/50], `short_moves_accel` [400/300], `short_move_dis` [10], `max_move_dis`, `rev_long_moves_speed_factor` | `AFC_load_retract_speed` {35,35,5} per unit, `AFC_long_move_speed` 60 (fast load stage), `AFC_steppers` max 60 mm/s, accel 3000 | ◐ `G23` |
| `quiet_moves_speed`, `show_quiet_mode` | – | ✗ `G23` |
| `homing_enabled`, `home_to_hub`, `home_to_tool`, `load_then_home`, `load_undershoot` [20], `tool_homing_distance` [200], `homing_overshoot` [50], `homing_delta` [300] | always endstop-stopped moves, bounded by expected length + 100; `load_then_home` + `load_undershoot` = `AFC_long_move_speed` + `AFC_load_undershoot` [50] | ◐ `G23` |
| `tool_max_unload_attempts` [4], `tool_max_load_checks` [4], `max_move_tries` [20] | fixed: 5 hub retries, single verified moves | ◐ |
| `z_hop` [0/5], `resume_speed`, `resume_z_speed`, `xy_resume`, `error_timeout` [36000] | `G1 R2 … Z5`; user pause/resume | ◐ `G38` |
| `global_print_current` | `AFC_print_current[u]` (per unit, 0 = off) | ✅ `G21` |
| `enable_assist`, `enable_assist_weight` [500], `assisted_unload`, `n20_break_delay_time`, `spool_ratio`, `full_weight` | `AFC_features[u][0]`, `AFC_dc_speed`, `AFC_dc_freq`, `AFC_dc_load_assist` | ◐ `G22` |
| `enable_hub_runout`, `enable_tool_runout`, `enable_runout_in_bypass`, `debounce_delay`, `unload_on_runout`, `pause_when_bypass_active` | – (runout always on, always unloads) | ✗ `G19` `G25` |
| `load_to_hub` [True] | always parks on insert | ✅ |
| `enable_sensors_in_gui` | – | ✗ `G35` |
| `force_assign_map`, `show_macros`, `print_short_stats`, `debug`, `testing`, `trsync_*`, `moonraker_*` | `Machine_debug` | n/a |

### 6.2 `[AFC_BoxTurtle]` / `[AFC_stepper laneN]`

| Klipper | RRF | Gap |
|---|---|---|
| `unit`, `hub`, `extruder`, `buffer`, `map` | `AFC_unit_CAN_ids`, implicit hub/buffer per unit, `tool_and_motion`, `AFC_tool_map` | ✅ |
| `prep`, `load` pins | `AFC_prep_switch`, `AFC_load_switch` | ✅ |
| `step/dir/enable`, `microsteps`, `rotation_distance`, TMC `run_current` | `AFC_steppers` (driver, dir, microsteps, steps/mm, current, jerk, speed, accel) | ✅ |
| `print_current` | per unit only (`AFC_print_current[u]`) | ◐ `G21` |
| `dist_hub` [60], `park_dist` (unused) | `AFC_lanes[u][l][1]` | ✅ |
| `led_index`, `led_spool_index`, `led_logo_index`, `led_use_filament_color` | `AFC_neopixel`; filament colour always used for "ready" | ◐ `G14` |
| `afc_motor_rwd/fwd/enb`, `pwm`, `hardware_pwm`, `fwd/rwd_speed_multiplier`, `spool_inner/outer_diameter`, `empty_spool_weight`, `assist_max_motor_rpm`, `kick_start_time`, `delta_movement`, `timer_delay`, `enable_kick_start` | `AFC_SLP_pins`, `AFC_DC_pins`, one global duty cycle | ◐ `G22` |
| `filament_diameter`, `filament_density` | `Machine_filament_diameter`; density per spool record | ◐ |
| `remember_spool` | – | ✗ `G37` |
| `custom_load_cmd`, `custom_unload_cmd`, `post_prep_macro` | – | ✗ `G29` |
| `standalone`, `selector`, `td1_*`, `calibrated_lane` | – | n/a / `G36` |
| `extruder_clear_dis` [50] | unload.g `additional_unload` 120 | ✅ |
| `enable_buffer_tool_check` | – | ✗ |

### 6.3 `[AFC_hub]`, `[AFC_extruder]`, `[AFC_buffer]`, `[AFC_prep]`, `[AFC_form_tip]`

| Klipper | RRF | Gap |
|---|---|---|
| hub `switch_pin` (or `virtual`), `use_dist_hub` | `AFC_hub_switch` (required) | ✗ `G31` |
| hub `move_dis` [75], `hub_clear_move_dis` [65], `afc_bowden_length` [900], `afc_unload_bowden_length`, `assisted_retract` | `AFC_hub_load_distance`, `AFC_hub_retract_distance`, `[2]−[1]` | ◐ |
| hub `cut`, `cut_cmd`, `cut_servo_*`, `cut_dist`, `cut_clear`, `cut_min_length`, `cut_confirm` | – | ✗ `G32` |
| extruder `pin_tool_start` (pin or `buffer`), `pin_tool_end` | load method 2 switch / method 0 TN; `Machine_extruder_switches[1]` unused | ◐ `G18` |
| extruder `tool_stn` [72], `tool_stn_unload` [100], `tool_sensor_after_extruder` [0], `tool_load_speed`/`tool_unload_speed` [25] | `Machine_extruder_measurements`, `AFC_load_retract_speed[u][2]`, fixed F600 retract | ◐ |
| extruder `deadband`, `toolchange_temp_drop`, LED options, `custom_tool_swap`, `custom_unselect` | – | n/a |
| buffer `advance_pin`, `trailing_pin` | `AFC_TN_switches` | ✅ |
| buffer `multiplier_high` [1.1], `multiplier_low` [0.9] | fixed 1.05 / 0.95 | ◐ `G20` |
| buffer `filament_error_sensitivity` [0–10], `led_*`, `type: FPS_PSF` options | – | ◐ K2-02 (LEDs: K4-07) |
| prep `enable`, `delay_time`, `disable_unload_filament_remapping`, `capture_td1_data` | `Machine_features[6]` | ◐ |
| form_tip (15 options) | `Machine_tip_*` | ✅ (K1-03) |

---

## 7. Out of scope for a BoxTurtle-on-RRF port (inventory only)

| Klipper module | What it is | RRF relevance |
|---|---|---|
| `AFC_NightOwl`, `AFC_HTLF`, `AFC_QuattroBox`, `AFC_vivid`, `AFC_EMU`, `AFC_Claymore`, `AFC_OAMS`, `AFC_OpenAMS`, `temperature_oams` | other filament changers (selector, drive-stepper, stepperless, serial-protocol units) | `G42`: the RRF data model (one driver per lane, one hub per unit) only fits BoxTurtle-like units |
| Snapmaker U1 support (`AFCU1Lane`, `U1_extended_firmware_install.sh`) | side feeders, print task config | n/a |
| TD-1 (`check_for_td1*`, calibration, capture on load) | colour/transmission-distance scanner via Moonraker | `G36`, needs a host |
| `AFC_moonraker`, `AFC_stats`, Spoolman, `lane_data`, webhooks | host services | `G10`, `G27`, `G35`; RRF in SBC mode could reach them through a DSF plugin |
| `AFC_Toolchanger` | toolchangers with lanes per head, standalone extruders, tool LEDs | `G39`; RRF stage 1 covers IDEX in one motion system only |
| `AFC_button` | physical per-lane buttons (short: load/unload, long: eject) | `G40`; doable with `M950 J` + `M581` |
| Installer / updater / debug bundle | shell scripts | `G35` |

### 7.1 What the host-side items would take (K8-02 … K8-06, KD2: out of scope for now)

* **K8-02 Spoolman (G10):** needs an SBC with a DSF plugin that reads `spool_tracking` / `spool_active_data` through the DSF object model API,
  calls Spoolman's REST API (`/api/v1/spool/<id>/use` for the consumption, `GET` for the spool metadata) and writes the metadata back with `set global…`.
  RRF alone cannot make HTTP calls. The local spool files and `Spool - Set Weight` / `Set Next` (K6-05) cover the standalone case.
* **Slicer lane data:** Klipper publishes lane colours / materials to the slicer through Moonraker. No known slicer reads this from a Duet. Not applicable.
* **K8-04 TD-1 (G36):** a USB device on the host; only a DSF plugin could read it. Not applicable on a standalone Duet.
* **K8-05 other unit types (G42):** the data model is one driver per lane and one hub per unit; selector and stepperless units (NightOwl, HTLF, OpenAMS …) would
  need a different model. Not planned.
* **K8-06 runtime tests:** Klipper has pytest suites; a meta-G-code simulator does not exist, so the lint / `check_locals.py` / `xref_globals.py` gates are the safety net.
  A useful addition would be a check for globals that are declared but never read (the `Machine_extruder_switches[1]` class).

---

## 8. Gap register (continues AUDIT.md §3)

Open gaps already in AUDIT.md and still open after this comparison: `G07` pause/resume (partial), `G10` weight-based
tracking / Spoolman, `G12` jam detection, `G14` LED states (partial), `G15` multi-tool (stage 1), `G17` per-filament
defaults. The table below adds `G18`–`G42`. **RRF building blocks** names the firmware features an implementation would
use (all RRF 3.7).

| ID | Gap | Klipper reference | RRF building blocks / notes | Prio |
|---|---|---|---|---|
| G18 | Toolhead sensors: `pin_tool_start` (before gears) and `pin_tool_end` (after gears) for load verification, "toolhead empty" check after unload with retries, and runout/break detection while printing. `Machine_extruder_switches[1]` is declared but never read | `AFC_extruder`, `load_sequence`, `unload_sequence`, `handle_toolhead_runout` | `M950 J` + read `sensors.gpIn` after the toolhead retract; `M591` on the AFC extruder or an `M581` trigger for in-print monitoring; `G1 H1 E` (`M574 E`) as already used for initial unload 1 | High |
| G19 | Runout on the prep switch (before the lane gears) and hub/toolhead break detection (prep+load present, hub or toolhead lost = break/jam → pause, no lane swap) | `handle_prep_runout`, `handle_hub_runout`, `handle_toolhead_runout` | Prep pins are bound as `M950 J` lane-trigger inputs at boot, so `M591 C<prep pin>` needs the J freed in tpost and re-bound in tfree, **or** keep the J and use an `M581.1` expression trigger on `sensors.gpIn[prepJ].value == 0` while printing (fires during a print, unlike `M581 R2`). See B58 | High; **hub/toolhead break monitors done (K1-02 part 1)**, prep-switch runout + eject waits for K1-01 (KD1) |
| G20 | Buffer parity: latch the multiplier until the opposite switch fires; configurable `multiplier_high/low` (default 1.1/0.9); live-tunable; clog / not-feeding detection when the extruder advances N mm without a buffer state change; buffer LED | `AFC_buffer.AFCBuffer` | Generated trigger files read `global.AFC_buffer_factor[u]`; `daemon.g` or an `M581.1` trigger compares `move.extruders[e].position` with the position stored at the last buffer edge | High; **done (K2-02)**; LEDs and saving the settings: K4-07 / K4-06 |
| G21 | Lower lane stepper current while synced for printing | `print_current`, `global_print_current` | `M906 E` in `extruder_setup.g B1`/tpost; restore in tfree. **Implemented (implemented 2026-10-20, hardware check H21–H23):** `AFC_print_current[u]` (0 = off) applied by `extruder_setup.g B1`, restored by `B2` at the start of tfree and by `B0` | Med |
| G22 | Espooler assist while printing (spool < `enable_assist_weight`), PWM rewind scaled to speed and spool diameter, brake/coast, motor runtime | `AFC_assist.Espooler` | `daemon.g` tick with an extrusion delta; `M950 P … Q` PWM already supported; needs weight/diameter (G10) | Med **done (K3-03)** |
| G23 | Load speed profile: fast bowden move then slow homing (`load_then_home`, `load_undershoot`), long/short speeds, quiet mode | `afcUnit.load_then_home`, `SpeedMode` | Split the `G1 H4` in `load_with_*` into `G1 'f([2]−undershoot)` at a long speed + `G1 H4` at a short speed; global `AFC_quiet` caps `F`. **Implemented (implemented 2026-10-20, hardware check H21–H23)** without quiet mode: `AFC_long_move_speed[u]` (60 mm/s, 0 = off) and `AFC_load_undershoot[u]` (50 mm) in load_with_turtleneck / load_with_preload; the fast stage is an `H4` on the same switch (not a plain `G1`) so a stored length longer than the path still stops at the switch | Med **done (K3-02 A+B)** |
| G24 | Recovery commands: jog a lane (`LANE_MOVE`), declare a lane loaded in the toolhead (`SET_LANE_LOADED` = `T<n> P0` + `tool_load_no_files.g`), clear the toolhead state (`UNSET_LANE_LOADED`) | `AFC.cmd_LANE_MOVE`, `AFCLane.cmd_SET_LANE_LOADED`, `AFC.cmd_UNSET_LANE_LOADED` | New `macros/Lane - Move`, `Lane - Set Loaded In Toolhead`, `Lane - Clear Toolhead`; reuse `lane_motion_begin/end`. **Implemented (implemented 2026-10-20, hardware check H21–H23)**; the state macros arm/disarm the in-print sensors through the new `tool_sensors.g` (shared with tpost/tfree) | High |
| G25 | Bypass: print with manually fed filament (hardware bypass sensor or virtual switch) without AFC tool changes | `bypass`, `virtual_bypass`, `pause_when_bypass_active` | A `Machine_bypass` flag that makes tfree/tpre/tpost skip and keeps the AFC extruder ratio 0 | Med **done (K4-02)** |
| G26 | Lane removal while idle (prep falls → lane empty, spool cleared) and tpre checking the **live** load switch instead of the record | `handle_prep_runout` (not printing), `load_state` | Add an `S0` edge on the lane trigger (`M581 … S0`, one trigger may hold both edges) and handle it in `trigger<N>.g`; read the load switch in tpre (bind as the hub J does) | Med **done (K3-04)** |
| G27 | Statistics: tool changes (with/without error), average load/unload/change time, lane load counts, cut count + blade-change date + warning threshold, espooler runtime | `AFC_stats`, `AFCExtruderStats` | `Status/stats.g` written by tpost/tfree; `tool_cut_threshold` warning in config_check | Low **done (K4-04)** |
| G28 | Load/unload stress test over one or all lanes, N iterations, random order | `AFC_TEST_LANES`, `TEST_LANE` | `macros/Test - Lanes`: `T<n>`, extrude 10 mm, `T-1`, stop on `AFC_error_count` change | Med **done (K4-03)** |
| G29 | User hooks: `park_pre_load`, `post_load_macro`, `post_unload_macro`, `post_prep_macro`, per-lane `custom_load_cmd`/`custom_unload_cmd`, custom cut/park/poop/kick/wipe/tip macro names | `[AFC]`, `[AFC_stepper]` | `if fileexists("0:/sys/AFC/user/post_load.g")` calls at fixed points | Med **done (K6-02)** |
| G31 | Hubless / direct lanes (`hub: direct`, virtual hub = any load switch) | `AFC_hub.is_virtual_pin`, `is_direct_hub` | tpre/tfree need a no-hub path using the load switch and lengths | Low |
| G32 | Hub cutter (servo, Snappy) on unload | `afc_hub.hub_cut`, `HUB_CUT_TEST` | `M950 S` + `M280`, after the hub-clear in tfree | Low |
| G33 | Cut macro parity: safe approach/exit around the pin (`safe_margin_xy`, `safe_move_first`), pin Z, servo-extended pin, restore position, cut accel; `Machine_cut_safe_margin`/`Machine_cut_restore_pos` are unused | `macros/Cut.cfg` | `cut.g` | Med **done (K5-01)** |
| G34 | Live-tunable settings with save: hub distance ±mm, bowden length, speeds, buffer factors, `tool_stn`, tip forming; persisted | `SET_HUB_DIST`/`SAVE_HUB_DIST`, `SET_BOWDEN_LENGTH`, `SET_LONG_MOVE_SPEED`, `UPDATE_TOOLHEAD_SENSORS`/`SAVE_EXTRUDER_VALUES`, `SET_TIP_FORMING` | Write overrides to `Status/user_overrides.g` (echo), loaded after the user vars | Low **done (K4-06)** |
| G35 | UI and tooling: live sensor states, AFC status panel, multi-unit BtnCmd, installer/updater | Mainsail/Fluidd panel, `afc/status`, `install-afc.sh` | DWC plugin or BtnCmd per unit; needs the sensors bound permanently (see 2.1) | Low |
| G36 | TD-1 colour/TD scanner | `td1_*` | needs a host | n/a |
| G37 | `remember_spool`, `SET_NEXT_SPOOL_ID` (NFC/scanner pre-assignment), vendor/filament name/multi-colour fields, weight check on assign | `AFC_spool` | `global.spool_next_id` consumed by triggers.g | Low **done (K6-05)** |
| G38 | AFC-owned pause/resume: Z-hop on pause, restore position on resume after an AFC error, longer idle timeout while paused | `AFC_PAUSE`, `AFC_RESUME`, `error_timeout` | Ship `pause.g`/`resume.g` examples that use `M226`/`G1 R1` correctly (AUDIT G07) | Med **done (K6-03)** |
| G39 | Toolchangers (lanes per head, standalone heads) and per-extruder macro variables | `AFC_Toolchanger`, `_AFC_*_VARS_<extruder>` | Stage 2 of D5 | Low |
| G40 | Physical lane buttons (short = load/unload, long = eject) | `AFC_button` | `M950 J` + `M581` → generated trigger files | Low |
| G41 | Automatic spool switch at a remaining-length threshold (not just a warning) | `auto_spool_switch` | `daemon.g` starts the same flow as `filament-error.g` when `AFC_spool_left` ≤ threshold and a backup lane exists | Low **done (K6-04)** |
| G42 | Other unit types | §7 | n/a | n/a |

(`G30` intentionally unused: per-filament default temperatures are `G17`.)

---

## 9. Recommended order

1. **B58 / G19** – decide on hardware which switch is upstream of the lane gears (load the lane, retract until the load
   switch opens, check whether the lane motor still moves the filament). If confirmed, move runout sensing to the prep
   switch and add hub/toolhead break detection. Re-run hardware test H14.
2. **B57** – one-line fix in `sys/daemon.g` (`AFC_tool_map` instead of `Tool_to_AFC`); add a check to H15.
3. ~~**G24** recovery macros, **G21** print current, **G23** two-stage load – small, independent, high value.~~ Done 2026-10-20 (hardware checks H21–H23).
4. **G20** buffer latch + fault detection, then **G18** toolhead sensors.
5. **G26** removal detection + live load-switch check in tpre.
6. **G29** hooks, **G33** cut parity, **G28** stress test, **G38** pause/resume examples.
7. The rest by demand.

Every item that changes behaviour needs a new row in AUDIT.md §7 (hardware checklist).

The implementation tasks for every gap in this document are in [KLIPPER_PARITY_PLAN.md](KLIPPER_PARITY_PLAN.md).
