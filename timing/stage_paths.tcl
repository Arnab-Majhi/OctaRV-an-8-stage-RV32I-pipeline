# stage_paths.tcl : slowest path ending in each pipeline stage (8-stage, soc8)
#
# usage (after `make timing CFGS=r3`, which saves build/timing/r3/routed.dcp):
#   vivado -mode batch -nojournal -nolog -source timing/stage_paths.tcl -tclargs build/timing/r3/routed.dcp
# or simply:  make stage-paths CFG=r3
#
# For every group of registers (one per stage, plus the register file, the BTB and the
# two memory ports) it reports the worst setup path that ENDS in that group:
# delay, logic levels, slack, start and end point. Output: stage_paths.rpt next to the
# checkpoint, and one "STAGE|..." line per group on the console.

set dcp [lindex $argv 0]
open_checkpoint $dcp
set out [file join [file dirname $dcp] stage_paths.rpt]
set f [open $out w]

# group name -> register name pattern (the hierarchy of rtl/core8.v and rtl/soc8.v)
set groups {
    {"IF1: PC register"          "*u_core/u_if1/pc_if1_reg*"}
    {"IF2 registers"             "*u_core/u_if2/*"}
    {"ID registers"              "*u_core/u_id/id_*"}
    {"EX1 registers"             "*u_core/u_ex1/*"}
    {"EX2 registers"             "*u_core/u_ex2/*"}
    {"MEM1 registers"            "*u_core/u_mem1/*"}
    {"MEM2 registers"            "*u_core/u_mem2/*"}
    {"WB registers"              "*u_core/u_wb/*"}
    {"register file"             "*u_rf/*"}
    {"BTB"                       "*u_bpu/*"}
    {"instruction memory port"   "*u_ip/*"}
    {"data memory port"          "*u_dp/*"}
    {"I-cache"                   "*u_ic/*"}
    {"D-cache"                   "*u_dc/*"}
}

puts $f [format "%-26s %9s %7s %10s  %s" "Path ends in" "Delay" "Levels" "Slack" "Start -> end"]
foreach g $groups {
    lassign $g name pat
    set regs [filter [all_registers] "NAME =~ $pat"]
    if {[llength $regs] == 0} { continue }
    set p [get_timing_paths -to $regs -max_paths 1 -setup]
    if {[llength $p] == 0} { continue }
    set d  [format "%.2f" [get_property DATAPATH_DELAY $p]]
    set lv [get_property LOGIC_LEVELS $p]
    set s  [format "%.3f" [get_property SLACK $p]]
    set sp [get_property STARTPOINT_PIN $p]
    set ep [get_property ENDPOINT_PIN $p]
    puts $f [format "%-26s %7s ns %7s %7s ns  %s -> %s" $name $d $lv $s $sp $ep]
    puts "STAGE|$name|$d|$lv|$s|$sp|$ep"
}
close $f
puts "written $out"
