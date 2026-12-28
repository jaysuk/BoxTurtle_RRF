; map_reset.g - back to the factory lane assignment (Klipper RESET_AFC_MAPPING RUNOUT=yes, K6-03)
; Every RRF tool draws from its own lane again (AFC_tool_map = Tool_to_AFC) and the runout backup lanes are cleared
; (AFC_lane_backup = -1). Refused (nothing changed) while a tool is loaded: the map must match the lane that is in the toolhead.
; Called by stop.g when Machine_reset_map_on_end is set, after the tool was unloaded.
if move.motionSystems[0].currentTool != -1 || global.AFC_loaded_tool != -1
    M99

var u = 0
while iterations < #global.AFC_tool_map
    set global.AFC_tool_map[iterations] = global.Tool_to_AFC[iterations]
while var.u < #global.AFC_unit_CAN_ids
    set global.AFC_lane_backup[var.u] = vector(global.AFC_unit_total_lanes[var.u], -1)
    set var.u = var.u + 1
M98 P"0:/sys/AFC/Macros/save_status.g"
M98 P"0:/sys/AFC/Macros/afc_log.g" S"Tool map and backup lanes reset"
