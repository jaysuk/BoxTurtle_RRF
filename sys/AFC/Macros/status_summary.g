; status_summary.g - one short text with the state of every lane, for DWC (K8-01, Klipper afc/status)
; Result in global.AFC_status (under 255 characters), e.g. "T2 | U0 .LT. | U1 L.L!". Per unit one letter per lane from AFC_lane_state:
; . empty, L loaded (parked), T tooled, > loading, < unloading, E ejecting, M measuring, ! error. Called by save_status.g, so it follows every change.
; Show it with: echo global.AFC_status  (or a DWC dashboard / BtnCmd label that reads the global).
var letters = [".", "L", "T", ">", "<", "E", "M", "!"]
var u = 0
var l = 0
var s = ""

if global.AFC_loaded_tool >= 0
    set var.s = "T" ^ global.AFC_loaded_tool
else
    set var.s = "no tool"
if global.AFC_bypass
    set var.s = var.s ^ " (bypass)"
while var.u < #global.AFC_unit_CAN_ids
    set var.s = var.s ^ " | U" ^ var.u ^ " "
    set var.l = 0
    while var.l < global.AFC_unit_total_lanes[var.u]
        set var.s = var.s ^ var.letters[global.AFC_lane_state[var.u][var.l]]
        set var.l = var.l + 1
    set var.u = var.u + 1
set global.AFC_status = var.s
