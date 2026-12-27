# Records what the reference implementation makes of the scripts in scripts.tcl, for ConformanceTests to compare with.
#
#     tclsh record.tcl > expected.txt
#
# Each script gets a line: its completion code, a space, and its result with newlines written as \n.
fconfigure stdout -encoding utf-8
set here [file dirname [info script]]
set file [open [file join $here scripts.tcl]]
fconfigure $file -encoding utf-8
set lines [split [string trimright [read $file] "\n"] "\n"]
set index 0
while {$index < [llength $lines]} {
    set script [lindex $lines $index]
    incr index
    # A line that starts with a space goes on from the one before.
    while {$index < [llength $lines] && [string match " *" [lindex $lines $index]]} {
        append script "\n" [lindex $lines $index]
        incr index
    }
    set child [interp create]
    set code [catch {interp eval $child $script} result]
    interp delete $child
    puts "$code [string map [list "\\" "\\\\" "\n" "\\n"] $result]"
}
