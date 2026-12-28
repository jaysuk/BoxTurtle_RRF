; tool_sensors.g - arm (B1) or disarm (B0) the in-print sensors of a loaded tool
; param.A tool number (required)
; param.B 1 = arm, 0 = disarm, 2 = disarm only the break monitors (daemon.g, when the job has ended)
; Arm: binds the unit's TurtleNeck switches as the buffer J inputs, both-edge M581 R1 triggers (only fire while printing),
; the buffer fault trigger (both switches active), the runout monitor (M591) on the tool's AFC extruder with the lane
; load switch (Machine_runout[0]) and, while a job runs, the hub / toolhead break monitors (K1-02, Machine_runout[1], [2]):
; the hub switch is bound as J AFC_hub_input_numbers[u] and two M581.1 expression triggers AFC_monitor_triggers[u][1], [2]
; record a runout request (generated trigger files) when the hub is empty while the lane's prep switch still sees filament,
; or the toolhead sensor is empty while the hub sees filament. Disarm frees all of it. Used by tpost (arm), tfree (disarm) and
; the recovery macros Lane - Set Loaded In Toolhead / Lane - Clear Toolhead, so every path binds and frees the same pins.
; The break monitors hold the hub J, so they only exist while a job runs: macros that borrow the hub J while idle never meet them.
if !exists(param.A) || !exists(param.B)
    M118 S"tool_sensors.g needs A (tool) and B (1 arm / 0 disarm)"
    M99

var unit_number = global.AFC_tool_map[param.A][0]
var lane_number = global.AFC_tool_map[param.A][1]
var afc_ext = tools[param.A].extruders[#tools[param.A].extruders - 1]                                                      ; The AFC extruder is the last drive of the tool

if param.B == 2
    M98 P"0:/sys/AFC/Macros/tool_sensors_break.g" A{param.A} B0                                                             ; break monitors only
    M99

if param.B == 1
    ; Map Buffer Switches (TN - Tool Notch / Tension)
    M950 J{global.AFC_buffer_input_numbers[var.unit_number][0]} C{global.AFC_TN_switches[var.unit_number][0]}              ; Map Advance switch pin.
    M950 J{global.AFC_buffer_input_numbers[var.unit_number][1]} C{global.AFC_TN_switches[var.unit_number][1]}              ; Map Trail switch pin.

    ; Configure Triggers for Buffer Switches
    M581 P{global.AFC_buffer_input_numbers[var.unit_number][0]} R1 T{global.AFC_buffer_trigger_numbers[var.unit_number][0]} S1   ; Trigger on both edges (R1; S1 rising + S0 falling) for Advance switch.
    M581 P{global.AFC_buffer_input_numbers[var.unit_number][0]} R1 T{global.AFC_buffer_trigger_numbers[var.unit_number][0]} S0
    M581 P{global.AFC_buffer_input_numbers[var.unit_number][1]} R1 T{global.AFC_buffer_trigger_numbers[var.unit_number][1]} S1   ; Trigger on both edges (R1; S1 rising + S0 falling) for Trail switch.
    M581 P{global.AFC_buffer_input_numbers[var.unit_number][1]} R1 T{global.AFC_buffer_trigger_numbers[var.unit_number][1]} S0

    ; Buffer fault trigger (3.7 M581.1): both buffer switches active at the same time means a jam or a wiring fault
    M581.1 T{global.AFC_buffer_fault_triggers[var.unit_number]} P{"sensors.gpIn["^global.AFC_buffer_input_numbers[var.unit_number][0]^"].value == 1 && sensors.gpIn["^global.AFC_buffer_input_numbers[var.unit_number][1]^"].value == 1"} R1

    ; Enable Filament Monitor on this tool's AFC extruder, using the lane's load switch (re-created here because M584 E remaps the driver)
    if global.Machine_runout[0]
        M591 P1 D{var.afc_ext} C{global.AFC_load_switch[var.unit_number][var.lane_number]} S1
    M400

    ; Hub / toolhead break monitors (only while a job runs; they bind the hub J, see the header)
    if job.file.fileName != null
        M98 P"0:/sys/AFC/Macros/tool_sensors_break.g" A{param.A} B1

    ; Buffer behaviour (K2-02): mix factor from the switch / remembered state. The fault watch (clog / not feeding) stays off until
    ; the end of tpost (or tool_rearm.g), so purging does not trip it.
    set global.AFC_buffer_enabled[var.unit_number] = true
    set global.AFC_buffer_fault_armed[var.unit_number] = false
    M98 P"0:/sys/AFC/Macros/buffer_apply.g" U{var.unit_number}
else
    set global.AFC_buffer_enabled[var.unit_number] = false                                                                  ; Klipper disable_buffer: no events, no fault watch
    set global.AFC_buffer_fault_armed[var.unit_number] = false
    set global.AFC_buffer_edge_pos[var.unit_number] = -1.0
    M98 P"0:/sys/AFC/Macros/tool_sensors_break.g" A{param.A} B0                                                             ; delete the break triggers and free the hub J before anything unmaps their inputs
    M581.1 T{global.AFC_buffer_fault_triggers[var.unit_number]} P-1                                                        ; Delete the buffer fault trigger first (its expression reads the inputs we unmap below)
    M581 P{global.AFC_buffer_input_numbers[var.unit_number][0]} R-1 T{global.AFC_buffer_trigger_numbers[var.unit_number][0]} ; Disable 'Advance' buffer trigger for this unit
    M581 P{global.AFC_buffer_input_numbers[var.unit_number][1]} R-1 T{global.AFC_buffer_trigger_numbers[var.unit_number][1]} ; Disable 'Trail' buffer trigger for this unit
    M400
    M950 J{global.AFC_buffer_input_numbers[var.unit_number][0]} C"nil"                                                     ; Unmap 'Advance' buffer pin
    M950 J{global.AFC_buffer_input_numbers[var.unit_number][1]} C"nil"                                                     ; Unmap 'Trail' buffer pin
    M591 D{var.afc_ext} P0                                                                                                 ; Disable the filament monitor on this tool's AFC extruder