VIVADO_BIN := /c/AMDDesignTools/2025.2/Vivado/bin
# board top level (top_nexys + BUFGCE) with PROG preloaded: full-speed run checked
# against the reference model, then step mode
boardsim:
	@mkdir -p build/simboard && cd build/simboard && cp "../progs/$(PROG)/imem.hex" "../progs/$(PROG)/dmem.hex" . && \
	  export PATH="$$PATH:$(VIVADO_BIN)" && \
	  xvlog $(if $(LAB),-d LAB_MEM) -i ../../rtl -i ../../sim ../../rtl/*.v ../../fpga/top_nexys.v ../../sim/tb_nexys.v \
	    $(VIVADO_BIN)/../data/verilog/src/glbl.v > xvlog.out 2>&1 || { cat xvlog.out; exit 1; } ; \
	  xelab -L unisims_ver tb_nexys glbl -s snapb > xelab.out 2>&1 || { cat xelab.out; exit 1; } ; \
	  xsim snapb -R | grep -E "FULL|STEP|LAB|MISMATCH|ERROR"
bitstream:
	bash fpga/build_bitstream.sh $(PROG)