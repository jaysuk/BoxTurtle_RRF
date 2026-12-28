; buffer_event.g - a TurtleNeck switch changed while a tool of this unit is loaded (called by the generated buffer trigger<N>.g files)
; param.U unit number
; param.E which switch: 0 = advance, 1 = trailing
; Port of Klipper AFC_buffer.advance_callback / trailing_callback (K2-02):
;   * switch pressed: the AFC extruder (lane motor) mix becomes AFC_buffer_factors[u][E] (low 0.9 for advance = feed less, high 1.1 for
;     trailing = feed more). The state is remembered (AFC_buffer_state: 2 = advance switch hit, Klipper "Trailing"; 1 = trailing
;     switch hit, "Advancing"). With the error sensitivity on the factor is boosted (low x0.4 / high x1.5) and the fault watch starts:
;     AFC_buffer_edge_pos = forward extrusion at the press, daemon.g pauses when the extruder runs (11 - sensitivity) * 10 mm further.
;   * switch released: with AFC_buffer_latch the mix stays on the factor (back to the plain factor if it was boosted), the watch stops;
;     without the latch the mix goes back to 1.0 (the behaviour before K2-02).
; Does nothing while the buffer is disabled (Buffer - Disable) or when the current tool draws from another unit.
if !exists(param.U) || !exists(param.E)
    M99

var tool = move.motionSystems[0].currentTool
if var.tool < 0 || var.tool >= #global.AFC_tool_map
    M99
if global.AFC_tool_map[var.tool][0] != param.U
    M99
if !global.AFC_buffer_enabled[param.U]
    M99

var base = global.AFC_buffer_factors[param.U][param.E]
var factor = var.base
var state_on = 1
if param.E == 0
    set var.state_on = 2
var sens = global.AFC_buffer_error_sensitivity[param.U]

if sensors.gpIn[global.AFC_buffer_input_numbers[param.U][param.E]].value == 1
    set global.AFC_buffer_state[param.U] = var.state_on
    if var.sens > 0
        if param.E == 0
            set var.factor = var.base * 0.4
        else
            set var.factor = var.base * 1.5
        set global.AFC_buffer_edge_pos[param.U] = global.AFC_extruded_fwd[var.tool]
else
    set global.AFC_buffer_edge_pos[param.U] = -1.0                              ; the watch stops when the switch is released
    if global.AFC_buffer_latch[param.U]
        if global.AFC_buffer_state[param.U] != var.state_on                      ; the other switch was hit since: nothing to undo
            M99
    else
        set var.factor = 1
        set global.AFC_buffer_state[param.U] = 0

M98 P"0:/sys/AFC/Macros/buffer_mix.g" A{var.tool} B{var.factor}
