; tool_sensors_break.g - arm (B1) or disarm (B0) the hub / toolhead break monitors of a loaded tool (K1-02)
; param.A tool number (required, resolved through AFC_tool_map)
; param.B 1 = arm, 0 = disarm
; Called by tool_sensors.g only (tpost, tool_rearm.g, tfree, Lane - Clear Toolhead, daemon.g when the job has ended).
; Arm: binds the unit's hub switch as J AFC_hub_input_numbers[u] and creates the M581.1 expression triggers
;   AFC_monitor_triggers[u][1] (hub break:      hub empty while the lane's prep switch still sees filament)  - Machine_runout[1]
;   AFC_monitor_triggers[u][2] (toolhead break: toolhead sensor empty while the hub sees filament)           - Machine_runout[2]
; The toolhead monitor watches the sensor before the gears (Machine_extruder_switches[0], J AFC_toolhead_input_numbers[0], bound only with initial
; unload 1) or, if that one is not bound, the sensor after the gears ([1], J AFC_toolhead_input_numbers[1]).
; Both are R1 triggers (only while printing); the generated trigger files record AFC_runout_request and pause the print.
; Disarm deletes both triggers first (their expressions read the inputs) and then frees the hub J, which tfree needs as an 'f endstop.
if !exists(param.A) || !exists(param.B)
    M118 S"tool_sensors_break.g needs A (tool) and B (1 arm / 0 disarm)"
    M99

var unit_number = global.AFC_tool_map[param.A][0]
var lane_number = global.AFC_tool_map[param.A][1]
var hub_j = global.AFC_hub_input_numbers[var.unit_number]
var prep_j = global.AFC_trigger_input_numbers[var.unit_number][var.lane_number]
var toolhead_ok = false
var toolhead_j = global.AFC_toolhead_input_numbers[0]                                                                      ; sensor before the gears, else the one after (K2-01)

if param.B == 1
    if global.Machine_runout[2]
        if global.Machine_features[8] == 1 && global.Machine_extruder_switches[0] != "nil" && sensors.gpIn[global.AFC_toolhead_input_numbers[0]] != null
            set var.toolhead_ok = true
        elif global.Machine_extruder_switches[1] != "nil" && sensors.gpIn[global.AFC_toolhead_input_numbers[1]] != null
            set var.toolhead_ok = true
            set var.toolhead_j = global.AFC_toolhead_input_numbers[1]
    if global.Machine_runout[1] || var.toolhead_ok
        M950 J{var.hub_j} C{global.AFC_hub_switch[var.unit_number]}
        G4 P100                                                                                                            ; let the input settle before the triggers read it
        if global.Machine_runout[1]
            M581.1 T{global.AFC_monitor_triggers[var.unit_number][1]} P{"sensors.gpIn["^var.hub_j^"].value == 0 && sensors.gpIn["^var.prep_j^"].value == 1"} R1
        if var.toolhead_ok
            M581.1 T{global.AFC_monitor_triggers[var.unit_number][2]} P{"sensors.gpIn["^var.toolhead_j^"].value == 0 && sensors.gpIn["^var.hub_j^"].value == 1"} R1
        set global.AFC_break_armed = param.A
else
    M581.1 T{global.AFC_monitor_triggers[var.unit_number][1]} P-1
    M581.1 T{global.AFC_monitor_triggers[var.unit_number][2]} P-1
    M950 J{var.hub_j} C"nil"
    set global.AFC_break_armed = -1
