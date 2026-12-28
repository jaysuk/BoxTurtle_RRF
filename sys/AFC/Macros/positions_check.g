; positions_check.g - stop a tool change whose enabled features have no position yet (Klipper verify_macro_positions, K5-03)
; Called at the start of tpre.g and tfree.g. For every enabled feature (Machine_features: 0 brush, 1 cut, 2 kick, 3 park, 4 poop) whose X or Y
; position is still -1 it calls afc_error.g Q1 F1 (pause the print, make the rest of the tool change skip) before anything has moved.
; The caller compares AFC_error_count before and after and ends itself with M99. config_check.g reports the same at boot.

var names = ["brush", "cut", "kick", "park", "poop"]
var xs = [global.Machine_brush[0], global.Machine_cut_location[0], global.Machine_kick[0], global.Machine_park[0], global.Machine_purge_location[0]]
var ys = [global.Machine_brush[1], global.Machine_cut_location[1], global.Machine_kick[1], global.Machine_park[1], global.Machine_purge_location[1]]

while iterations < 5
    if global.Machine_features[iterations]
        if var.xs[iterations] == -1 || var.ys[iterations] == -1
            M98 P"0:/sys/AFC/Macros/afc_error.g" S{"The "^var.names[iterations]^" feature is enabled but its position is not set (-1). Set it or disable the feature"} Q1 F1
            M99
