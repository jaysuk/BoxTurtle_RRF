; bypass_check.g - is bypass mode active? (K4-02, Klipper get_bypass_state / virtual_bypass)
; Result in global.AFC_bypass_active: the manual switch (AFC - Bypass, AFC_bypass) or, with Machine_bypass_switch set, the bypass sensor
; (input AFC_bypass_input, bound at boot) seeing filament. Called at the start of tpre, tpost and tfree.
set global.AFC_bypass_active = global.AFC_bypass || (global.Machine_bypass_switch != "nil" && sensors.gpIn[global.AFC_bypass_input] != null && sensors.gpIn[global.AFC_bypass_input].value == 1)
