; === tip_form.g - form a filament tip before unloading (printers without a cutter) ===
; Called by tfree.g when Machine_tip_forming is on and the cut feature is off, and by Test - Tip Forming. Port of the Klipper
; AFC_form_tip.tip_form (Prusa style). Uses the Machine_tip_* settings:
;   Machine_tip_ramming_volume   mm^3 pressed into the tip first (0 = no ramming)
;   Machine_tip_toolchange_temp  temperature during the cooling moves (0 = unchanged); the previous temperature is restored at the end
;   Machine_tip_unloading_speed  {first 15 mm out of the melt zone, the rest through the cooling tube (scaled 100/50/30 %...)} mm/s
;   Machine_tip_cooling          {start of the cooling tube (mm), length of the move (mm), first speed, fast speed (mm/s), back-and-forth moves}
;   Machine_tip_use_skinnydip / Machine_tip_skinnydip  {distance, insertion speed, extraction speed (mm/s), pause in melt zone (s), pause in cooling zone (s)}
; Steps (Klipper order): 1 ramming (push only, 14 moves of rising speed), 2 separation (-15 mm, then 70/20/10 % of the rest of
; the cooling tube length), 3 lower the temperature (wait unless a skinny dip follows), 4 cooling moves (speed ramps linearly
; from the first to the fast speed), 5 skinny dip, 6 restore the temperature.
; Sets global.AFC_tip_retracted = the net distance (mm) the filament was pulled back from where it was before the ramming,
; so tfree retracts only the rest.
; param.A tool number (the tool whose heater is lowered)

set global.AFC_tip_retracted = 0
if !exists(param.A)
    M99

var user_macro = "0:/sys/AFC/user/tip_form.g"
if fileexists(var.user_macro)                                   ; K6-02: the user's own macro replaces this one (it must set global.AFC_tip_retracted)
    M98 P{var.user_macro} A{param.A}
    M99

; Ramming table of the Prusa MMU tip: extrusion (mm at ramming_volume 23 mm^3) and feed rate (mm/min)
var ram_mm = [0.5784, 0.5834, 0.5918, 0.6169, 0.3393, 0.3363, 0.7577, 0.8382, 0.7776, 0.1293, 0.9673, 1.0176, 0.5956, 1.0662]
var ram_speed = [299, 302, 306, 319, 350, 350, 392, 434, 469, 469, 501, 527, 544, 552]
var ratio = global.Machine_tip_ramming_volume / 23
var ram_len = 0
var rest = global.Machine_tip_cooling[0] + global.Machine_tip_cooling[1] - 15                         ; retraction after the first 15 mm
var speed = 0
var speed_inc = 0
var moves = global.Machine_tip_cooling[4]
var old_active = tools[param.A].active[0]                                                           ; temperatures to restore
var old_standby = tools[param.A].standby[0]

M83                                                                       ; relative extrusion

; --- 1. Ramming: press the filament into the tip before anything cools (push only) ---
if var.ratio > 0
    while iterations < #var.ram_mm
        G1 E{var.ram_mm[iterations] * var.ratio} F{var.ram_speed[iterations]}
        set var.ram_len = var.ram_len + var.ram_mm[iterations] * var.ratio
    M400

; --- 2. Retraction and nozzle separation ---
G1 E-15 F{global.Machine_tip_unloading_speed[0] * 60}
if var.rest > 0
    G1 E{-0.7 * var.rest} F{global.Machine_tip_unloading_speed[1] * 60}
    G1 E{-0.2 * var.rest} F{global.Machine_tip_unloading_speed[1] * 30}
    G1 E{-0.1 * var.rest} F{global.Machine_tip_unloading_speed[1] * 18}
M400
set global.AFC_tip_retracted = max(15 + max(var.rest, 0) - var.ram_len, 0)

; --- 3. Lower the temperature for the cooling moves (a skinny dip follows without waiting) ---
if global.Machine_tip_toolchange_temp > 0
    M568 P{param.A} S{global.Machine_tip_toolchange_temp} R{global.Machine_tip_toolchange_temp}
    if !global.Machine_tip_use_skinnydip
        M116 P{param.A}

; --- 4. Cooling moves: back and forth in the cooling tube, the speed rises linearly from the first to the fast speed ---
if var.moves > 0
    set var.speed_inc = (global.Machine_tip_cooling[3] - global.Machine_tip_cooling[2]) / (2 * var.moves - 1)
    while iterations < var.moves
        set var.speed = global.Machine_tip_cooling[2] + var.speed_inc * iterations * 2
        G1 E{global.Machine_tip_cooling[1]} F{var.speed * 60}
        G1 E{-global.Machine_tip_cooling[1]} F{(var.speed + var.speed_inc) * 60}
    M400

; --- 5. Skinny dip: briefly re-insert to burn off hairs on stringy materials ---
if global.Machine_tip_use_skinnydip
    G1 E{global.Machine_tip_skinnydip[0]} F{global.Machine_tip_skinnydip[1] * 60}
    G4 S{global.Machine_tip_skinnydip[3]}
    G1 E{-global.Machine_tip_skinnydip[0]} F{global.Machine_tip_skinnydip[2] * 60}
    G4 S{global.Machine_tip_skinnydip[4]}
    M400

; --- 6. Back to the previous temperature (no wait: tfree heats on its own terms) ---
if global.Machine_tip_toolchange_temp > 0
    M568 P{param.A} S{var.old_active} R{var.old_standby}
