; lane_removed.g - the filament of an idle, parked lane was pulled out by hand (Klipper handle_prep_runout, not printing -> set_unloaded)
; param.A native tool number of the lane (required)
; Called by the generated lane trigger<N>.g on the falling edge of the lane's prep switch, only for a lane that is recorded as loaded and
; parked (AFC_lane_state 1). The lane triggers are R2, so this never runs during a print. After a short debounce the prep switch is
; read again; if the filament is really gone the lane is marked empty (record, LED, spool unassigned, status saved).
if !exists(param.A)
    M99

var unit_number = global.Tool_to_AFC[param.A][0]
var lane_number = global.Tool_to_AFC[param.A][1]

G4 P500                                                                                      ; debounce: the filament may only have wiggled
if sensors.gpIn[global.AFC_trigger_input_numbers[var.unit_number][var.lane_number]] == null
    M99                                                                                      ; Longboi: the input is unbound while a lane moves
if sensors.gpIn[global.AFC_trigger_input_numbers[var.unit_number][var.lane_number]].value != 0
    M99
if !global.AFC_lanes[var.unit_number][var.lane_number][0] || global.AFC_lane_state[var.unit_number][var.lane_number] != 1
    M99                                                                                      ; empty already, or the lane is busy / tooled / in error

set global.AFC_lanes[var.unit_number][var.lane_number][0] = false
set global.AFC_lane_state[var.unit_number][var.lane_number] = 0
set global.AFC_LED_array[var.unit_number][var.lane_number] = 0
if global.AFC_remember_spool[var.unit_number]
    if global.spool_active_data[var.unit_number][var.lane_number][0] != -1
        M98 P"0:/sys/AFC/Macros/spool_write.g" U{var.unit_number} L{var.lane_number}              ; remember_spool (K6-05): keep the assignment and colour, only save the length
else
    set global.AFC_lanes[var.unit_number][var.lane_number][4][0] = "None"
    set global.AFC_lane_hex[var.unit_number][var.lane_number] = ""
    M98 P"0:/macros/Spool - Unassign" A{var.unit_number} B{var.lane_number}                      ; silent: writes the last length, clears the lane's spool
M98 P"0:/sys/AFC/Macros/leds.g"
M98 P"0:/sys/AFC/Macros/save_status.g"
M98 P"0:/sys/AFC/Macros/afc_log.g" S{"Unit " ^ var.unit_number ^ " Lane " ^ var.lane_number ^ ": filament removed by hand, lane marked empty"}
M118 S{"AFC: Unit " ^ var.unit_number ^ " Lane " ^ var.lane_number ^ " - the filament was removed, the lane is marked empty"}
