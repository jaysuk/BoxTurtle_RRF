; stats_save.g - write the statistics to 0:/sys/AFC/Status/stats.g (K4-04, Klipper AFC_stats)
; AFC.g runs stats.g at boot. Called after every tool change (tpost, tfree), after a cut and by the stats macros.
; AFC_stats = [tool changes, changes since the last error, load seconds, loads, unload seconds, unloads, cuts, cuts since the blade was changed, blade changed (date text)]
var f = "0:/sys/AFC/Status/stats.g"
var u = 0
echo >{var.f} "; AFC statistics - written by stats_save.g. Delete this file to reset them."
echo >>{var.f} "set global.AFC_stats = ", global.AFC_stats
while var.u < #global.AFC_unit_CAN_ids
    echo >>{var.f} "set global.AFC_lane_loads["^var.u^"] = ", global.AFC_lane_loads[var.u]
    echo >>{var.f} "set global.AFC_dc_runtime["^var.u^"] = ", global.AFC_dc_runtime[var.u]
    set var.u = var.u + 1
