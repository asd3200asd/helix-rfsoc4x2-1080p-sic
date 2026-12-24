# Build helix_nlsg_sic9xc.bit/.hwh (sic12d) with Vivado 2024.1.
# usage (repository root): vivado -mode batch -source fpga/scripts/build_sic12d.tcl
set F [file normalize [file join [file dirname [info script]] ..]]
set P $F/p_sic12b
file mkdir $F/out
open_project $P/project/sic6_v122_qam.xpr
set bd [get_files */design_1.bd]
open_bd_design $bd
validate_bd_design
save_bd_design
make_wrapper -files $bd -top -import -force
generate_target all $bd
reset_run synth_1
launch_runs synth_1 -jobs 6
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] ne "100%"} { error "synth_1 failed" }
# keeps the SIC measurement unit in two clock regions(same hook as the released bit)
set_property STEPS.OPT_DESIGN.TCL.PRE $P/pb_xc_hook.tcl [get_runs impl_1]
reset_run impl_1
launch_runs impl_1 -to_step write_bitstream -jobs 6
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} { error "impl_1 failed" }
open_run impl_1
set wns [get_property SLACK [get_timing_paths -max_paths 1 -setup]]
set whs [get_property SLACK [get_timing_paths -max_paths 1 -hold]]
report_timing_summary -file $F/out/timing_summary.rpt
report_utilization -file $F/out/utilization.rpt
puts "TIMING WNS=$wns WHS=$whs"
if {$wns < 0 || $whs < 0} { error "timing not met" }
file copy -force [lindex [glob [get_property DIRECTORY [get_runs impl_1]]/*.bit] 0] $F/out/helix_nlsg_sic9xc.bit
file copy -force [lindex [glob $P/project/*.gen/sources_1/bd/design_1/hw_handoff/design_1.hwh] 0] $F/out/helix_nlsg_sic9xc.hwh
puts BUILD_DONE
