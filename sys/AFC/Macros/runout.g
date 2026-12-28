; === Runout / break handling (runout.g) ===
; Handles a paused print after a lane problem. Called with the print already paused by
;   filament-error.g (reason 0: the lane's load switch opened = runout, the M591 monitor) and
;   sys/daemon.g  (reasons 1 and 2: a hub / toolhead break monitor fired, AFC_runout_request, K1-02).
; param.A tool number (the RRF tool, resolved to its lane through AFC_tool_map)
; param.R reason: 0 runout (default), 1 break or jam between the lane and the hub, 2 break or jam between the hub and the toolhead
;   (3 low spool, K6-04, is reserved)
;
; Reasons 1 and 2 never swap lanes and never unload (Klipper: a break is not a runout): the lane is flagged (state 7, LED red,
; message, log) and the print stays paused so the filament path can be fixed; then Resume.
; Reason 0 flow: T-1 (tfree pulls the tail back) -> mark the lane empty ->
;   infinite spool: the lane's backup (AFC_lane_backup) takes over this tool (tool map swap), T<n>, M24
;   otherwise a menu: reload this lane / use another lane / leave it paused.
;   Machine_runout[3] = false: with no loaded backup lane nothing is unloaded, the print just stays paused (Klipper behaviour).
; Needs a resume.g that returns the head to the pause position (the unload moves the head).
; M291 menus use J2 and test `result`; R2 triggers do not fire while a job is paused, so reloading is detected by reading
; the lane's prep switch directly.

if !exists(param.A)
    M118 S"runout.g needs A (tool)"
    M99

var tool = param.A
var reason = 0
if exists(param.R)
    set var.reason = param.R
var unit_number = 0
var lane_number = 0
var lane_tool = 0
var errors = 0
var choice = 2
var tries = 0
var u = 0
var l = 0
var backup = -1
var has_backup = false
var done = false

if var.tool < 0 || var.tool >= #global.AFC_tool_map
    M118 S{"runout.g: tool "^var.tool^" is not an AFC tool"}
    M99
if state.status != "paused"
    M118 S"AFC: runout.g needs a paused print - nothing was done"
    M99

set var.unit_number = global.AFC_tool_map[var.tool][0]
set var.lane_number = global.AFC_tool_map[var.tool][1]
set var.lane_tool = global.AFC_lane_to_tool[var.unit_number][var.lane_number]

; --- Reasons 1 and 2: a break or jam. Report it and stay paused ---
if var.reason == 1
    M98 P"0:/sys/AFC/Macros/afc_error.g" S{"Break or jam between the lane and the hub (Unit "^var.unit_number^" Lane "^var.lane_number^"): the lane sees filament, the hub does not. Fix it, then resume."} T{var.lane_tool}
    M99
if var.reason == 2
    M98 P"0:/sys/AFC/Macros/afc_error.g" S{"Break or jam between the hub and the toolhead (Unit "^var.unit_number^" Lane "^var.lane_number^"): the hub sees filament, the toolhead sensor does not. Fix it, then resume."} T{var.lane_tool}
    M99

; --- Reason 3: the spool is nearly empty and a loaded backup lane takes over (K6-04). The old lane keeps its filament (it is parked by T-1) ---
if var.reason == 3
    set var.backup = global.AFC_lane_backup[var.unit_number][var.lane_number]
    if var.backup < 0 || var.backup >= #global.Tool_to_AFC
        M118 S"AFC: automatic spool switch requested without a backup lane - the print stays paused"
        M99
    M118 S{"AFC: the spool of tool "^var.tool^" (Unit "^var.unit_number^" Lane "^var.lane_number^") is nearly empty - switching to its backup lane"}
    set var.errors = global.AFC_error_count
    T-1
    if global.AFC_error_count != var.errors
        M118 S"AFC: unloading for the spool switch failed - the print stays paused"
        M99
    M98 P"0:/sys/AFC/Macros/tool_map_swap.g" A{var.tool} B{var.backup}
    if global.AFC_error_count != var.errors
        M118 S"AFC: the tool map swap failed - the print stays paused"
        M99
    T{var.tool}
    if global.AFC_error_count != var.errors
        M118 S"AFC: loading the backup lane failed - the print stays paused"
        M99
    M24
    M99

; --- Reason 0: runout ---
M118 S{"AFC: tool "^var.tool^" (Unit "^var.unit_number^" Lane "^var.lane_number^") ran out of filament"}

; --- Without a loaded backup lane the setting decides: unload and ask (default), or just stay paused ---
set var.backup = global.AFC_lane_backup[var.unit_number][var.lane_number]
if var.backup >= 0 && var.backup < #global.Tool_to_AFC
    if global.AFC_lanes[global.Tool_to_AFC[var.backup][0]][global.Tool_to_AFC[var.backup][1]][0]
        set var.has_backup = true
if !var.has_backup && !global.Machine_runout[3]
    M118 S"AFC: no backup lane - the print stays paused and nothing is unloaded (Machine_runout[3] is off)"
    M98 P"0:/sys/AFC/Macros/afc_log.g" S{"Runout on T"^var.tool^" (Unit "^var.unit_number^" Lane "^var.lane_number^"), no backup, left paused"}
    M99

; --- Unload the tail with a normal T-1 (cut, park, retract to the lane's park position) ---
set var.errors = global.AFC_error_count
T-1
if global.AFC_error_count != var.errors
    M118 S"AFC: unloading after the runout failed - the print stays paused"
    M99

; --- The lane is empty now (its tail was pulled back to the park position and has to be removed by hand) ---
set global.AFC_lanes[var.unit_number][var.lane_number][0] = false
set global.AFC_lane_state[var.unit_number][var.lane_number] = 0
set global.AFC_LED_array[var.unit_number][var.lane_number] = 0
M98 P"0:/macros/Spool - Unassign" A{var.unit_number} B{var.lane_number}       ; silent: writes the last length, clears the lane's spool
M98 P"0:/sys/AFC/Macros/leds.g"
M98 P"0:/sys/AFC/Macros/save_status.g"

; --- Infinite spool: the backup lane takes over this tool ---
set var.backup = global.AFC_lane_backup[var.unit_number][var.lane_number]
if var.backup >= 0 && var.backup < #global.Tool_to_AFC
    set var.u = global.Tool_to_AFC[var.backup][0]
    set var.l = global.Tool_to_AFC[var.backup][1]
    if global.AFC_lanes[var.u][var.l][0]
        set var.errors = global.AFC_error_count
        M98 P"0:/sys/AFC/Macros/tool_map_swap.g" A{var.tool} B{var.backup}
        if global.AFC_error_count == var.errors
            M118 S{"AFC: Unit "^var.u^" Lane "^var.l^" takes over tool "^var.tool}
            set var.done = true
    else
        M118 S{"AFC: the backup lane (Unit "^var.u^" Lane "^var.l^") is empty"}

; --- No (usable) backup: ask ---
while !var.done
    M291 P{"Tool "^var.tool^" (Unit "^var.unit_number^" Lane "^var.lane_number^") ran out of filament. The print is paused."} R"Filament runout" K{"Reload this lane", "Use another lane", "Leave it paused"} S4 J2
    if result == -1
        M99
    set var.choice = input
    if var.choice == 2
        M99

    if var.choice == 0                                                        ; Reload this lane
        set var.tries = 0
        while var.tries < 3 && !global.AFC_lanes[var.unit_number][var.lane_number][0]
            M291 P{"Remove the old tail from Unit "^var.unit_number^" Lane "^var.lane_number^", insert the new filament and press OK"} R"Reload lane" S2
            if sensors.gpIn[global.AFC_trigger_input_numbers[var.unit_number][var.lane_number]].value == 1   ; prep switch sees filament
                M98 P"0:/sys/AFC/Macros/triggers.g" A{var.lane_tool}          ; feeds it to the load switch, parks it, marks the lane loaded
            else
                M118 S"AFC: no filament detected at the lane's prep switch"
            set var.tries = var.tries + 1
        if global.AFC_lanes[var.unit_number][var.lane_number][0]
            set var.done = true

    elif var.choice == 1                                                      ; Use another lane (swap the tool map)
        if #global.M291_data[0] != 1
            M291 P"Select the Unit" K{global.M291_data[0]} S4 J2
            if result == -1
                M99
            set var.u = input
        else
            set var.u = 0
        M291 P"Select the lane to continue with" K{global.M291_data[1][var.u]} S4 J2
        if result == -1
            M99
        set var.l = input
        if !global.AFC_lanes[var.u][var.l][0]
            M118 S{"AFC: Unit "^var.u^" Lane "^var.l^" is empty"}
        else
            set var.errors = global.AFC_error_count
            M98 P"0:/sys/AFC/Macros/tool_map_swap.g" A{var.tool} B{global.AFC_lane_to_tool[var.u][var.l]}
            if global.AFC_error_count == var.errors
                set var.done = true

; --- Load the new lane through the normal tool change (tpre/tpost) and resume ---
set var.errors = global.AFC_error_count
T{var.tool}
if global.AFC_error_count != var.errors
    M118 S"AFC: loading the replacement lane failed - the print stays paused"
    M99
M24
