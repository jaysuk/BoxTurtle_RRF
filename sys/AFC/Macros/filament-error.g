; === Filament error (filament-error.g) ===
; Run by the generated 0:/sys/filament-error.g (Create System Files -> Filament Errors) when the filament monitor of the
; AFC extruder fires: the lane's LOAD switch opened during a print, i.e. the filament ran out (Machine_runout[0]).
; RRF does NOT pause when 0:/sys/filament-error.g exists, so this macro pauses first, then hands the paused print to
; runout.g (reason 0), which unloads the tail and swaps to the backup lane or asks. It runs on an asynchronous channel,
; so a failed step never cancels the print.
;
; param.D extruder number, param.B board (from RRF; only D is used). RRF also passes P (status) and S (text) to the event file;
; P cannot be forwarded through M98 (it is the macro file name)

var tool = move.motionSystems[0].currentTool

; --- Only act on a running print and on an AFC extruder ---
if job.file.fileName == null
    M118 S"AFC: filament error reported while no print is running - ignored"
    M99
if var.tool < 0 || var.tool >= #global.AFC_tool_map
    M25                                                                       ; RRF would have paused; keep that for tools we don't manage
    M99
if !exists(param.D) || param.D != tools[var.tool].extruders[#tools[var.tool].extruders - 1]
    M25
    M99

; --- Pause (from this channel RRF turns it into a deferred M226 if a macro is running) and wait for it ---
M25
while iterations < 120 && state.status != "paused"
    G4 S1
if state.status != "paused"
    M118 S"AFC: the print did not pause - the runout was not handled"
    M99

M98 P"0:/sys/AFC/Macros/runout.g" A{var.tool} R0
