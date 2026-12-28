; ==========================================================================================
; AFC Daemon (daemon.g)
; RRF restarts daemon.g 10 s after it ends; this file never ends. It loops once per second (tick) so the 1 s jobs below
; (Klipper timers: runout dispatch, buffer fault, espooler assist) have a usable resolution, and runs the old 10 s jobs
; (boot check, spool tracking, low-spool value) on every 10th tick. G4 in the daemon channel does not wait for motion.
; The file stays open while it runs: after changing it, reboot (or M999) so the new version is read.
; ==========================================================================================

var tick = 0

while true

    ; --- 1 s: forward extrusion odometer of the active AFC tool ---
    ; AFC_extruded_fwd[t] only grows. Same high-water-mark rule as the spool tracking (B13): a retraction followed by its
    ; un-retract is not counted, a jump of more than 50 mm backwards (G92 E0) restarts the mark without counting. tpost and
    ; tool_rearm.g restart the mark at the new E origin. "mm extruded since X" checks (buffer fault, espooler assist, ...)
    ; compare this value with a snapshot taken at X.
    if exists(global.AFC_extruded_fwd) && move.motionSystems[0].currentTool >= 0 && move.motionSystems[0].currentTool < #global.AFC_tool_map
        var odo_ext = tools[move.motionSystems[0].currentTool].filamentExtruder
        if var.odo_ext != -1
            var odo_pos = move.extruders[var.odo_ext].position
            var odo_mark = global.AFC_extruded_mark[move.motionSystems[0].currentTool]
            if var.odo_pos < var.odo_mark - 50
                set global.AFC_extruded_mark[move.motionSystems[0].currentTool] = var.odo_pos
            elif var.odo_pos > var.odo_mark
                set global.AFC_extruded_fwd[move.motionSystems[0].currentTool] = global.AFC_extruded_fwd[move.motionSystems[0].currentTool] + var.odo_pos - var.odo_mark
                set global.AFC_extruded_mark[move.motionSystems[0].currentTool] = var.odo_pos

    ; --- 1 s: runout requests recorded by the monitor trigger files (K1-02) ---
    ; The trigger file stores [tool, reason] and pauses; once the print is paused the request is cleared and handed to runout.g.
    ; A request whose print has ended in the meantime is dropped.
    if exists(global.AFC_runout_request) && global.AFC_runout_request[0] != -1
        if state.status == "paused"
            var rq_tool = global.AFC_runout_request[0]
            var rq_reason = global.AFC_runout_request[1]
            set global.AFC_runout_request = [-1, 0]
            M98 P"0:/sys/AFC/Macros/runout.g" A{var.rq_tool} R{var.rq_reason}
        elif job.file.fileName == null
            set global.AFC_runout_request = [-1, 0]

    ; --- 1 s: the break monitors hold the unit's hub input, so they only live as long as a job (K1-02) ---
    if exists(global.AFC_break_armed) && global.AFC_break_armed >= 0 && job.file.fileName == null
        M98 P"0:/sys/AFC/Macros/tool_sensors.g" A{global.AFC_break_armed} B2

    ; --- 1 s: buffer clog / not-feeding watch (K2-02, Klipper extruder_pos_update_event) ---
    ; buffer_event.g stores AFC_extruded_fwd at the moment a switch is hit (sensitivity > 0). If the extruder then runs
    ; (11 - sensitivity) * 10 mm further with the switch still hit, the lane cannot correct it: pause. The advance switch hit
    ; last (Klipper "Trailing") = the lane feeds more than the toolhead takes = CLOG; the trailing switch = the lane is NOT FEEDING.
    if exists(global.AFC_buffer_enabled) && state.status == "processing" && move.motionSystems[0].currentTool >= 0 && move.motionSystems[0].currentTool < #global.AFC_tool_map
        var bf_tool = move.motionSystems[0].currentTool
        var bf_u = global.AFC_tool_map[var.bf_tool][0]
        var bf_l = global.AFC_tool_map[var.bf_tool][1]
        if global.AFC_buffer_enabled[var.bf_u] && global.AFC_buffer_fault_armed[var.bf_u] && global.AFC_buffer_edge_pos[var.bf_u] >= 0 && global.AFC_buffer_error_sensitivity[var.bf_u] > 0
            if global.AFC_extruded_fwd[var.bf_tool] - global.AFC_buffer_edge_pos[var.bf_u] > (11 - global.AFC_buffer_error_sensitivity[var.bf_u]) * 10
                var bf_msg = "AFC NOT FEEDING"
                if global.AFC_buffer_state[var.bf_u] == 2
                    set var.bf_msg = "CLOG DETECTED"
                set global.AFC_buffer_edge_pos[var.bf_u] = global.AFC_extruded_fwd[var.bf_tool]                          ; no repeated trigger (Klipper update_filament_error_pos)
                M98 P"0:/sys/AFC/Macros/afc_error.g" S{"AFC filament fault on Unit "^var.bf_u^" Lane "^var.bf_l^": "^var.bf_msg^". Check the filament path and the TurtleNeck, then resume."} T{global.AFC_lane_to_tool[var.bf_u][var.bf_l]} Q1

    ; --- 1 s: espooler print assist (K3-03, Klipper Espooler.timer_callback / do_assist_move) ---
    ; While printing with the lane of the current tool settled (state 2) and the spool lighter than the threshold, a full-duty forward pulse
    ; of kick start + cruise time every delta mm of extrusion helps the spool turn.
    if exists(global.AFC_espooler) && state.status == "processing" && move.motionSystems[0].currentTool >= 0 && move.motionSystems[0].currentTool < #global.AFC_tool_map
        var ea_tool = move.motionSystems[0].currentTool
        var ea_u = global.AFC_tool_map[var.ea_tool][0]
        var ea_l = global.AFC_tool_map[var.ea_tool][1]
        if global.AFC_espooler[var.ea_u][0] && global.AFC_features[var.ea_u][0] && global.AFC_lane_state[var.ea_u][var.ea_l] == 2
            if global.AFC_espooler_last[var.ea_tool] < 0
                set global.AFC_espooler_last[var.ea_tool] = global.AFC_extruded_fwd[var.ea_tool]
            elif global.AFC_extruded_fwd[var.ea_tool] - global.AFC_espooler_last[var.ea_tool] > global.AFC_espooler[var.ea_u][2]
                set global.AFC_espooler_last[var.ea_tool] = global.AFC_extruded_fwd[var.ea_tool]
                M98 P"0:/sys/AFC/Macros/spool_weight.g" U{var.ea_u} L{var.ea_l}
                if global.AFC_spool_weight >= 0 && global.AFC_spool_weight < global.AFC_espooler[var.ea_u][1]
                    M98 P"0:/sys/AFC/Macros/espooler_calc.g" U{var.ea_u} L{var.ea_l} K1
                    if global.AFC_espooler_value > 0
                        M98 P"0:/sys/AFC/Macros/espooler_pulse.g" B{global.AFC_lane_to_tool[var.ea_u][var.ea_l]} S{global.AFC_espooler[var.ea_u][3] + global.AFC_espooler_value}
        else
            set global.AFC_espooler_last[var.ea_tool] = -1.0

    ; --- 10 s jobs ---
    if mod(var.tick, 10) == 0

        ; --- Boot State Check (once, after boot, never while a job is running) ---
        if exists(global.AFC_boot_check_pending) && global.AFC_boot_check_pending && state.upTime > 10 && job.file.fileName == null
            set global.AFC_boot_check_pending = false
            M98 P"0:/sys/AFC/Macros/boot_check.g"
            if exists(global.Machine_features) && global.Machine_features[6]            ; "start check": verify the lanes recorded as loaded
                M98 P"0:/sys/AFC/Macros/startup_check.g"

        ; --- Filament Usage Tracking (RAM & SD Card) ---
        ; Check if Spool Tracking feature is actually enabled
        if exists(global.Machine_features) && global.Machine_features[7] == 1

            ; Ensure an AFC tool is currently loaded and active
            if move.motionSystems[0].currentTool >= 0 && move.motionSystems[0].currentTool < #global.AFC_tool_map
                var extIdx = tools[move.motionSystems[0].currentTool].filamentExtruder

                ; Verify the tool actually has a valid filament extruder configured
                if var.extIdx != -1

                    ; Calculate extrusion since the last daemon tick using absolute position
                    var current_extrusion = move.extruders[var.extIdx].position
                    var diff = var.current_extrusion - global.spool_extrusion_baseline[move.motionSystems[0].currentTool]

                    ; The baseline is a high-water mark: only position beyond it counts as consumption, so a retraction followed
                    ; by its un-retract is not counted (B13). A jump of more than 50mm backwards means G92 E0 (or a long manual
                    ; retract): restart the high-water mark at the new origin without deducting anything.
                    if var.diff < -50
                        set global.spool_extrusion_baseline[move.motionSystems[0].currentTool] = var.current_extrusion

                    ; Only process if a measurable amount of filament was actually pushed forward past the high-water mark
                    elif var.diff > 0.05
                        ; Debit the lane the tool draws from (AFC_tool_map), not its native lane, as tfree.g does (B57)
                        var u = global.AFC_tool_map[move.motionSystems[0].currentTool][0]
                        var l = global.AFC_tool_map[move.motionSystems[0].currentTool][1]

                        ; Verify the lane actually has a physical Spool ID assigned
                        if global.spool_active_data[var.u][var.l][0] != -1

                            ; Ensure First Used Date is populated if this is the very first time it's extruded
                            if global.spool_active_data[var.u][var.l][6] == "" && state.time != null
                                set global.spool_active_data[var.u][var.l][6] = state.time

                            ; Always update Last Used Date whenever filament is actively consumed
                            if state.time != null
                                set global.spool_active_data[var.u][var.l][7] = state.time

                            ; 1. RAM / UI HEARTBEAT: Instantly deduct from active memory
                            ; This ensures web dashboards and RRF variables update in real-time
                            set global.spool_active_data[var.u][var.l][5] = global.spool_active_data[var.u][var.l][5] - var.diff

                            ; 2. Advance the baseline forward to capture this deduction
                            set global.spool_extrusion_baseline[move.motionSystems[0].currentTool] = var.current_extrusion

                            ; 3. Add to the "Unsaved" buffer
                            set global.spool_unsaved_extrusion[move.motionSystems[0].currentTool] = global.spool_unsaved_extrusion[move.motionSystems[0].currentTool] + var.diff

                            ; 4. SD CARD HEARTBEAT: Write to the physical SD card every 1000mm (1 meter)
                            ; This prevents micro-stutters and extreme flash wear by batching saves
                            if global.spool_unsaved_extrusion[move.motionSystems[0].currentTool] >= 1000.0
                                M98 P"0:/sys/AFC/Macros/spool_write.g" U{var.u} L{var.l}
                                set global.spool_unsaved_extrusion[move.motionSystems[0].currentTool] = 0.0

        ; --- Remaining filament of the current lane's spool, for the low-spool trigger (-1 = none) ---
        if exists(global.Machine_features) && global.Machine_features[7] == 1
            set global.AFC_spool_left = -1
            if move.motionSystems[0].currentTool >= 0 && move.motionSystems[0].currentTool < #global.AFC_tool_map
                if global.spool_active_data[global.AFC_tool_map[move.motionSystems[0].currentTool][0]][global.AFC_tool_map[move.motionSystems[0].currentTool][1]][0] != -1
                    set global.AFC_spool_left = global.spool_active_data[global.AFC_tool_map[move.motionSystems[0].currentTool][0]][global.AFC_tool_map[move.motionSystems[0].currentTool][1]][5]

        ; --- Automatic spool switch (K6-04): low spool and a loaded backup lane with more filament -> ask runout.g to swap (reason 3) ---
        if global.Machine_auto_switch[0] && global.Machine_features[7] == 1 && state.status == "processing" && global.AFC_runout_request[0] == -1 && move.motionSystems[0].currentTool >= 0 && move.motionSystems[0].currentTool < #global.AFC_tool_map
            var as_tool = move.motionSystems[0].currentTool
            var as_u = global.AFC_tool_map[var.as_tool][0]
            var as_l = global.AFC_tool_map[var.as_tool][1]
            var as_b = global.AFC_lane_backup[var.as_u][var.as_l]
            if !global.AFC_auto_switched[var.as_tool] && global.AFC_lane_state[var.as_u][var.as_l] == 2 && global.AFC_spool_left >= 0 && global.AFC_spool_left <= global.Machine_auto_switch[1] && var.as_b >= 0 && var.as_b < #global.Tool_to_AFC
                var as_bu = global.Tool_to_AFC[var.as_b][0]
                var as_bl = global.Tool_to_AFC[var.as_b][1]
                if global.AFC_lanes[var.as_bu][var.as_bl][0] && (global.spool_active_data[var.as_bu][var.as_bl][0] == -1 || global.spool_active_data[var.as_bu][var.as_bl][5] > global.Machine_auto_switch[1])
                    set global.AFC_auto_switched[var.as_tool] = true
                    set global.AFC_runout_request = [var.as_tool, 3]
                    M25

    set var.tick = var.tick + 1
    G4 S1
