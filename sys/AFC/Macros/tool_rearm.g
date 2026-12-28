; tool_rearm.g - arm the in-print state of a tool that was selected WITHOUT tpre/tpost (B60, B61)
; param.A tool number (required)
; Used where RRF does not run the tool change files because the tool is already selected: the boot check ("Keep it loaded"),
; start_print.g (the first tool of a print is still selected from before) and Lane - Set Loaded In Toolhead.
; Arms what tpost arms after a load: the in-print sensors (tool_sensors.g B1) and the spool tracking baseline. The baseline is
; the current E position (no G92: a paused print keeps its E position); start_print.g zeroes E before calling this.
if !exists(param.A)
    M118 S"tool_rearm.g needs A (tool)"
    M99

var unit_number = global.AFC_tool_map[param.A][0]
var lane_number = global.AFC_tool_map[param.A][1]

M98 P"0:/sys/AFC/Macros/tool_sensors.g" A{param.A} B1                                                                  ; buffer J inputs + triggers, fault trigger, runout monitor
set global.AFC_buffer_fault_armed[var.unit_number] = true
set global.AFC_lane_state[var.unit_number][var.lane_number] = 2                                                                                  ; tooled
var ext_index = tools[param.A].filamentExtruder
if var.ext_index != -1
    set global.AFC_extruded_mark[param.A] = move.extruders[var.ext_index].position                                      ; the forward odometer (daemon.g) counts from here
if global.Machine_features[7] == 1
    if var.ext_index != -1
        set global.spool_extrusion_baseline[param.A] = move.extruders[var.ext_index].position                          ; count from here
        set global.spool_unsaved_extrusion[param.A] = 0.0
    set global.spool_tracking[var.unit_number][var.lane_number][1] = true
