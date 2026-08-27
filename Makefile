# Apple II auf Artix-7 - Simulationsgeruest
#
#   make all       alle Meilensteine M1 bis M7
#   make m1        Taktkette
#   make m2        Sync-Generator, schreibt sim/frame.pgm
#   make m3        Zeichengenerator, schreibt sim/frame_m3.png
#   make m4        Apple-II-Textseite, schreibt sim/frame_m4.png
#   make m5        Halbtaktverfahren und Soft Switches
#   make m6        PS/2-Tastatur
#   make m7        Speicherplan, RAM, ROM, Dekodierung
#   make m8        Die komplette Maschine (braucht cpu/ von Arlet Ottens)
#   make rom       Bring-up-ROM assemblieren (braucht cc65)
#   make gen       alle ROM- und Speicherabbilder neu erzeugen
#   make wave      Wellenformbetrachter auf den letzten VCD-Dump
#   make clean

IV      = iverilog -g2012 -Wall
VVP     = vvp
RTL     = rtl/clockgen.v rtl/video_sync.v rtl/chargen.v rtl/video_addr.v rtl/mem_arb.v
SIMDIR  = sim

.PHONY: all m1 m2 m3 m4 m5 m6 m7 m8 rom gen png wave clean

all: m1 m2 m3 m4 m5 m6 m7 m8

$(SIMDIR):
	@mkdir -p $(SIMDIR)

# --- M1 Taktkette ----------------------------------------------------------
m1: $(SIMDIR)
	$(IV) -o $(SIMDIR)/tb_clockgen.vvp rtl/clockgen.v tb/tb_clockgen.v
	$(VVP) $(SIMDIR)/tb_clockgen.vvp

# --- M2 Sync-Generator + Frame-Dump ----------------------------------------
m2: $(SIMDIR)
	$(IV) -o $(SIMDIR)/tb_video_frame.vvp $(RTL) tb/tb_video_frame.v
	$(VVP) $(SIMDIR)/tb_video_frame.vvp

# --- M3 Zeichengenerator ---------------------------------------------------
m3: $(SIMDIR) gen
	$(IV) -o $(SIMDIR)/tb_m3.vvp $(RTL) tb/tb_video_chargen.v
	$(VVP) $(SIMDIR)/tb_m3.vvp
	python3 tools/pgm2png.py $(SIMDIR)/frame_m3.pgm $(SIMDIR)/frame_m3.png

# --- M4 Apple-II-Textseite -------------------------------------------------
m4: $(SIMDIR) gen
	$(IV) -o $(SIMDIR)/tb_m4a.vvp rtl/video_addr.v rtl/mem_arb.v tb/tb_video_addr.v
	$(VVP) $(SIMDIR)/tb_m4a.vvp
	$(IV) -o $(SIMDIR)/tb_m4b.vvp $(RTL) tb/tb_video_a2.v
	$(VVP) $(SIMDIR)/tb_m4b.vvp
	python3 tools/pgm2png.py $(SIMDIR)/frame_m4.pgm $(SIMDIR)/frame_m4.png

# --- M5 Halbtaktverfahren und Soft Switches --------------------------------
m5: $(SIMDIR) gen
	$(IV) -o $(SIMDIR)/tb_m5a.vvp rtl/clockgen.v rtl/mem_arb.v tb/tb_mem_arb.v
	$(VVP) $(SIMDIR)/tb_m5a.vvp
	$(IV) -o $(SIMDIR)/tb_m5b.vvp $(RTL) tb/tb_video_m5.v
	$(VVP) $(SIMDIR)/tb_m5b.vvp
	python3 tools/pgm2png.py $(SIMDIR)/frame_m5.pgm $(SIMDIR)/frame_m5.png

# --- M6 PS/2-Tastatur ------------------------------------------------------
m6: $(SIMDIR) gen
	$(IV) -o $(SIMDIR)/tb_m6.vvp rtl/ps2.v tb/tb_ps2.v
	$(VVP) $(SIMDIR)/tb_m6.vvp

# --- M7 Speicherplan -------------------------------------------------------
m7: $(SIMDIR) rom
	$(IV) -o $(SIMDIR)/tb_m7.vvp rtl/clockgen.v rtl/mem_arb.v rtl/memmap.v tb/tb_memmap.v
	$(VVP) $(SIMDIR)/tb_m7.vvp

# --- M8 Die komplette Maschine ---------------------------------------------
# Braucht den 6502-Kern von Arlet Ottens in cpu/:
#   mkdir -p cpu
#   curl -L -o cpu/cpu.v https://raw.githubusercontent.com/Arlet/verilog-6502/master/cpu.v
#   curl -L -o cpu/ALU.v https://raw.githubusercontent.com/Arlet/verilog-6502/master/ALU.v
m8: $(SIMDIR) rom gen
	$(IV) -o $(SIMDIR)/tb_m8.vvp rtl/*.v cpu/cpu.v cpu/ALU.v tb/tb_apple2.v
	$(VVP) $(SIMDIR)/tb_m8.vvp
	python3 tools/pgm2png.py $(SIMDIR)/frame_m8_boot.pgm  $(SIMDIR)/frame_m8_boot.png
	python3 tools/pgm2png.py $(SIMDIR)/frame_m8_typed.pgm $(SIMDIR)/frame_m8_typed.png

# --- Bring-up-ROM assemblieren (braucht cc65) ------------------------------
rom: rtl/rom_d000.hex

rtl/rom_d000.hex: rom/bringup.s rom/apple2.cfg
	ca65 -o rom/bringup.o rom/bringup.s
	ld65 -C rom/apple2.cfg -o rom/bringup.bin rom/bringup.o
	python3 tools/bin2hex.py rom/bringup.bin rtl/rom_d000.hex

# --- ROM-Daten erzeugen ----------------------------------------------------
gen:
	python3 tools/gen_chargen.py
	python3 tools/gen_testscreen.py > /dev/null
	python3 tools/gen_apple2_screen.py > /dev/null
	python3 tools/gen_ps2_tables.py > /dev/null

png: $(SIMDIR)/frame.pgm
	python3 tools/pgm2png.py $(SIMDIR)/frame.pgm $(SIMDIR)/frame.png

wave:
	surfer $(SIMDIR)/tb_clockgen.vcd &

clean:
	rm -f $(SIMDIR)/*.vvp $(SIMDIR)/*.vcd $(SIMDIR)/*.pgm $(SIMDIR)/*.png
