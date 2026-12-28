; === AFC Tool Pre-Change Macro (tpre.g) - loads the lane of the new tool up to the toolhead ===
; param.A - tool number
; Failures call afc_error.g (pauses a running print instead of aborting it) and set Machine_tpre_failed so tpost skips.

; Machine Feature Numbers (Machine_features)
; 0 = brush, 1 = cut, 2 = kick, 3 = park, 4 = poop, 5 = purge, 6 = start check, 7 = spool tracking, 8 = initial unload
; AFC_features[u] = {use DC motor, unload method (0 hub, 1 lengths), load method (0 turtleneck, 1 lengths, 2 preload switch)}

if !exists(param.A)
    M98 P"0:/sys/AFC/Macros/afc_error.g" S"tpre.g: missing the tool number (A)" Q1
    set global.Machine_tpre_failed = true
    M99

if global.Machine_tpre_failed                                                  ; tfree already failed for this tool change - don't load on top of it
    M99

; --- Bypass mode (K4-02): filament goes straight to the extruder, the AFC does nothing ---
M98 P"0:/sys/AFC/Macros/bypass_check.g"
if global.AFC_bypass_active
    if global.Machine_bypass_pause && job.file.fileName != null
        M98 P"0:/sys/AFC/Macros/afc_error.g" S"Bypass mode is active, so tool changes do not load a lane. Turn it off (AFC - Bypass) or feed the filament by hand, then resume" Q1
        set global.Machine_tpre_failed = true
    M98 P"0:/sys/AFC/Macros/extruder_setup.g" A{param.A} B0                    ; the lane motor stays still (mix ratio 0)
    M99

if global.AFC_gen_seen != global.AFC_gen_version && !global.AFC_gen_warned                ; K6-06: generated files older than the macros
    set global.AFC_gen_warned = true
    M118 S"AFC: the generated system files (tpre/tpost/tfree, triggers) are older than the AFC macros. Run Create System Files -> All"
    M98 P"0:/sys/AFC/Macros/afc_log.g" S"Generated files are out of date (AFC_gen_version)"
set global.AFC_time=state.upTime                                               ; This is to record the time at the start of the tool load process

var tool_number = param.A
var lane_load_retry = 5                                                        ; number of extra attempts to reach the hub switch
var hub_loaded = false

; --- Unit Mapping ---
var unit_number = global.AFC_tool_map[var.tool_number][0]                       ; Get Unit ID
var lane_number = global.AFC_tool_map[var.tool_number][1]                       ; Get Local Lane ID
var lane_tool = global.AFC_lane_to_tool[var.unit_number][var.lane_number]                  ; native tool number of that lane (lane identity for the lane helpers and afc_error)

; --- Enabled features need a position before anything moves (K5-03) ---
var errors = global.AFC_error_count
M98 P"0:/sys/AFC/Macros/positions_check.g"
if global.AFC_error_count != var.errors                                        ; positions_check.g reported it and paused
    M99

; --- User hook (K6-02): 0:/sys/AFC/user/pre_load.g ---
M98 P"0:/sys/AFC/Macros/user_hook.g" H"pre_load" A{var.tool_number} U{var.unit_number} L{var.lane_number}

M98 P"0:/sys/AFC/Macros/home_if_needed.g"                                      ; home the printer (K6-06: Machine_auto_home / Machine_auto_level_macro)
if global.AFC_error_count != var.errors                                        ; home_if_needed.g reported "home first" and paused
    set global.Machine_tpre_failed = true
    M99

M568 P{var.tool_number} A2                                                     ; sets the hotend to active state

; --- The lane must hold filament ---
if !global.AFC_lanes[var.unit_number][var.lane_number][0]
    M98 P"0:/sys/AFC/Macros/afc_error.g" S{"No filament loaded in Unit "^var.unit_number^" Lane "^var.lane_number} T{var.lane_tool} Q1
    set global.Machine_tpre_failed = true
    M99

; --- The load switch must still see the filament (K3-04): the record can be stale if the filament was pulled out meanwhile ---
M950 J{global.AFC_hub_input_numbers[var.unit_number]} C{global.AFC_load_switch[var.unit_number][var.lane_number]}    ; the hub input is borrowed to read the lane's load switch (as startup_check.g does)
G4 P100
var load_present = sensors.gpIn[global.AFC_hub_input_numbers[var.unit_number]].value != 0
M950 J{global.AFC_hub_input_numbers[var.unit_number]} C"nil"
if !var.load_present
    set global.AFC_lanes[var.unit_number][var.lane_number][0] = false
    set global.AFC_LED_array[var.unit_number][var.lane_number] = 0
    M98 P"0:/sys/AFC/Macros/save_status.g"
    M98 P"0:/sys/AFC/Macros/afc_error.g" S{"Unit "^var.unit_number^" Lane "^var.lane_number^" has no filament at the load switch - the lane is marked empty. Insert filament and select the tool again"} T{var.lane_tool} Q1
    set global.AFC_lane_state[var.unit_number][var.lane_number] = 0
    set global.Machine_tpre_failed = true
    M99

; --- The hub must be empty ---
M950 J{global.AFC_hub_input_numbers[var.unit_number]} C{global.AFC_hub_switch[var.unit_number]}   ; sets up the hub switch for this unit
G4 P100
if sensors.gpIn[global.AFC_hub_input_numbers[var.unit_number]].value != 0
    M98 P"0:/sys/AFC/Macros/afc_error.g" S{"Filament is already in the hub of Unit "^var.unit_number^". Clear it (Lane - Unload to Hub) and retry"} T{var.lane_tool} Q1
    set global.Machine_tpre_failed = true
    M99
M950 J{global.AFC_hub_input_numbers[var.unit_number]} C"nil"                   ; turns the hub switch off
set global.AFC_lane_state[var.unit_number][var.lane_number] = 3                                                  ; loading

set global.AFC_auto_switched[var.tool_number] = false                          ; a freshly loaded lane may be switched away from again (K6-04)
M98 P"0:/sys/AFC/Macros/lane_temp.g" A{var.tool_number}                       ; lane / slicer temperature, else the material table (K6-01)
M568 P{var.tool_number} S{global.AFC_temp_target} R{global.AFC_temp_target}    ; Set Active/Standby temps
M116 P{var.tool_number} S{global.Machine_temp_tolerance}

; --- Move the filament from the lane park position into the hub ---
M98 P"0:/sys/AFC/Macros/lane_motion_begin.g" A{var.lane_tool}                ; map + unhide 'f, disarm Longboi triggers
G92 'f{global.AFC_lanes[var.unit_number][var.lane_number][1]}                  ; sets the position of the 'f axis based on stored first length
if global.AFC_dc_load_assist && global.AFC_features[var.unit_number][0]
    M98 P"0:/sys/AFC/Macros/dc_motors.g" A"F" B{var.lane_tool}                 ; DC motor assists the load (stopped at the end, or by afc_error)
M400
set global.AFC_LED_array[var.unit_number][var.lane_number]=7                   ; loading (K4-07 colour table)

M950 J{global.AFC_hub_input_numbers[var.unit_number]} C{global.AFC_hub_switch[var.unit_number]}   ; sets up the hub switch for this unit
G91                                                                            ; set relative positioning
G1 'f{global.AFC_hub_load_distance[var.unit_number][0]} F{global.AFC_load_retract_speed[var.unit_number][0]*60}   ; initial load towards the hub switch
M400
set var.hub_loaded = sensors.gpIn[global.AFC_hub_input_numbers[var.unit_number]].value == 1
while iterations < var.lane_load_retry && !var.hub_loaded                      ; attempts the load a few more times
    G1 'f{global.AFC_hub_load_distance[var.unit_number][1]} F{global.AFC_load_retract_speed[var.unit_number][0]*60}
    M400
    set var.hub_loaded = sensors.gpIn[global.AFC_hub_input_numbers[var.unit_number]].value == 1
G90                                                                            ; Set absolute positioning
M950 J{global.AFC_hub_input_numbers[var.unit_number]} C"nil"                   ; Disable hub switch
if !var.hub_loaded
    M98 P"0:/sys/AFC/Macros/afc_error.g" S{"Filament has not made it into the hub of Unit "^var.unit_number^" Lane "^var.lane_number} T{var.lane_tool} Q1
    set global.Machine_tpre_failed = true
    M99
M98 P"0:/sys/AFC/Macros/debug.g" A"T Pre: Filament loaded into hub"           ; debug output if enabled

; --- Load from the hub to the toolhead ---
var custom_load = "0:/sys/AFC/user/load_" ^ var.unit_number ^ "_" ^ var.lane_number ^ ".g"                   ; K6-02: the user's own hub -> toolhead load for this lane
if fileexists(var.custom_load)
    ; 'f is mapped to the lane at the hub; the file must bring the filament to the toolhead exactly like the AFC methods, call
    ; extruder_setup.g A<tool> B1 at the end, and set Machine_tpre_failed (after afc_error.g) when it fails
    M98 P{var.custom_load} A{var.tool_number} U{var.unit_number} L{var.lane_number}
elif global.AFC_features[var.unit_number][2] == 0                              ; Load Method 0: turtleneck
    M98 P"0:/sys/AFC/Macros/load_with_turtleneck.g" A{var.tool_number}
elif global.AFC_features[var.unit_number][2] == 1                              ; Load Method 1: lengths
    M98 P"0:/sys/AFC/Macros/load_with_length.g" A{var.tool_number}
elif global.AFC_features[var.unit_number][2] == 2                              ; Load Method 2: preload (extruder input) switch
    M98 P"0:/sys/AFC/Macros/load_with_preload.g" A{var.tool_number}
else
    M98 P"0:/sys/AFC/Macros/afc_error.g" S{"Invalid load method "^global.AFC_features[var.unit_number][2]^" for Unit "^var.unit_number} T{var.lane_tool} Q1
    set global.Machine_tpre_failed = true
    M99
M400
if global.Machine_tpre_failed                                                  ; the load macro failed and has already cleaned up
    M99

; --- Toolhead sensor before the gears (K2-01): load method 2 homed to it, methods 0 / 1 must have brought the filament to it ---
if global.AFC_features[var.unit_number][2] != 2 && global.Machine_extruder_switches[0] != "nil" && sensors.gpIn[global.AFC_toolhead_input_numbers[0]] != null
    if sensors.gpIn[global.AFC_toolhead_input_numbers[0]].value == 0
        M98 P"0:/sys/AFC/Macros/afc_error.g" S{"The filament did not reach the toolhead sensor (Unit "^var.unit_number^" Lane "^var.lane_number^"). Check the lane lengths and the sensor"} T{var.lane_tool} Q1
        set global.Machine_tpre_failed = true
        M99

if global.AFC_dc_load_assist && global.AFC_features[var.unit_number][0]
    M98 P"0:/sys/AFC/Macros/dc_motors.g" A"O" B{var.lane_tool}
M98 P"0:/sys/AFC/Macros/lane_motion_end.g" A{var.lane_tool}                  ; free endstops, hide 'f, re-arm triggers
