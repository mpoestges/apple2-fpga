# ---------------------------------------------------------------------------
# Apple IIe auf dem Cmod A7 - Zwischenstand
#
# Nur die Anschluesse, die es schon gibt: Takt, Tastatur, VGA, BTN0, LEDs.
# SRAM, SD-Karte, externer Chip und Bustracer kommen mit den Laufwerken dazu.
# ---------------------------------------------------------------------------
# ---------------------------------------------------------------------------
# Cmod A7-35T - Constraints für M12: Apple II mit VGA und PS/2-Tastatur
#
# Aufteilung nach Signalgeschwindigkeit:
#
#   DIP-Pins   VGA-Farbbits und Sync. Sie schalten mit 25 MHz und hängen
#              direkt am FPGA, ohne Serienwiderstand.
#
#   Pmod-Pins  PS/2 und Composite. Dort sitzen 200 Ohm in Reihe als
#              Kurzschlussschutz für Fremdmodule. Bei PS/2 mit 12,5 kHz
#              ist das unkritisch und sogar erwünscht - die Tastatur ist
#              ein fremdes Gerät, das beide Leitungen treibt.
# ---------------------------------------------------------------------------

## 12-MHz-Systemtakt
set_property -dict {PACKAGE_PIN L17 IOSTANDARD LVCMOS33} [get_ports sysclk]
create_clock -period 83.333 -name sysclk -waveform {0.000 41.667} [get_ports sysclk]

## ---------------------------------------------------------------------------
## VGA - Farbbits über das Widerstandsnetz, pio1..pio6
## 430 Ohm am höherwertigen Bit, 910 Ohm am niederwertigen, zusammen auf
## den jeweiligen Farbpin der Buchse
## ---------------------------------------------------------------------------
set_property -dict {PACKAGE_PIN M3  IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8} [get_ports {vga_r[1]}]
set_property -dict {PACKAGE_PIN L3  IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8} [get_ports {vga_r[0]}]
set_property -dict {PACKAGE_PIN A16 IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8} [get_ports {vga_g[1]}]
set_property -dict {PACKAGE_PIN K3  IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8} [get_ports {vga_g[0]}]
set_property -dict {PACKAGE_PIN C15 IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8} [get_ports {vga_b[1]}]
set_property -dict {PACKAGE_PIN H1  IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8} [get_ports {vga_b[0]}]

## VGA - Synchronsignale, direkt an Pin 13 und 14 der Buchse
set_property -dict {PACKAGE_PIN A15 IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8} [get_ports vga_hs]
set_property -dict {PACKAGE_PIN B15 IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8} [get_ports vga_vs]

## ---------------------------------------------------------------------------
## PS/2-Tastatur - Pmod-Pins 1 und 2
##
## Beide Leitungen sind Open-Collector: die Tastatur zieht nach Masse und
## lässt sonst los. Sie braucht deshalb Pull-ups nach 3,3 V.
##
## PULLUP TRUE schaltet die internen Widerstände zu, die aber mit mehreren
## Zehn-Kiloohm zu schwach sind. Für zuverlässigen Betrieb gehören
## 2,2 kOhm nach 3,3 V an beide Leitungen aufs Steckbrett.
##
## Beide Leitungen sind bidirektional: das FPGA zieht sie zum Senden nach
## Masse. Deshalb inout und ein IOBUF im Top-Level - nie aktiv auf High
## treiben, sonst treiben FPGA und Tastatur gegeneinander.
##
## Die Tastatur selbst wird mit 5 V versorgt. Weil sie nur nach Masse
## zieht, bleiben die Pegel durch die Pull-ups FPGA-tauglich.
## ---------------------------------------------------------------------------
set_property -dict {PACKAGE_PIN G17 IOSTANDARD LVCMOS33 PULLUP TRUE} [get_ports ps2_clk]
set_property -dict {PACKAGE_PIN G19 IOSTANDARD LVCMOS33 PULLUP TRUE} [get_ports ps2_dat]

## ---------------------------------------------------------------------------
## Composite - Pmod-Pins 3 und 4, für einen späteren Röhrenmonitor
##
## Zwei Bits über ein Widerstandsnetz auf 75 Ohm:
##   sync_n=0, video=0  ->  0,00 V   Sync
##   sync_n=1, video=0  ->  0,30 V   Schwarz
##   sync_n=1, video=1  ->  1,00 V   Weiss
##
## Werte für 3,3-V-Logik umrechnen, die kursierenden Vorlagen sind für 5 V.
## Bei 7,16 MHz Punktrate sind die 200 Ohm des Pmod noch verkraftbar.
## ---------------------------------------------------------------------------

## ---------------------------------------------------------------------------
## LEDs
##   led_locked  MMCM eingerastet
##   led_kbd     Tastatur hat sich angemeldet und quittiert - der beste
##               Einzelindikator dafuer, dass die PS/2-Seite laeuft
## ---------------------------------------------------------------------------
set_property -dict {PACKAGE_PIN A17 IOSTANDARD LVCMOS33} [get_ports led_locked]
set_property -dict {PACKAGE_PIN C16 IOSTANDARD LVCMOS33} [get_ports led_kbd]

## SD-Karte am Pmod. SPI laeuft mit wenigen MHz, die 200 Ohm Serien-
## widerstand des Pmod stoeren dabei nicht - auf MISO sind sie sogar
## willkommen, weil dort die Karte treibt.
## Pmod 1 und 2 sind mit PS/2 belegt, 3 mit Composite.
## Pmod 1 und 2 sind mit PS/2 belegt, 3 und 4 mit Composite - bleiben
## die vier oberen: Pmod 7 bis 10.
## Pull-up auf MISO: nicht jedes Breakout hat einen, und die Karte laesst
## die Leitung los, solange sie nicht ausgewaehlt ist. Ein offener Eingang
## liefert sonst Zufallswerte.

## Bustracer ueber die USB-Verbindung. J18 ist der Sendeausgang des FPGA;
## am PC erscheint das Cmod als USB Serial Port. 115200 Baud, 8N1.
## BTN1 zeichnet erneut auf, ohne die Maschine neu zu starten.

## Diagnose auf der RGB-LED
##   rot   ein Zeichen steht bereit
##   gruen die CPU hat $C000 gelesen
##   blau  die CPU hat $C010 angesprochen
set_property -dict {PACKAGE_PIN C17 IOSTANDARD LVCMOS33} [get_ports rgb_r]
set_property -dict {PACKAGE_PIN B16 IOSTANDARD LVCMOS33} [get_ports rgb_g]
set_property -dict {PACKAGE_PIN B17 IOSTANDARD LVCMOS33} [get_ports rgb_b]

## ---------------------------------------------------------------------------
## Taktdomänen
##
## Apple- und VGA-Seite kommen aus derselben MMCM und sind damit
## phasenstarr, tauschen aber nur über den Bildspeicher Daten aus.
## Pfade zwischen ihnen werden nicht analysiert.
## ---------------------------------------------------------------------------
set_clock_groups -asynchronous \
  -group [get_clocks -include_generated_clocks -of_objects [get_pins u_mmcm/CLKOUT0]] \
  -group [get_clocks -include_generated_clocks -of_objects [get_pins u_mmcm/CLKOUT1]]

## Ausgänge zur analogen Buchse werden nicht timing-analysiert
set_false_path -to [get_ports {vga_r[*]}]
set_false_path -to [get_ports {vga_g[*]}]
set_false_path -to [get_ports {vga_b[*]}]
set_false_path -to [get_ports vga_hs]
set_false_path -to [get_ports vga_vs]
set_false_path -to [get_ports led_locked]
set_false_path -to [get_ports led_kbd]
set_false_path -to [get_ports rgb_r]
set_false_path -to [get_ports rgb_g]
set_false_path -to [get_ports rgb_b]

## PS/2 ist asynchron zum Systemtakt und wird im Empfänger einsynchronisiert
set_false_path -from [get_ports ps2_clk]
set_false_path -from [get_ports ps2_dat]


## ---------------------------------------------------------------------------
## Externer W65C02S
##
## Adressbus, R/W und SYNC treibt nur der Chip - dort kann nichts kollidieren.
## Der Datenbus ist bidirektional; zusaetzlich gehoeren 200 Ohm in jede
## Leitung aufs Steckbrett.
##
## Der Takt fuer den Chip ist das invertierte phi0: sein Zugriffsfenster
## muss in die CPU-Haelfte des Halbtaktverfahrens fallen, nicht in die
## Videohaelfte.
## ---------------------------------------------------------------------------

## Umschalter Soft-Core / externer Chip: BTN0 auf dem Cmod.
## Jeder Druck schaltet um, die Maschine startet dabei neu.
## Kein Draht noetig - am Steckbrett war das die Fehlerquelle.
set_property -dict {PACKAGE_PIN A18 IOSTANDARD LVCMOS33} [get_ports btn_mode]

## Adressbus - pio17..pio23 und pio26..pio34

## Datenbus - pio35..pio42, bidirektional

## Steuerung - pio43..pio46
# Pull-down: Ohne Chip an der Fassung liegt SYNC fest auf null. Daran
# erkennt die Maschine, dass niemand antwortet, und nimmt den internen Kern.

## Der Chip laeuft mit 1,0227 MHz - die Leitungen dorthin werden nicht
## timing-analysiert, sondern ueber die Phasenlage im Design gesichert.
set_false_path -from [get_ports btn_mode]

## Unbenutzte Pins hochohmig lassen statt auf Masse zu ziehen
set_property BITSTREAM.CONFIG.UNUSEDPIN Pullnone [current_design]

## Konfiguration
set_property CONFIG_VOLTAGE 3.3 [current_design]
set_property CFGBVS VCCO [current_design]
set_property BITSTREAM.CONFIG.SPI_BUSWIDTH 4 [current_design]
set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design]

## SRAM auf dem Cmod, 512 KB. Nimmt das Diskettenabbild auf.

# -- Laufwerke: SD-Karte, SRAM, Tauschtaste ---------------------------------
set_property -dict {PACKAGE_PIN H17 IOSTANDARD LVCMOS33} [get_ports sd_sck]
set_property -dict {PACKAGE_PIN H19 IOSTANDARD LVCMOS33} [get_ports sd_mosi]
set_property -dict {PACKAGE_PIN J19 IOSTANDARD LVCMOS33 PULLUP TRUE} [get_ports sd_miso]
set_property -dict {PACKAGE_PIN K18 IOSTANDARD LVCMOS33} [get_ports sd_cs_n]
set_false_path -from [get_ports sd_miso]
set_property -dict {PACKAGE_PIN B18 IOSTANDARD LVCMOS33} [get_ports btn_trace]
set_false_path -from [get_ports btn_trace]
set_property -dict {PACKAGE_PIN M18 IOSTANDARD LVCMOS33} [get_ports {MemAdr[0]}]
set_property -dict {PACKAGE_PIN M19 IOSTANDARD LVCMOS33} [get_ports {MemAdr[1]}]
set_property -dict {PACKAGE_PIN K17 IOSTANDARD LVCMOS33} [get_ports {MemAdr[2]}]
set_property -dict {PACKAGE_PIN N17 IOSTANDARD LVCMOS33} [get_ports {MemAdr[3]}]
set_property -dict {PACKAGE_PIN P17 IOSTANDARD LVCMOS33} [get_ports {MemAdr[4]}]
set_property -dict {PACKAGE_PIN P18 IOSTANDARD LVCMOS33} [get_ports {MemAdr[5]}]
set_property -dict {PACKAGE_PIN R18 IOSTANDARD LVCMOS33} [get_ports {MemAdr[6]}]
set_property -dict {PACKAGE_PIN W19 IOSTANDARD LVCMOS33} [get_ports {MemAdr[7]}]
set_property -dict {PACKAGE_PIN U19 IOSTANDARD LVCMOS33} [get_ports {MemAdr[8]}]
set_property -dict {PACKAGE_PIN V19 IOSTANDARD LVCMOS33} [get_ports {MemAdr[9]}]
set_property -dict {PACKAGE_PIN W18 IOSTANDARD LVCMOS33} [get_ports {MemAdr[10]}]
set_property -dict {PACKAGE_PIN T17 IOSTANDARD LVCMOS33} [get_ports {MemAdr[11]}]
set_property -dict {PACKAGE_PIN T18 IOSTANDARD LVCMOS33} [get_ports {MemAdr[12]}]
set_property -dict {PACKAGE_PIN U17 IOSTANDARD LVCMOS33} [get_ports {MemAdr[13]}]
set_property -dict {PACKAGE_PIN U18 IOSTANDARD LVCMOS33} [get_ports {MemAdr[14]}]
set_property -dict {PACKAGE_PIN V16 IOSTANDARD LVCMOS33} [get_ports {MemAdr[15]}]
set_property -dict {PACKAGE_PIN W16 IOSTANDARD LVCMOS33} [get_ports {MemAdr[16]}]
set_property -dict {PACKAGE_PIN W17 IOSTANDARD LVCMOS33} [get_ports {MemAdr[17]}]
set_property -dict {PACKAGE_PIN V15 IOSTANDARD LVCMOS33} [get_ports {MemAdr[18]}]
set_property -dict {PACKAGE_PIN W15 IOSTANDARD LVCMOS33} [get_ports {MemDB[0]}]
set_property -dict {PACKAGE_PIN W13 IOSTANDARD LVCMOS33} [get_ports {MemDB[1]}]
set_property -dict {PACKAGE_PIN W14 IOSTANDARD LVCMOS33} [get_ports {MemDB[2]}]
set_property -dict {PACKAGE_PIN U15 IOSTANDARD LVCMOS33} [get_ports {MemDB[3]}]
set_property -dict {PACKAGE_PIN U16 IOSTANDARD LVCMOS33} [get_ports {MemDB[4]}]
set_property -dict {PACKAGE_PIN V13 IOSTANDARD LVCMOS33} [get_ports {MemDB[5]}]
set_property -dict {PACKAGE_PIN V14 IOSTANDARD LVCMOS33} [get_ports {MemDB[6]}]
set_property -dict {PACKAGE_PIN U14 IOSTANDARD LVCMOS33} [get_ports {MemDB[7]}]
set_property -dict {PACKAGE_PIN P19 IOSTANDARD LVCMOS33} [get_ports RamOEn]
set_property -dict {PACKAGE_PIN R19 IOSTANDARD LVCMOS33} [get_ports RamWEn]
set_property -dict {PACKAGE_PIN N19 IOSTANDARD LVCMOS33} [get_ports RamCEn]

# -- Zweiter VGA-Ausgang ------------------------------------------------------
#
# Dasselbe Bild auf eigenen Pins, damit LCD und ein Wandler zum Fernseher
# gleichzeitig angeschlossen sein koennen.
#
# Es sind die DIP-Pins 9 bis 14, 47 und 48 - sie bleiben auch frei, wenn
# spaeter der Chip an der Fassung dazukommt, der pio17 bis pio46 belegt.
#
# Aussenbeschaltung wie beim ersten Ausgang: je Farbbit die beiden
# Widerstaende des Spannungsteilers, die Synchronsignale direkt an Pin 13
# und 14 der Buchse.
set_property -dict {PACKAGE_PIN A14 IOSTANDARD LVCMOS33} [get_ports {vga2_r[1]}]   ;# pio9
set_property -dict {PACKAGE_PIN J3  IOSTANDARD LVCMOS33} [get_ports {vga2_r[0]}]   ;# pio10
set_property -dict {PACKAGE_PIN J1  IOSTANDARD LVCMOS33} [get_ports {vga2_g[1]}]   ;# pio11
set_property -dict {PACKAGE_PIN K2  IOSTANDARD LVCMOS33} [get_ports {vga2_g[0]}]   ;# pio12
set_property -dict {PACKAGE_PIN L1  IOSTANDARD LVCMOS33} [get_ports {vga2_b[1]}]   ;# pio13
set_property -dict {PACKAGE_PIN L2  IOSTANDARD LVCMOS33} [get_ports {vga2_b[0]}]   ;# pio14
set_property -dict {PACKAGE_PIN U8  IOSTANDARD LVCMOS33} [get_ports vga2_hs]       ;# pio47
set_property -dict {PACKAGE_PIN V8  IOSTANDARD LVCMOS33} [get_ports vga2_vs]       ;# pio48

# -- Chip an der Fassung ------------------------------------------------------
#
# Adressbus pio17..pio23 und pio26..pio34, Datenbus pio35..pio42
# bidirektional, Steuerung pio43..pio46.
#
# pio46 trug frueher SYNC und traegt jetzt die Unterbrechung zum Chip.
# Dass ueberhaupt einer steckt, erkennt die Maschine jetzt am Adressbus:
# Laeuft er, wechseln die Adressen; ist die Fassung leer, halten die
# Pull-downs alles auf null.
set_property -dict {PACKAGE_PIN M1  IOSTANDARD LVCMOS33} [get_ports {cpu_ab_ext[0]}]   ;# pio17
set_property -dict {PACKAGE_PIN N3  IOSTANDARD LVCMOS33} [get_ports {cpu_ab_ext[1]}]   ;# pio18
set_property -dict {PACKAGE_PIN P3  IOSTANDARD LVCMOS33} [get_ports {cpu_ab_ext[2]}]   ;# pio19
set_property -dict {PACKAGE_PIN M2  IOSTANDARD LVCMOS33} [get_ports {cpu_ab_ext[3]}]   ;# pio20
set_property -dict {PACKAGE_PIN N1  IOSTANDARD LVCMOS33} [get_ports {cpu_ab_ext[4]}]   ;# pio21
set_property -dict {PACKAGE_PIN N2  IOSTANDARD LVCMOS33} [get_ports {cpu_ab_ext[5]}]   ;# pio22
set_property -dict {PACKAGE_PIN P1  IOSTANDARD LVCMOS33} [get_ports {cpu_ab_ext[6]}]   ;# pio23
set_property -dict {PACKAGE_PIN R3  IOSTANDARD LVCMOS33} [get_ports {cpu_ab_ext[7]}]   ;# pio26
set_property -dict {PACKAGE_PIN T3  IOSTANDARD LVCMOS33} [get_ports {cpu_ab_ext[8]}]   ;# pio27
set_property -dict {PACKAGE_PIN R2  IOSTANDARD LVCMOS33} [get_ports {cpu_ab_ext[9]}]   ;# pio28
set_property -dict {PACKAGE_PIN T1  IOSTANDARD LVCMOS33} [get_ports {cpu_ab_ext[10]}]   ;# pio29
set_property -dict {PACKAGE_PIN T2  IOSTANDARD LVCMOS33} [get_ports {cpu_ab_ext[11]}]   ;# pio30
set_property -dict {PACKAGE_PIN U1  IOSTANDARD LVCMOS33} [get_ports {cpu_ab_ext[12]}]   ;# pio31
set_property -dict {PACKAGE_PIN W2  IOSTANDARD LVCMOS33} [get_ports {cpu_ab_ext[13]}]   ;# pio32
set_property -dict {PACKAGE_PIN V2  IOSTANDARD LVCMOS33} [get_ports {cpu_ab_ext[14]}]   ;# pio33
set_property -dict {PACKAGE_PIN W3  IOSTANDARD LVCMOS33} [get_ports {cpu_ab_ext[15]}]   ;# pio34
set_property -dict {PACKAGE_PIN V3  IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8} [get_ports {cpu_db_ext[0]}]   ;# pio35
set_property -dict {PACKAGE_PIN W5  IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8} [get_ports {cpu_db_ext[1]}]   ;# pio36
set_property -dict {PACKAGE_PIN V4  IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8} [get_ports {cpu_db_ext[2]}]   ;# pio37
set_property -dict {PACKAGE_PIN U4  IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8} [get_ports {cpu_db_ext[3]}]   ;# pio38
set_property -dict {PACKAGE_PIN V5  IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8} [get_ports {cpu_db_ext[4]}]   ;# pio39
set_property -dict {PACKAGE_PIN W4  IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8} [get_ports {cpu_db_ext[5]}]   ;# pio40
set_property -dict {PACKAGE_PIN U5  IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8} [get_ports {cpu_db_ext[6]}]   ;# pio41
set_property -dict {PACKAGE_PIN U2  IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8} [get_ports {cpu_db_ext[7]}]   ;# pio42
set_property -dict {PACKAGE_PIN W6  IOSTANDARD LVCMOS33} [get_ports cpu_rwb_ext]    ;# pio43
set_property -dict {PACKAGE_PIN U3  IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8} [get_ports cpu_phi0_ext]   ;# pio44
set_property -dict {PACKAGE_PIN U7  IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8} [get_ports cpu_resb_ext]   ;# pio45
set_property -dict {PACKAGE_PIN W7 IOSTANDARD LVCMOS33} [get_ports cpu_irq_ext]  ;# pio46, war SYNC
set_false_path -to   [get_ports {cpu_db_ext[*]}]
set_false_path -from [get_ports {cpu_db_ext[*]}]
set_false_path -from [get_ports {cpu_ab_ext[*]}]
set_false_path -from [get_ports cpu_rwb_ext]
set_false_path -to   [get_ports cpu_irq_ext]
set_false_path -to   [get_ports cpu_phi0_ext]
set_false_path -to   [get_ports cpu_resb_ext]

## Der Chip laeuft mit 1,0227 MHz - die Leitungen dorthin werden nicht
## zeitanalysiert, sondern ueber die Phasenlage im Design gesichert.
set_false_path -to   [get_ports cpu_phi0_ext]
set_false_path -to   [get_ports cpu_resb_ext]
set_false_path -from [get_ports cpu_ab_ext[*]]
set_false_path -from [get_ports cpu_rwb_ext]
set_false_path -to   [get_ports cpu_irq_ext]

# -- Joystick KY-023 ----------------------------------------------------------
#
# DIP-Pin 15 und 16 sind die beiden Analogeingaenge des Boards. Sie fuehren
# fest auf die Wandlerkanaele vaux4 und vaux12 und haben einen Teiler, der
# 0 bis 3,3 Volt auf die 0 bis 1 Volt bringt, die der Wandler erwartet.
#
# Der Knopf zieht nach Masse - der Hochziehwiderstand sitzt im FPGA, es
# braucht also kein Bauteil von aussen.
set_property -dict {PACKAGE_PIN G3 IOSTANDARD LVCMOS33} [get_ports vauxp4]    ;# DIP-Pin 15
set_property -dict {PACKAGE_PIN G2 IOSTANDARD LVCMOS33} [get_ports vauxn4]
set_property -dict {PACKAGE_PIN H2 IOSTANDARD LVCMOS33} [get_ports vauxp12]   ;# DIP-Pin 16
set_property -dict {PACKAGE_PIN J2 IOSTANDARD LVCMOS33} [get_ports vauxn12]
set_property -dict {PACKAGE_PIN L18 IOSTANDARD LVCMOS33 PULLUP TRUE} [get_ports js_sw]  ;# Pmod 4

# -- Lautsprecher -------------------------------------------------------------
#
# Pmod-Pin 3 auf die Basis des Transistors, ueber 1 kOhm. Der Pin schaltet
# nur, der Lautsprecherstrom laeuft ueber den Transistor.
set_property -dict {PACKAGE_PIN N18 IOSTANDARD LVCMOS33} [get_ports spk_out]   ;# Pmod 3
