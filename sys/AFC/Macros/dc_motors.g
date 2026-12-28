; This is for controlling the DC motors
; param.A can be either F = forwards, R = reserve and O = off
; param.B this is the tool number (the lane's native tool)
; param.C 1 with A"O": brake first (K3-03): sleep, in1 and in2 all high for AFC_espooler[u][7] seconds, then off. Only when that time is > 0.
; With the espooler assist enabled (AFC_espooler[u][0]) a rewind uses the duty calculated from the spool (espooler_calc.g, Klipper
; calculate_pwm_value) instead of AFC_dc_speed.

var tool_number = param.B                                              ; Assign parameter to local variable for cleaner syntax
var unit_number = global.Tool_to_AFC[var.tool_number][0]
var lane_number = global.Tool_to_AFC[var.tool_number][1]

var duty = global.AFC_dc_speed                                         ; duty cycle 0..1 of the logic pin that is driven
if param.A = "R" && global.AFC_espooler[var.unit_number][0]
    M98 P"0:/sys/AFC/Macros/espooler_calc.g" U{var.unit_number} L{var.lane_number} K2 D{global.AFC_load_retract_speed[var.unit_number][1]}
    if global.AFC_espooler_value > 0
        set var.duty = global.AFC_espooler_value

var SLP_pin=global.AFC_SLP_pins[var.unit_number][var.lane_number]  ; Get the Sleep/Enable pin for this specific lane
var DC1_pin=global.AFC_DC_pins[var.unit_number][var.lane_number][0]  ; Get the first logic pin for the motor driver
var DC2_pin=global.AFC_DC_pins[var.unit_number][var.lane_number][1]  ; Get the second logic pin for the motor driver

if param.A = "F" || param.A = "R" || param.A = "O" ; Configure the pins first (also for Off, so M42 never hits an unassigned pin)
    M950 P{global.AFC_dcm_out_no[0]} C{var.SLP_pin} ; Configure Sleep/Enable pin to the logical P number defined in globals
    if var.duty < 1
        ; Below full speed the two logic pins are PWM outputs; the one that is driven high carries the duty cycle
        M950 P{global.AFC_dcm_out_no[1]} C{var.DC1_pin} Q{global.AFC_dc_freq}
        M950 P{global.AFC_dcm_out_no[2]} C{var.DC2_pin} Q{global.AFC_dc_freq}
    else
        M950 P{global.AFC_dcm_out_no[1]} C{var.DC1_pin} ; Configure Logic Pin 1 to the logical P number defined in globals
        M950 P{global.AFC_dcm_out_no[2]} C{var.DC2_pin} ; Configure Logic Pin 2 to the logical P number defined in globals

if param.A = "F" || param.A = "R"
    set global.AFC_dc_started[var.unit_number][var.lane_number] = state.upTime + 1                  ; statistics (K4-04): start of this run (+1 so 0 means "not running")
elif param.A = "O" && global.AFC_dc_started[var.unit_number][var.lane_number] > 0
    set global.AFC_dc_runtime[var.unit_number][var.lane_number] = global.AFC_dc_runtime[var.unit_number][var.lane_number] + max(state.upTime + 1 - global.AFC_dc_started[var.unit_number][var.lane_number], 0)
    set global.AFC_dc_started[var.unit_number][var.lane_number] = 0

if param.A = "F"                                    ; Logic for Forward motion
    M42 P{global.AFC_dcm_out_no[0]} S1              ; Set Sleep/Enable Pin HIGH (Enable Driver) using dynamic P index
    M42 P{global.AFC_dcm_out_no[1]} S0              ; Set Logic Pin 1 LOW using dynamic P index
    M42 P{global.AFC_dcm_out_no[2]} S{var.duty} ; Set Logic Pin 2 HIGH (duty cycle = AFC_dc_speed) using dynamic P index (Polarity for Forward)

if param.A = "R"                                    ; Logic for Reverse motion
    M42 P{global.AFC_dcm_out_no[0]} S1              ; Set Sleep/Enable Pin HIGH (Enable Driver) using dynamic P index
    M42 P{global.AFC_dcm_out_no[1]} S{var.duty} ; Set Logic Pin 1 HIGH (duty cycle = AFC_dc_speed) using dynamic P index
    M42 P{global.AFC_dcm_out_no[2]} S0              ; Set Logic Pin 2 LOW using dynamic P index (Polarity for Reverse)

if param.A = "O"                                    ; Logic for Off/Stop
    if exists(param.C) && param.C == 1 && global.AFC_espooler[var.unit_number][7] > 0
        M42 P{global.AFC_dcm_out_no[0]} S1          ; Brake (K3-03): all three pins high, like Klipper break_espooler (not checked against the AFC-Lite driver data sheet)
        M42 P{global.AFC_dcm_out_no[1]} S1
        M42 P{global.AFC_dcm_out_no[2]} S1
        G4 P{global.AFC_espooler[var.unit_number][7] * 1000}
    M42 P{global.AFC_dcm_out_no[0]} S0              ; Set Sleep/Enable Pin LOW (Disable Driver) using dynamic P index
    M42 P{global.AFC_dcm_out_no[1]} S0              ; Set Logic Pin 1 LOW using dynamic P index
    M42 P{global.AFC_dcm_out_no[2]} S0              ; Set Logic Pin 2 LOW using dynamic P index
    M950 P{global.AFC_dcm_out_no[0]} C"nil"         ; Free the logical pin used for Sleep/Enable
    M950 P{global.AFC_dcm_out_no[1]} C"nil"         ; Free the logical pin used for DC1
    M950 P{global.AFC_dcm_out_no[2]} C"nil"         ; Free the logical pin used for DC2