; overrides_save.g - write the live-tuned settings to 0:/sys/AFC/Status/overrides.g (K4-06, KD5; Klipper ConfigRewrite / SAVE_* commands)
; AFC.g runs overrides.g AFTER the user files (AFC_user_vars.g, Machine_user_vars.g), so a saved value WINS over what the user files say.
; To go back to the user files delete Status/overrides.g (and reboot). Only the settings the tuning macros can change are written:
;   AFC - Speeds: AFC_load_retract_speed, AFC_long_move_speed          Lane - Adjust Lengths: AFC_hub_retract_distance
;   AFC - Toolhead Distances: Machine_extruder_measurements             AFC - Features: Machine_features, Machine_tip_forming
;   AFC - Tip Forming Settings: Machine_tip_*                           Buffer - Settings: AFC_buffer_*     AFC - Quiet Mode: Machine_quiet
; Each setting is one line (RRF's line limit is 255 characters; values here are short numbers and booleans). While quiet mode
; caps the speeds the normal speeds are written (AFC_quiet_saved), never the capped ones.
var f = "0:/sys/AFC/Status/overrides.g"
var u = 0
var a = 0
echo >{var.f} "; AFC overrides - written by overrides_save.g. They win over the user files. Delete this file to use the user files again."

while var.u < #global.AFC_unit_CAN_ids
    if global.AFC_quiet_active
        echo >>{var.f} "set global.AFC_load_retract_speed["^var.u^"] = ", [global.AFC_quiet_saved[var.u][0], global.AFC_quiet_saved[var.u][1], global.AFC_quiet_saved[var.u][2]]
        echo >>{var.f} "set global.AFC_long_move_speed["^var.u^"] = "^global.AFC_quiet_saved[var.u][3]
    else
        echo >>{var.f} "set global.AFC_load_retract_speed["^var.u^"] = ", global.AFC_load_retract_speed[var.u]
        echo >>{var.f} "set global.AFC_long_move_speed["^var.u^"] = "^global.AFC_long_move_speed[var.u]
    echo >>{var.f} "set global.AFC_hub_retract_distance["^var.u^"] = "^global.AFC_hub_retract_distance[var.u]
    echo >>{var.f} "set global.AFC_buffer_factors["^var.u^"] = ", global.AFC_buffer_factors[var.u]
    echo >>{var.f} "set global.AFC_buffer_latch["^var.u^"] = "^global.AFC_buffer_latch[var.u]
    echo >>{var.f} "set global.AFC_buffer_error_sensitivity["^var.u^"] = "^global.AFC_buffer_error_sensitivity[var.u]
    set var.u = var.u + 1

echo >>{var.f} "set global.Machine_extruder_measurements = ", global.Machine_extruder_measurements
echo >>{var.f} "set global.Machine_features = ", global.Machine_features
echo >>{var.f} "set global.Machine_tip_forming = "^global.Machine_tip_forming
echo >>{var.f} "set global.Machine_tip_ramming_volume = "^global.Machine_tip_ramming_volume
echo >>{var.f} "set global.Machine_tip_toolchange_temp = "^global.Machine_tip_toolchange_temp
echo >>{var.f} "set global.Machine_tip_unloading_speed = ", global.Machine_tip_unloading_speed
echo >>{var.f} "set global.Machine_tip_cooling = ", global.Machine_tip_cooling
echo >>{var.f} "set global.Machine_tip_use_skinnydip = "^global.Machine_tip_use_skinnydip
echo >>{var.f} "set global.Machine_tip_skinnydip = ", global.Machine_tip_skinnydip
echo >>{var.f} "set global.Machine_quiet = ", global.Machine_quiet
M118 S"AFC: settings saved to Status/overrides.g (delete it to use the user files again)"
M98 P"0:/sys/AFC/Macros/afc_log.g" S"Settings saved to Status/overrides.g"
