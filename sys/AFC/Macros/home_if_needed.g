; home_if_needed.g - make sure X, Y and Z are homed before a tool-change move (K6-06, Klipper auto_home / auto_level_macro)
; Homed: nothing. Not homed: with Machine_auto_home (default) G28 and then, if set, the macro Machine_auto_level_macro (e.g. a bed
; levelling or mesh load); without it afc_error.g Q1 F1 ("home first") and the caller ends with M99 after comparing AFC_error_count.
if move.axes[global.Machine_axis_number[0]].homed && move.axes[global.Machine_axis_number[1]].homed && move.axes[global.Machine_axis_number[2]].homed
    M99

if global.Machine_auto_home
    G28
    M400
    if global.Machine_auto_level_macro != ""
        M98 P{global.Machine_auto_level_macro}
else
    M98 P"0:/sys/AFC/Macros/afc_error.g" S"The printer is not homed and Machine_auto_home is off. Home it (G28), then continue" Q1 F1
