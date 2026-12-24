create_pblock pb_xc
resize_pblock pb_xc -add {CLOCKREGION_X4Y4:CLOCKREGION_X5Y5}
add_cells_to_pblock pb_xc [get_cells design_1_i/obs_hub/U0/u_xc]
puts "PB_XC cells: [llength [get_cells -hier -filter {IS_PRIMITIVE && NAME =~ design_1_i/obs_hub/U0/u_xc/*}]]"
