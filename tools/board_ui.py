"""board_ui.py: program the Nexys A7 with a chosen bitstream and show the switch settings.

    py -3 tools/board_ui.py              # the window  (or: make board-ui)
    py -3 tools/board_ui.py --check      # is a board connected? (no programming)
    py -3 tools/board_ui.py --program F  # program bitstream F, no window

The board sends nothing back to the PC, so the window cannot read the switches or
the display. It tells you which switches to set and what the display should show;
you can also click the switches to see what any setting does.
Vivado: C:/AMDDesignTools/2025.2/Vivado/bin, or set the environment variable VIVADO_BIN.
"""
import glob, json, os, queue, subprocess, sys, tempfile, threading, time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
VIVADO = os.path.join(os.environ.get("VIVADO_BIN", "C:/AMDDesignTools/2025.2/Vivado/bin"), "vivado.bat")

# ------------------------------------------------------------------ board facts
SELECT = {  # SW3-0 -> what the 7-segment display shows (fpga/top_nexys.v)
    0x0: "cycles", 0x1: "instructions committed", 0x2: "branches and jumps", 0x3: "mispredicts",
    0x4: "I-cache accesses", 0x5: "I-cache misses", 0x6: "D-cache accesses", 0x7: "D-cache misses",
    0x8: "load-use stall cycles", 0x9: "I-miss stall cycles", 0xA: "D-miss stall cycles",
    0xB: "taken branches", 0xC: "D-cache write-backs", 0xD: "PC",
    0xE: "accelerator USER register (PASS / FAIL code)", 0xF: "accelerator cycles for one matrix",
}
SW_LABEL = {15: "FULL\nspeed", 14: "SLOW", 13: "1 Hz", 12: "PC on\nLEDs", 4: "HEX",
            3: "adds\n8", 2: "adds\n4", 1: "adds\n2", 0: "adds\n1"}
EVENT_LEDS = ("LED15 taken · LED14 predicted taken · LED13 mispredict · LED12 load-use stall · "
              "LED11 I-cache miss · LED10 D-cache miss · LED9–0 PC bits 11–2. "
              "LD16 green = D-cache hit, red = miss · LD17 green = branch predicted right, red = wrong.")

KINDS = {
    "sa": dict(
        title="Accelerator demo (matmul, systolic array)",
        about="Runs matmul: 46 matrices multiplied by the accelerator and by software; "
              "it writes 0x600D if all results are equal. 256 B caches, 25-cycle memory.",
        expect={0xE: ("0000600d", "24589", "PASS. 00000bad (2989) would mean FAIL"),
                0xF: ("0000001d", "29", "29 cycles: 1 clear + 12 compute + 16 copy")},
        presets=[
            ("1. PASS code", {15, 4, 3, 2, 1},
             "All switches down, press CPU_RESETN. Then set the switches shown: full speed, hex, and display choice E (SW3, SW2, SW1 up)."),
            ("2. Accelerator cycles", {15, 4, 3, 2, 1, 0}, "Same, but display choice F: all four of SW3–SW0 up."),
            ("3. PASS code in decimal", {15, 3, 2, 1}, "SW4 down: the display is in decimal."),
            ("4. CPU is running", {15, 4, 0},
             "Display choice 1 (only SW0 up): instructions committed. The number keeps rising: the program restarts after it ends."),
            ("5. Watch the accelerator, 8 Hz", {14, 12, 3, 2, 1, 0},
             "Set the switches shown (slow 8 Hz, PC on the LEDs, decimal, display choice F), then press CPU_RESETN. "
             "Wait ~1 min 45 s: the display counts 1 … 29 in ~3.6 s. Then SW15 up and choice E: 600d."),
            ("6. Step through the 29 cycles", {12, 3, 2, 1, 0},
             "Run check 5 until the display shows 1, then put SW14 down (step mode). Each BTNC press = one tick: "
             "the display goes 2, 3 … 29 and stops."),
            ("7. PC on the LEDs, 1 Hz", {14, 13, 12},
             "Press CPU_RESETN. LED15–0 show the PC, one clock per second. matmul needs ~213,000 cycles, "
             "so you only see its start."),
            ("8. Step with BTNC", {12, 4, 3, 2, 0},
             "Step mode: each BTNC press is one clock. LEDs and display (choice D: SW3, SW2, SW0 up) show the PC."),
        ]),
    "demo": dict(
        title="Main board demo (bsort, caches, branch prediction)",
        about="Bubble sort of 200 numbers with 256 B caches and 25-cycle memory, so misses are easy to see.",
        expect={},
        presets=[
            ("1. Step: the pipeline fills", {0},
             "All down except SW0 (display choice 1: instructions). Press CPU_RESETN, then BTNC: the count stays 0 "
             "until press 9, one press per stage (about 30 presses more per I-cache miss)."),
            ("2. Slow mode, 8 Hz", {14},
             "LED9–0 count through the code. The first D-cache miss keeps LED10 and red LD16 on for about 4 s. "
             "LD17 flashes green on predicted loop branches, red at loop exits."),
            ("3. Full speed", {15}, "bsort runs in about 4.8 ms and restarts forever; the counters race."),
            ("4. Freeze and read", {4},
             "SW15 back down: the CPU stops. Change SW3–SW0 (see the Display choices tab) to read each counter: "
             "CPI ≈ 3.6, prediction ≈ 84 %, D-cache miss rate ≈ 7 %."),
        ]),
    # any other program built with make bit-<name>: checks that work for every program
    # (each program ends by jumping to address 0, so it restarts forever)
    "other": dict(
        title="Program bitstream",
        about="One of our programs on the 8-stage pipeline (built with make bit-<name>). "
              "The program ends by jumping to address 0, so it restarts forever.",
        expect={},
        presets=[
            ("1. Step: the pipeline fills", {0},
             "All down except SW0 (display choice 1: instructions). Press CPU_RESETN, then BTNC once per clock: "
             "the count stays 0 while the first instruction moves through the 8 stages "
             "(about 30 presses more for each I-cache miss in a cache build)."),
            ("2. PC on the LEDs, 1 Hz", {14, 13, 12},
             "Press CPU_RESETN. LED15–0 show the PC in binary, one clock per second: watch it step by 4, "
             "jump at branches and go back to 0 when the program restarts."),
            ("3. Step, PC on the display", {12, 4, 3, 2, 0},
             "Step mode, display choice D (SW3, SW2, SW0 up) in hex: each BTNC press is one clock and the "
             "display shows the PC."),
            ("4. Slow mode, 8 Hz: events", {14},
             "LED9–0 follow the PC; LED15–10 light on taken branches, mispredicts, load-use stalls and cache "
             "misses; LD16 / LD17 green or red for cache hits and branch guesses."),
            ("5. Full speed: instructions", {15, 0},
             "SW15 up: 100 MHz. Display choice 1 (only SW0 up): the instruction count races upwards."),
            ("6. Freeze and read counters", {4},
             "SW15 back down: the CPU stops. Change SW3–SW0 (see the Display choices tab) to read each "
             "counter in hex: 0 cycles, 1 instructions, 3 mispredicts, 5 I-cache misses, 7 D-cache misses."),
        ]),
}


# ------------------------------------------------------------------ the same, in simple words
ABOUT_PLAIN = {
    "sa": "The board does 46 multiplications of small number tables (4×4 matrices). Each one is done twice: "
          "by our new multiplying hardware (the accelerator) and by an ordinary program. If both always get "
          "the same answer, the display shows 600d, which reads like “GOOD”.",
    "demo": "The board sorts 200 numbers into order, again and again. The counters on the display show how "
            "the processor spent its time: work done, wrong guesses, and waiting for memory.",
    "other": "The board runs one of our test programs, again and again. Pick a check on the left to watch "
             "the processor step through it, or let it run and read the counters on the display.",
}
SEE = {  # one entry per preset in KINDS: what you will see, in simple words
    "sa": [
        "The display shows 0000600d. That is the “GOOD” code: the hardware got exactly the same answers as "
        "the software for all 46 multiplications. If it ever shows 00000bad, an answer was wrong.",
        "The display shows 0000001d. 1d is 29 written in base 16: the accelerator needs only 29 clock ticks "
        "for one whole 4×4 multiplication. The ordinary program needs thousands.",
        "The same “GOOD” code as an ordinary number: 24589. (600d in base 16 is 24589.)",
        "The display shows how many instructions the processor has finished. The number keeps going up, "
        "because the program starts again every time it ends. So the processor is alive and working.",
        "For about 1 min 45 s the display shows 0: the processor is preparing two number tables and "
        "handing them to the accelerator. Then the display counts 1, 2, 3 … 29 in about 3.6 seconds: that "
        "is the accelerator doing the whole multiplication (1–12: numbers flow through its 16 small "
        "multipliers, 13–28: the 16 answers come out one per tick, 29: done). Meanwhile the PC LEDs stop "
        "wandering and flicker between 0x8C, 0x90 and 0x94 (LED7 stays on): the processor is just asking "
        "“are you done yet?” in a 3-instruction loop. Afterwards the processor checks the same "
        "multiplication in software, which takes about 12 minutes at this speed, so put SW15 up to finish.",
        "Nothing moves until you press the middle button (BTNC). Each press is one tick of the clock: the "
        "display goes up by one, so you can explain the accelerator's work step by step. The PC LEDs stay "
        "in the 3-instruction waiting loop (0x8C, 0x90, 0x94) the whole time. At 29 it is done; the next "
        "presses move the PC out of the loop to copy the 16 answers.",
        "The 16 LEDs show, as a binary number, where the processor is in the program, changing once a "
        "second. The program is long, so you only see its first steps.",
        "Nothing moves until you press the middle button (BTNC). Each press moves the processor one step, "
        "and the display shows where it is now in the program.",
    ],
    "demo": [
        "Press the middle button (BTNC) again and again. For the first 8 presses the count stays 0: the "
        "first instruction is still moving through the 8 stages of the processor, like a car on an "
        "assembly line. On press 9 it comes out, finished, and the count becomes 1.",
        "The LEDs flicker as the processor moves through the program. When a red light stays on for a few "
        "seconds, the processor is waiting for data from the slow main memory.",
        "The program now runs millions of steps per second, too fast to see. It finishes in about 5 "
        "thousandths of a second and starts again, so the numbers race upwards.",
        "The processor is paused. Change SW3–SW0 (see the Display choices tab) to read the different counters, for example how many "
        "instructions were done and how often the processor guessed wrong.",
    ],
    "other": [
        "Press the middle button (BTNC) again and again. At first the count stays 0: the first instruction "
        "is still moving through the 8 stages of the processor, like a car on an assembly line (and, in a "
        "cache build, waiting for the program to arrive from slow memory). Then it comes out and the count "
        "starts going up.",
        "The 16 LEDs show, as a binary number, where the processor is in the program, changing once a "
        "second. Short programs come back to 0 quickly and start again.",
        "Nothing moves until you press the middle button (BTNC). Each press moves the processor one step, "
        "and the display shows where it is now in the program.",
        "The LEDs flicker as the processor moves through the program. The left LEDs and the two colour LEDs "
        "flash when it jumps, guesses wrong or has to wait for memory.",
        "The program now runs millions of steps per second, too fast to see, and restarts every time it "
        "ends, so the number of finished instructions races upwards.",
        "The processor is paused. Change SW3–SW0 (see the Display choices tab) to read the different "
        "counters, for example how many instructions were done and how often the processor guessed wrong.",
    ],
}
SELECT_PLAIN = {
    0x0: "how many clock ticks have passed. One tick is one step of the processor.",
    0x1: "how many instructions the processor has finished.",
    0x2: "how many decisions (if, loop, jump) the program has met.",
    0x3: "how many times the processor guessed a decision wrong and had to throw work away.",
    0x4: "how many times it fetched an instruction from its small fast memory (the cache).",
    0x5: "how many times the instruction was not in the fast memory, so it had to fetch it from slow memory.",
    0x6: "how many times the program read or wrote data in its small fast data memory.",
    0x7: "how many times the data was not there, so it had to wait for the slow memory.",
    0x8: "clock ticks lost because an instruction waited for a number still being read from memory.",
    0x9: "clock ticks lost waiting for instructions from slow memory.",
    0xA: "clock ticks lost waiting for data from slow memory.",
    0xB: "how many decisions actually jumped, for example back to the start of a loop.",
    0xC: "how many times changed data was copied from the fast memory back to the slow memory.",
    0xD: "where the processor is in the program right now (the address of the instruction).",
    0xE: "the accelerator's test result: 600d (“GOOD”) = all answers right, bad = an answer was wrong.",
    0xF: "how many clock ticks the accelerator needed for one 4×4 multiplication.",
}


SHOWS = {  # short, simple names for the table of display choices
    0x0: "clock ticks", 0x1: "instructions finished", 0x2: "decisions (branches)", 0x3: "wrong guesses",
    0x4: "instruction-cache uses", 0x5: "instruction-cache misses", 0x6: "data-cache uses",
    0x7: "data-cache misses", 0x8: "waits for a value being loaded", 0x9: "waits for instructions",
    0xA: "waits for data", 0xB: "jumps actually taken", 0xC: "data copied back to slow memory",
    0xD: "where the processor is (PC)", 0xE: "accelerator result (600d = GOOD)", 0xF: "accelerator cycles (29)",
}


def up_names(n):
    return [f"SW{b}" for b in (3, 2, 1, 0) if n >> b & 1]


def selector(sw):
    """'SW3 + SW2 + SW1 up = 8 + 4 + 2 = 14 = E -> ...' for the current switches."""
    n = sum(1 << b for b in range(4) if b in sw)
    names = up_names(n)
    if not names:
        return n, "Display selector (SW3–SW0): all four down = 0 → the display shows " + SHOWS[0]
    vals = " + ".join(str(1 << b) for b in (3, 2, 1, 0) if n >> b & 1)
    total = f"{vals} = {n}" if len(names) > 1 else f"{n}"
    letter = f" = letter {n:X}" if n >= 10 else ""
    return n, (f"Display selector (SW3–SW0): {' + '.join(names)} up = {total}{letter}"
               f" → the display shows {SHOWS[n]}")


def plain(sw, kind):
    """The switch setting in simple words."""
    if 15 in sw:
        clock = ("Full speed: 100 million steps per second, far too fast to watch. "
                 "Numbers on the display jump straight to big values.")
    elif 14 in sw:
        clock = ("Slow: one step every second, slow enough to follow." if 13 in sw
                 else "Slow: 8 steps per second, slow enough to watch the LEDs change.")
    else:
        clock = "Paused: the processor only moves one step each time you press the middle button (BTNC)."
    sel = sum(1 << b for b in range(4) if b in sw)
    disp = "The display shows " + SELECT_PLAIN[sel]
    if sel >= 0xE and kind != "sa":
        disp = "The display shows 0: that setting is only used by the accelerator bitstream."
    disp += (" Numbers are in base 16 (digits 0–9, then a–f)." if 4 in sw
             else " Numbers are ordinary decimal numbers.")
    if 12 in sw:
        leds = "The 16 small LEDs show where the processor is in the program, as a binary number (light on = 1)."
    else:
        leds = ("The right-hand LEDs (0–9) show roughly where the processor is in the program. The left-hand "
                "LEDs (10–15) light up when something special happens: a jump, a wrong guess, or a wait. "
                "The two colour LEDs: green means things went well (data found quickly, guess right), "
                "red means the processor had to wait or guessed wrong.")
        if 15 in sw:
            leds += " At full speed this happens so often that these LEDs look always on or just glow."
    return f"Speed:  {clock}\nScreen: {disp}\nLights: {leds}"


def kind_of(path):
    # bitstreams are named after their program (make bit-matmul -> matmul.bit); matmul and bsort
    # have their own guided checks (riscv8_sa / riscv8_demo: older builds of the same two),
    # any other program gets the general switch help
    n = os.path.splitext(os.path.basename(path).lower())[0]
    return "sa" if n in ("matmul", "riscv8_sa") else \
           "demo" if n in ("bsort", "riscv8_demo") else "other"


def find_bitstreams():
    seen, out = set(), []
    for pat in ("bitstreams/*.bit", "build/fpga/*.bit", "fpga/*.bit"):
        for p in sorted(glob.glob(os.path.join(ROOT, pat))):
            p = os.path.normpath(p)
            if p not in seen:
                seen.add(p); out.append(p)
    return out


def describe(sw, kind):
    """Explain a switch setting (set of switch numbers that are up)."""
    if 15 in sw:
        clock = "FULL SPEED: 100 MHz."
    elif 14 in sw:
        clock = "SLOW: " + ("1 Hz (one clock per second)." if 13 in sw else "8 Hz.")
    else:
        clock = "STEP: one clock per BTNC press. The CPU does not run by itself."
    sel = sum(1 << b for b in range(4) if b in sw)
    fmt = "hex" if 4 in sw else "decimal"
    disp = f"SW3–0 = {sel:X}: {SELECT[sel]}, in {fmt}."
    ex = KINDS[kind]["expect"].get(sel)
    if ex:
        disp += f"\nShould show: {ex[0] if 4 in sw else ex[1]}  ({ex[2]})"
    elif sel >= 0xE:
        disp += ("\nThis build has no accelerator, so it shows 0." if kind == "demo"
                 else "\nOnly builds with the accelerator use this; other programs show 0.")
    leds = ("LED15–0 = PC bits 15–0." if 12 in sw else EVENT_LEDS)
    if 15 in sw and 12 not in sw:
        leds += "\nAt full speed each event LED stays on ~20 ms, so busy ones look steadily lit and the PC LEDs just glow."
    return f"Clock:   {clock}\nDisplay: {disp}\nLEDs:    {leds}"


# ------------------------------------------------------------------ Vivado
TCL = r"""
proc done {msg code} { puts "UI_RESULT $msg"; catch {close_hw_manager}; exit $code }
proc done_pin {dev} {
    catch {refresh_hw_device -update_hw_probes false $dev}
    foreach p {REGISTER.CONFIG_STATUS.BIT14_DONE_PIN REGISTER.IR.BIT5_DONE} {
        if {![catch {get_property $p $dev} v] && $v ne ""} { return $v }
    }
    return "?"
}
if {[catch {open_hw_manager; connect_hw_server -allow_non_jtag} e]} { done "NO_SERVER $e" 1 }
set targets [get_hw_targets -quiet]
if {[llength $targets] == 0} { done "NO_BOARD" 1 }
if {[catch {open_hw_target [lindex $targets 0]} e]} { done "NO_BOARD $e" 1 }
set devs [get_hw_devices -quiet xc7a100t*]
if {[llength $devs] == 0} { done "NO_DEVICE [get_hw_devices -quiet]" 1 }
set dev [lindex $devs 0]
current_hw_device $dev
set bit {%BIT%}
if {$bit eq ""} { done "FOUND $dev DONE=[done_pin $dev]" 0 }
set_property PROBES.FILE {} $dev
set_property FULL_PROBES.FILE {} $dev
set_property PROGRAM.FILE $bit $dev
if {[catch {program_hw_devices $dev} e]} { done "PROGRAM_FAILED $e" 1 }
done "PROGRAMMED $dev DONE=[done_pin $dev]" 0
"""


def run_vivado(bit, out):
    """Run the Tcl above (bit = "" only checks the connection). out(line) gets every line.
    Returns the UI_RESULT text."""
    if not os.path.exists(VIVADO):
        out(f"Vivado not found at {VIVADO}. Set VIVADO_BIN."); return "NO_VIVADO"
    work = tempfile.mkdtemp(prefix="board_ui_")          # no spaces: vivado.bat mangles them
    tcl = os.path.join(work, "prog.tcl")
    open(tcl, "w").write(TCL.replace("%BIT%", bit.replace("\\", "/")))
    cmd = [VIVADO, "-mode", "batch", "-nojournal", "-nolog", "-notrace", "-source", tcl]
    p = subprocess.Popen(cmd, cwd=work, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                         errors="replace", creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
    result = "NO_RESULT"
    for line in p.stdout:
        line = line.rstrip()
        if line.startswith("UI_RESULT "):
            result = line[10:]
        if line:
            out(line)
    p.wait()
    return result


LAST_FILE = os.path.join(ROOT, "build", "board_ui_last.json")   # build/ is not in git


def usb_board():
    """True if a Digilent board (FTDI chip, USB VID 0403 PID 6010) is plugged in, None if unknown."""
    if os.name != "nt":
        return None
    q = ("Get-CimInstance Win32_PnPEntity -Filter \"DeviceID LIKE 'USB%VID[_]0403&PID[_]6010%'\" "
         "| Measure-Object | Select-Object -ExpandProperty Count")
    try:
        r = subprocess.run(["powershell", "-NoProfile", "-NonInteractive", "-Command", q],
                           capture_output=True, text=True, timeout=15,
                           creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
        return int(r.stdout.strip() or 0) > 0
    except Exception:
        return None


def load_last():
    try:
        return json.load(open(LAST_FILE))
    except Exception:
        return None


def save_last(bit):
    try:
        os.makedirs(os.path.dirname(LAST_FILE), exist_ok=True)
        json.dump(dict(bit=bit, at=time.time()), open(LAST_FILE, "w"))
    except Exception:
        pass


def done_of(result):
    """'1', '0' or '?' from a FOUND/PROGRAMMED result."""
    for w in result.split():
        if w.startswith("DONE="):
            return w[5:]
    return "?"


def explain(result):
    if "locked by another hw_server" in result:
        return ("The board is connected but in use by another Vivado (its Hardware Manager is open). "
                "Close the hardware target there, or close that Vivado, then try again.")
    if "no active target" in result:
        result = "NO_BOARD"
    k = result.split(" ")[0]
    return {"FOUND": "Board found: " + result.split()[1] if len(result.split()) > 1 else "Board found.",
            "PROGRAMMED": "Programmed. Set all switches down and press CPU_RESETN, then follow the steps.",
            "NO_BOARD": "No board found. Check the USB cable (the PROG/UART port) and that the board is on.",
            "NO_DEVICE": "A JTAG target was found, but not the Artix-7 100T.",
            "NO_SERVER": "Vivado could not start its hardware server.",
            "PROGRAM_FAILED": "Programming failed: " + result[15:],
            "NO_VIVADO": "Vivado not found."}.get(k, "Vivado stopped without a result (see the log).")


# ------------------------------------------------------------------ window
def gui():
    import tkinter as tk
    from tkinter import filedialog, ttk

    try:                                   # sharp text on scaled Windows displays
        import ctypes
        ctypes.windll.shcore.SetProcessDpiAwareness(1)
    except Exception:
        pass
    root = tk.Tk()
    root.title("Nexys A7 board helper · RISC-V 8-stage")
    k = root.winfo_fpixels("1i") / 96     # 1.0 at 100 % display scaling
    root.geometry(f"{int(1060 * k)}x{int(760 * k)}")
    root.minsize(int(900 * k), int(640 * k))
    state_k = k
    BG, CARD, INK, MUTED, BLUE, ON, OFF = "#f6f5f1", "#ffffff", "#23221f", "#6b6963", "#1c4f8f", "#d9622b", "#c9c6bd"
    root.configure(bg=BG)
    st = ttk.Style(); st.theme_use("clam")
    st.configure("TFrame", background=BG)
    st.configure("TLabel", background=BG, foreground=INK, font=("Segoe UI", 10))
    st.configure("H.TLabel", font=("Segoe UI", 12, "bold"), foreground=BLUE)
    st.configure("M.TLabel", foreground=MUTED, font=("Segoe UI", 9))
    st.configure("TButton", font=("Segoe UI", 10), padding=6)
    st.configure("Go.TButton", font=("Segoe UI", 10, "bold"))

    state = dict(sw=set(), kind="other", busy=False, preset=None)
    q = queue.Queue()

    # --- top: bitstream and actions
    top = ttk.Frame(root, padding=(12, 10)); top.pack(fill="x")
    ttk.Label(top, text="Bitstream", style="H.TLabel").grid(row=0, column=0, sticky="w")
    bits = find_bitstreams()
    combo = ttk.Combobox(top, values=bits, width=78, state="readonly")
    combo.grid(row=0, column=1, padx=8, sticky="we")
    top.columnconfigure(1, weight=1)
    info = ttk.Label(top, text="", style="M.TLabel"); info.grid(row=1, column=1, sticky="w", padx=8)

    def browse():
        p = filedialog.askopenfilename(initialdir=ROOT, filetypes=[("Bitstream", "*.bit")])
        if p:
            p = os.path.normpath(p)
            if p not in combo["values"]:
                combo["values"] = list(combo["values"]) + [p]
            combo.set(p); pick()

    ttk.Button(top, text="Browse…", command=browse).grid(row=0, column=2)
    b_check = ttk.Button(top, text="Check board", command=lambda: start(""))
    b_check.grid(row=0, column=3, padx=(8, 0))
    b_prog = ttk.Button(top, text="Program board", style="Go.TButton", command=lambda: start(combo.get()))
    b_prog.grid(row=0, column=4, padx=(8, 0))

    # --- board status: three lamps
    sbar = tk.Frame(root, bg=CARD, highlightthickness=1, highlightbackground=OFF)
    sbar.pack(fill="x", padx=12, pady=(0, 8))
    lamps = {}
    for i, (key, head) in enumerate((("usb", "USB cable"), ("jtag", "Vivado sees the board"),
                                     ("prog", "What is on the board"))):
        f = tk.Frame(sbar, bg=CARD); f.grid(row=0, column=i, sticky="nw", padx=10, pady=6)
        sbar.columnconfigure(i, weight=1, uniform="lamp")
        d = int(14 * k)
        c = tk.Canvas(f, width=d + 2, height=d + 2, bg=CARD, highlightthickness=0)
        c.grid(row=0, column=0, rowspan=2, sticky="n", pady=(2, 0))
        dot = c.create_oval(1, 1, d, d, fill=OFF, outline="")
        tk.Label(f, text=head, bg=CARD, fg=MUTED, font=("Segoe UI", 9)).grid(row=0, column=1, sticky="w", padx=(6, 0))
        t = tk.Label(f, text="…", bg=CARD, fg=INK, font=("Segoe UI", 10, "bold"), justify="left", anchor="w")
        t.grid(row=1, column=1, sticky="w", padx=(6, 0))
        lamps[key] = (c, dot, t)
    GREEN, RED, AMBER = "#2e8b3d", "#c0392b", "#d99a1e"
    status = tk.Label(sbar, text="Ready.", bg=CARD, fg=MUTED, font=("Segoe UI", 9), justify="left", anchor="w")
    status.grid(row=1, column=0, columnspan=3, sticky="we", padx=10, pady=(0, 6))

    def lamp(key, colour, text):
        c, dot, t = lamps[key]
        c.itemconfigure(dot, fill=colour); t.configure(text=text)

    def lamp_wrap(e=None):
        w = max(160, sbar.winfo_width() // 3 - int(40 * k))
        for _, _, t in lamps.values():
            t.configure(wraplength=w)
        status.configure(wraplength=max(300, sbar.winfo_width() - int(30 * k)))
    sbar.bind("<Configure>", lamp_wrap)

    board = dict(usb=None, jtag=None, done="?", bit=None, at=None, checked=False)
    last = load_last()
    if last:
        board["bit"], board["at"] = last.get("bit"), last.get("at")

    def show_board():
        u = board["usb"]
        lamp("usb", GREEN if u else RED if u is False else OFF,
             "Plugged in and switched on" if u else
             "No board found: plug the USB cable into the PROG/UART port and switch the board on" if u is False
             else "Checking…")
        j = board["jtag"]
        if state["busy"]:
            lamp("jtag", AMBER, "Asking Vivado… (takes ~30 s)")
        elif j is None:
            lamp("jtag", OFF, "Not asked yet: click “Check board”")
        elif j == "ok":
            lamp("jtag", GREEN, "Yes, it can be programmed")
        elif j == "busy":
            lamp("jtag", RED, "In use by another Vivado (close its Hardware Manager)")
        else:
            lamp("jtag", RED, "No (see the message on the right)")
        name = os.path.basename(board["bit"]) if board["bit"] else None
        when = time.strftime("%d %b %H:%M", time.localtime(board["at"])) if board["at"] else ""
        sel = combo.get()
        if u is False:
            lamp("prog", OFF, "Nothing: no board is connected")
        elif board["checked"] and board["done"] == "0":
            lamp("prog", RED, "Nothing: the FPGA is empty. Click “Program board”")
        elif name and board["checked"] and board["done"] in ("1", "?"):
            other = sel and os.path.normcase(sel) != os.path.normcase(board["bit"])
            lamp("prog", AMBER if other else GREEN,
                 f"{name} (programmed {when})" +
                 (f"\nNot the one selected above ({os.path.basename(sel)})" if other else ""))
        elif board["checked"] and board["done"] in ("1", "?"):
            lamp("prog", AMBER, "A design is loaded, but not by this app, so its name is unknown"
                 if board["done"] == "1" else "Unknown: program it from here to be sure")
        elif name:
            lamp("prog", AMBER, f"Last programmed: {name} ({when})\n"
                                "Click “Check board” to confirm it is still loaded")
        else:
            lamp("prog", OFF, "Unknown: click “Check board”")

    def usb_loop():
        while True:
            r = usb_board()
            q.put(("usb", r))
            time.sleep(3)

    # --- middle: checks list | switches + explanation
    mid = ttk.Frame(root, padding=(12, 0)); mid.pack(fill="both", expand=True)
    left = ttk.Frame(mid); left.pack(side="left", fill="y")
    ttk.Label(left, text="Checks", style="H.TLabel").pack(anchor="w")
    lb = tk.Listbox(left, width=30, height=10, font=("Segoe UI", 10), activestyle="none", bd=0,
                    highlightthickness=1, highlightcolor=OFF, selectbackground=BLUE,
                    exportselection=False)
    lb.pack(fill="y", expand=True, pady=(4, 0))

    right = ttk.Frame(mid); right.pack(side="left", fill="both", expand=True, padx=(14, 0))
    title = ttk.Label(right, text="", style="H.TLabel"); title.pack(anchor="w")
    about = ttk.Label(right, text="", wraplength=int(700 * k), justify="left"); about.pack(anchor="w", fill="x")
    cv = tk.Canvas(right, height=int(150 * k), bg=CARD, highlightthickness=1, highlightbackground=OFF)
    cv.pack(fill="x", pady=(8, 2))
    selline = ttk.Label(right, text="", font=("Segoe UI", 10, "bold"), foreground=BLUE,
                        wraplength=int(700 * k), justify="left")

    def rewrap(e):
        for w in (about, selline):
            w.configure(wraplength=max(200, e.width - 10))

    right.bind("<Configure>", rewrap)
    selline.pack(anchor="w")
    ttk.Label(right, text="Click a switch to flip it. Orange = up. SW3–SW0 together choose what the display shows: "
                          "add the numbers under the ones that are up.", style="M.TLabel").pack(anchor="w")
    ttk.Label(right, text="What to do", style="H.TLabel").pack(anchor="w", pady=(6, 0))
    steps = tk.Text(right, height=3, wrap="word", font=("Segoe UI", 10, "bold"), bg=BG, fg=INK, bd=0)
    steps.pack(fill="x")

    tabs = ttk.Notebook(right); tabs.pack(fill="both", expand=True, pady=(6, 0))

    def box(parent, font):
        f = ttk.Frame(parent)                       # text + scrollbar, so long texts can be read
        t = tk.Text(f, wrap="word", font=font, bg=CARD, fg=INK, bd=0, padx=10, pady=8,
                    spacing1=2, spacing3=4)
        sb = ttk.Scrollbar(f, orient="vertical", command=t.yview); t.configure(yscrollcommand=sb.set)
        sb.pack(side="right", fill="y"); t.pack(side="left", fill="both", expand=True)
        t.tag_configure("h", font=("Segoe UI", 11, "bold"), foreground=BLUE)
        t.tag_configure("see", font=("Segoe UI", 11), foreground=INK)
        t.holder = f
        return t

    simple = box(tabs, ("Segoe UI", 10)); tabs.add(simple.holder, text="  In simple words  ")
    desc = box(tabs, ("Consolas", 10)); tabs.add(desc.holder, text="  Technical details  ")
    tf = ttk.Frame(tabs); tabs.add(tf, text="  Display choices (SW3–SW0)  ")
    st.configure("Treeview", rowheight=int(22 * k), font=("Segoe UI", 10))
    st.configure("Treeview.Heading", font=("Segoe UI", 10, "bold"))
    tv = ttk.Treeview(tf, columns=("up", "num", "shows"), show="headings", height=16, selectmode="browse")
    for c, t, wd in (("up", "Switches up", 200), ("num", "Adds up to", 110), ("shows", "The display shows", 380)):
        tv.heading(c, text=t); tv.column(c, width=int(wd * k), anchor="w" if c != "num" else "center")
    sb = ttk.Scrollbar(tf, orient="vertical", command=tv.yview); tv.configure(yscrollcommand=sb.set)
    sb.pack(side="right", fill="y"); tv.pack(fill="both", expand=True)
    ttk.Label(tf, text="Click a row to set those switches in the picture. Numbers 10–15 are written A–F.",
              style="M.TLabel").pack(anchor="w", pady=(4, 0))

    def fill_table():
        tv.delete(*tv.get_children())
        for n in range(16):
            shows = SHOWS[n] + (" (accelerator bitstream only, here 0)" if n >= 14 and state["kind"] != "sa" else "")
            tv.insert("", "end", iid=str(n), values=(", ".join(up_names(n)) or "none (all down)",
                                                     f"{n}" + (f" = {n:X}" if n >= 10 else ""), shows))

    def table_pick(_=None):
        if state.get("syncing") or not tv.selection():
            return
        n = int(tv.selection()[0])
        cur = sum(1 << b for b in range(4) if b in state["sw"])
        if n == cur:
            return
        state["sw"] = {b for b in state["sw"] if b > 3} | {b for b in range(4) if n >> b & 1}
        draw()

    tv.bind("<<TreeviewSelect>>", table_pick)

    # --- bottom: log
    bot = ttk.Frame(root, padding=(12, 8)); bot.pack(side="bottom", fill="x", before=mid)
    ttk.Label(bot, text="Vivado log", style="M.TLabel").pack(anchor="w")
    log = tk.Text(bot, height=5, wrap="none", font=("Consolas", 9), bg="#23221f", fg="#e8e6df", bd=0)
    log.pack(fill="x")

    def show_simple():
        K = KINDS[state["kind"]]
        i = state.get("preset")
        simple.configure(state="normal"); simple.delete("1.0", "end")
        simple.insert("end", "What you will see\n", "h")
        if i is None:
            see = ("Pick a check on the left to see what the board should show." if not state["sw"] else
                   "You set the switches yourself. What they do is explained below.")
        elif set(K["presets"][i][1]) == state["sw"]:
            see = SEE[state["kind"]][i]
        else:
            see = (f"You changed the switches, so they no longer match the check “{K['presets'][i][0]}”. "
                   "Click that check again to put them back. What your switches do now is explained below.")
        simple.insert("end", see + "\n\n", "see")
        simple.insert("end", "What these switches do\n", "h")
        simple.insert("end", plain(state["sw"], state["kind"]))
        simple.configure(state="disabled")

    def put(w, text):
        w.configure(state="normal"); w.delete("1.0", "end"); w.insert("1.0", text); w.configure(state="disabled")

    def draw():
        cv.delete("all")
        s = state_k
        w = max(cv.winfo_width(), int(640 * s))
        step = (w - 40 * s) / 16
        for i, n in enumerate(range(15, -1, -1)):
            x = 20 * s + i * step + step / 2
            used = n in SW_LABEL
            up = n in state["sw"]
            cv.create_text(x, 14 * s, text=f"SW{n}", font=("Segoe UI", 8, "bold"), fill=INK if used else OFF)
            cv.create_rectangle(x - 10 * s, 28 * s, x + 10 * s, 88 * s, outline=INK if used else OFF, width=1,
                                fill="#ece9e0", tags=f"sw{n}")
            y = (31 if up else 61) * s
            cv.create_rectangle(x - 7 * s, y, x + 7 * s, y + 24 * s, fill=ON if up else (OFF if used else "#e4e2db"),
                                outline="", tags=f"sw{n}")
            cv.create_text(x, 100 * s, text="UP" if up else "down", font=("Segoe UI", 8, "bold" if up else "normal"),
                           fill=ON if up else MUTED)
            cv.create_text(x, 124 * s, text=SW_LABEL.get(n, ""), font=("Segoe UI", 7), fill=MUTED, justify="center")
            if used:
                cv.tag_bind(f"sw{n}", "<Button-1>", lambda e, n=n: flip(n))
        put(desc, K_TECH() + describe(state["sw"], state["kind"]))
        K = KINDS[state["kind"]]
        i = state.get("preset")
        if i is None:
            put(steps, "Program the board, then pick a check on the left (or click the switches)."
                if K["presets"] else "Click the switches to see what each setting does.")
            lb.configure(selectbackground=BLUE)
        elif set(K["presets"][i][1]) == state["sw"]:
            put(steps, K["presets"][i][2])
            lb.configure(selectbackground=BLUE)
        else:
            put(steps, f"Switches changed from check “{K['presets'][i][0]}”. Set the switches on the board "
                       "like the picture, or click the check again to go back.")
            lb.configure(selectbackground=MUTED)
        show_simple()
        n, line = selector(state["sw"])
        selline.configure(text=line)
        state["syncing"] = True
        tv.selection_set(str(n)); tv.see(str(n))
        root.after_idle(lambda: state.update(syncing=False))

    def K_TECH():
        return KINDS[state["kind"]]["about"] + "\n\n"

    def flip(n):
        state["sw"] ^= {n}
        draw()

    def pick(_=None):
        p = combo.get()
        state["kind"] = kind_of(p) if p else "other"
        state["preset"] = None
        K = KINDS[state["kind"]]
        head = K["title"]
        if state["kind"] == "other" and p:                 # name the program: addition.bit -> addition
            name = os.path.splitext(os.path.basename(p))[0]
            mem = "1-cycle on-chip memory" if name.endswith("_mem0") else "256 B caches, 25-cycle memory"
            head = f"Program: {name[:-5] if name.endswith('_mem0') else name} ({mem})"
        title.configure(text=head); about.configure(text=ABOUT_PLAIN[state["kind"]])
        if p and os.path.exists(p):
            info.configure(text=f"built {time.strftime('%d %b %Y %H:%M', time.localtime(os.path.getmtime(p)))}"
                                f" · {os.path.getsize(p) / 1e6:.1f} MB")
        fill_table()
        lb.delete(0, "end")
        for name, _, _ in K["presets"]:
            lb.insert("end", name)
        state["sw"] = set()
        draw()
        show_board()

    def choose(_=None):
        sel = lb.curselection()
        if not sel:
            return
        state["preset"] = sel[0]
        state["sw"] = set(KINDS[state["kind"]]["presets"][sel[0]][1])
        draw()

    def start(bit):
        if state["busy"]:
            return
        state["busy"] = True
        b_check.state(["disabled"]); b_prog.state(["disabled"])
        status.configure(text=("Programming…" if bit else "Looking for the board…") + " (Vivado takes ~30 s to start)")
        state["target"] = bit
        show_board()
        log.configure(state="normal"); log.delete("1.0", "end")
        threading.Thread(target=lambda: q.put(("done", run_vivado(bit, lambda s: q.put(("line", s))))),
                         daemon=True).start()

    def poll():
        try:
            while True:
                k, v = q.get_nowait()
                if k == "line":
                    log.configure(state="normal"); log.insert("end", v + "\n"); log.see("end")
                elif k == "usb":
                    was = board["usb"]
                    board["usb"] = v
                    if was and v is False:          # unplugged or switched off: the FPGA forgets its design
                        board["checked"], board["done"], board["jtag"] = True, "0", None
                    show_board()
                else:
                    state["busy"] = False
                    b_check.state(["!disabled"]); b_prog.state(["!disabled"])
                    status.configure(text=explain(v))
                    log.configure(state="disabled")
                    w = v.split(" ")[0]
                    if w in ("FOUND", "PROGRAMMED"):
                        board["jtag"], board["checked"], board["done"] = "ok", True, done_of(v)
                        if w == "PROGRAMMED":
                            board["usb"] = True
                            board["bit"], board["at"] = state["target"], time.time()
                            if board["done"] == "?":
                                board["done"] = "1"
                            save_last(board["bit"])
                    elif "locked by another hw_server" in v:
                        board["jtag"] = "busy"
                    else:
                        board["jtag"] = "no"
                    show_board()
        except queue.Empty:
            pass
        root.after(100, poll)

    combo.bind("<<ComboboxSelected>>", pick)
    lb.bind("<<ListboxSelect>>", choose)
    lb.bind("<ButtonRelease-1>", choose)
    cv.bind("<Configure>", lambda e: draw())
    pref = [b for b in bits if kind_of(b) == "sa"]
    if bits:
        combo.set((pref or bits)[0])
    pick()
    threading.Thread(target=usb_loop, daemon=True).start()
    poll()
    root.mainloop()


if __name__ == "__main__":
    if len(sys.argv) >= 2 and sys.argv[1] in ("--check", "--program"):
        bit = os.path.abspath(sys.argv[2]) if sys.argv[1] == "--program" and len(sys.argv) > 2 else ""
        if sys.argv[1] == "--program" and not os.path.exists(bit):
            sys.exit("bitstream not found")
        r = run_vivado(bit, lambda s: print(s, flush=True))
        print(explain(r))
        sys.exit(0 if r.startswith(("FOUND", "PROGRAMMED")) else 1)
    gui()
