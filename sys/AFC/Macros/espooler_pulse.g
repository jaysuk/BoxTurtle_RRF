; espooler_pulse.g - one forward pulse of a lane's DC motor at full duty (print assist, K3-03)
; param.B native tool of the lane, param.S seconds the motor runs (kick start + cruise time)
; Runs the DC motor forward through dc_motors.g (which binds and frees the shared outputs AFC_dcm_out_no), waits, stops it with the
; optional brake. daemon.g only calls it for a tooled lane (AFC_lane_state 2), so no tool change is using the outputs.
if !exists(param.B) || !exists(param.S)
    M99

var old_speed = global.AFC_dc_speed
set global.AFC_dc_speed = 1
M98 P"0:/sys/AFC/Macros/dc_motors.g" A"F" B{param.B}
G4 P{param.S * 1000}
M98 P"0:/sys/AFC/Macros/dc_motors.g" A"O" B{param.B} C1
set global.AFC_dc_speed = var.old_speed
