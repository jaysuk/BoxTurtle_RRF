; user_hook.g - run the user's optional hook file, if there is one (K6-02, Klipper post_load_macro / post_unload_macro / post_prep_macro / park_pre_load)
; param.H hook name without path or extension (pre_load, post_load, post_unload, post_prep)
; param.A RRF tool number, param.U unit, param.L lane (the physical lane the tool draws from)
; The hook is 0:/sys/AFC/user/<H>.g. That folder is not part of a release, so updating AFC never overwrites it. The file is
; called with the same A, U and L. Rules for hook files: no T commands, no abort (they run inside a tool change, possibly during a
; print; report problems with M98 P"0:/sys/AFC/Macros/afc_error.g" S"..." T<lane tool> Q1 and M99), free every pin you bind.
if !exists(param.H) || !exists(param.A) || !exists(param.U) || !exists(param.L)
    M99

var hook_file = "0:/sys/AFC/user/" ^ param.H ^ ".g"
if fileexists(var.hook_file)
    M98 P{var.hook_file} A{param.A} U{param.U} L{param.L}
