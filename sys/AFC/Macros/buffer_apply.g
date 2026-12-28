; buffer_apply.g - set the mix of the current tool from the TurtleNeck state (Klipper enable_buffer)
; param.U unit number
; Called by tool_sensors.g B1 (after the switches are bound) and Buffer - Enable. A switch that is pressed right now decides
; (buffer_event.g); otherwise, with the latch, the factor of the last remembered state is used (Klipper: low after "Trailing",
; high after "Advancing"), without it 1.0.
if !exists(param.U)
    M99
var tool = move.motionSystems[0].currentTool
if var.tool < 0 || var.tool >= #global.AFC_tool_map
    M99
if global.AFC_tool_map[var.tool][0] != param.U
    M99

var factor = 1
set global.AFC_buffer_edge_pos[param.U] = -1.0
if sensors.gpIn[global.AFC_buffer_input_numbers[param.U][0]].value == 1
    M98 P"0:/sys/AFC/Macros/buffer_event.g" U{param.U} E0
elif sensors.gpIn[global.AFC_buffer_input_numbers[param.U][1]].value == 1
    M98 P"0:/sys/AFC/Macros/buffer_event.g" U{param.U} E1
else
    if global.AFC_buffer_latch[param.U]
        if global.AFC_buffer_state[param.U] == 2
            set var.factor = global.AFC_buffer_factors[param.U][0]
        elif global.AFC_buffer_state[param.U] == 1
            set var.factor = global.AFC_buffer_factors[param.U][1]
    else
        set global.AFC_buffer_state[param.U] = 0
    M98 P"0:/sys/AFC/Macros/buffer_mix.g" A{var.tool} B{var.factor}
