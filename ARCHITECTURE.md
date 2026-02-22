# System Architecture & Pipeline

**Elephant Tracks 3 (ET3) with Merlin Algorithm for Garbage Collection vs Explicit Memory Management Analysis**

This document describes the complete system architecture and experimental pipeline for comparing garbage collection with explicit memory management using the Hertz-Berger methodology.

---

## Table of Contents

1. [System Overview](#system-overview)
2. [Architecture Components](#architecture-components)
3. [Complete Pipeline](#complete-pipeline)
4. [Phase 1: Oracle Generation](#phase-1-oracle-generation)
5. [Phase 2: Oracle-Guided Execution](#phase-2-oracle-guided-execution)
6. [Phase 3: Microarchitecture Analysis](#phase-3-microarchitecture-analysis)
7. [Data Flow](#data-flow)
8. [Directory Structure](#directory-structure)
9. [Key Technologies](#key-technologies)

---

## System Overview

### Research Goal

**Compare garbage collection (GC) vs explicit memory management (malloc/free) performance** to answer:
- How much memory overhead does GC require to match explicit memory management?
- What are the microarchitectural differences (cache behavior, TLB misses, memory bandwidth)?
- Can we quantify the "5x memory overhead" claim from Hertz & Berger (OOPSLA 2005)?

### Three-Phase Approach

```
┌─────────────────────────────────────────────────────────────────────┐
│                        PHASE 1: ORACLE GENERATION                   │
│  Run Java → Trace allocations → Compute death times → Build oracle  │
└────────────────────────────────┬────────────────────────────────────┘
                                 │
                                 ▼
┌─────────────────────────────────────────────────────────────────────┐
│                   PHASE 2: ORACLE-GUIDED EXECUTION                  │
│  Run Java with JVMTI agent → Consult oracle → malloc/free objects  │
└────────────────────────────────┬────────────────────────────────────┘
                                 │
                                 ▼
┌─────────────────────────────────────────────────────────────────────┐
│                  PHASE 3: MICROARCHITECTURE ANALYSIS                │
│  Run both in gem5 → Compare cycles, cache, TLB → Generate graphs   │
└─────────────────────────────────────────────────────────────────────┘
```

---

## Architecture Components

### 1. ElephantTracks 3 (ET3) - Tracing Agent

**Location**: `javassist-inst/et2-instrumenter/`

**Technology**: Java agent using Javassist bytecode instrumentation

**Purpose**: Instrument Java programs to record runtime events

**What it traces**:
- **M** - Method entry (with receiver object)
- **E** - Method exit
- **N** - Object allocation (new Object)
- **A** - Array allocation (new Type[])
- **U** - Field update (object.field = value)
- **W** - Field read/witness (object.field access)

**Key files**:
- `ETProxy.java` - Main instrumentation callbacks
- `InstrumentClass.java` - Bytecode rewriting logic
- `MerlinDeathTracker.java` - Offline death tracking

**Output**: 
- `trace` - Sequential event log
- `classs.list`, `fields.list`, `methods.list` - Metadata

**Logical Clock**: Increments at method entry/exit (M/E records) to provide temporal ordering

---

### 2. Merlin Algorithm - Death Time Computation

**Location**: `simulator/`

**Technology**: C++ offline simulator

**Purpose**: Compute when objects become unreachable (die)

**Algorithm** (Hertz et al., PLDI 2003):
1. Maintain object graph from trace events
2. Track last-use timestamps for each object
3. Detect when objects become unreachable
4. Output death time = last timestamp when object was referenced

**Key insight**: Uses trace to reconstruct object graph and compute death times **without running GC**

**Input**: 
- ET3 trace file
- Metadata (classes, fields, methods)

**Output**:
- `simulator_output.log` with death records:
  ```
  D <object-id> at time <timestamp> (size: <bytes> bytes, type: <classname>)
  ```

**Example**:
```
D 1535128843 at time 4 (size: 24 bytes, type: java.lang.String)
D 1836778768 at time 8 (size: 16 bytes, type: java.lang.Object)
```

---

### 3. Oracle Builder - Event Stream Construction

**Location**: `python_scripts/`

**Technology**: Python scripts

**Purpose**: Combine allocations + deaths into temporal event stream

**Scripts**:
- `build_oracle.py` - Main oracle builder
- `build_true_oracle.py` - Simplified version
- `oracle_to_csv.py` - Convert to CSV format

**Input**:
- ET3 trace (allocations)
- Merlin simulator output (deaths)

**Output**: Oracle event stream
```
t0: alloc(id=1535128843, size=24, site=62, thread=1950409828)
t1: alloc(id=1836778768, size=16, site=45, thread=1950409828)
t4: free(id=1535128843, size=24)
t8: free(id=1836778768, size=16)
```

**Use case**: Provides ground truth for when objects should be freed

---

### 4. Hertz-Berger JVMTI Agent - Oracle-Guided Execution

**Location**: `hertz-berger-agent/`

**Technology**: C++ JVMTI agent (native JVM interface)

**Purpose**: Replace Java GC with explicit malloc/free using oracle

**How it works**:
1. Load oracle at JVM startup
2. Intercept **every** allocation via `VMObjectAlloc` JVMTI event
3. **Before each allocation**:
   - Increment logical clock
   - Consult oracle: which objects died by this time?
   - Call `free()` on dead objects
4. Allocate new object with `malloc()`
5. Track allocation in hashmap

**Key insight**: Follows **actual program execution**, not trace replay!

**Files**:
- `HertzBergerAgent.cc` - Main JVMTI implementation (~450 lines)
- `Makefile` - Cross-platform build
- `README.md` - Documentation

**Output**: Statistics on allocations, frees, memory usage

---

### 5. gem5 Simulator - Microarchitecture Analysis

**Location**: External (gem5 installation)

**Technology**: Cycle-accurate CPU simulator

**Purpose**: Measure microarchitectural behavior (cycles, cache, TLB)

**What it measures**:
- `system.cpu.numCycles` - Total simulated cycles
- `system.cpu.dcache.miss_rate` - L1 data cache miss rate
- `system.cpu.l2cache.miss_rate` - L2 cache miss rate
- `system.cpu.dtb.miss_rate` - Data TLB miss rate
- Memory bandwidth and latency

**Configurations**:
- CPU: TimingSimpleCPU (in-order, timing-accurate)
- Caches: L1-D (64KB), L1-I (32KB), L2 (2MB)
- Memory: DDR3 1600MHz

**Use case**: Compare explicit vs GC at microarchitecture level

---

## Complete Pipeline

### Overview

```
┌──────────────┐
│ Java Program │
│ (Benchmark)  │
└──────┬───────┘
       │
       ├─────────────────────────────────────────────────────────────┐
       │                                                             │
       ▼ PHASE 1: ORACLE GENERATION                                 │
┌──────────────────┐                                                │
│ ElephantTracks 3 │                                                │
│ (Java Agent)     │                                                │
└──────┬───────────┘                                                │
       │                                                             │
       ▼                                                             │
┌──────────────────┐                                                │
│ trace            │ ← M, E, N, A, U, W records                     │
│ + metadata       │                                                │
└──────┬───────────┘                                                │
       │                                                             │
       ▼                                                             │
┌──────────────────┐                                                │
│ Merlin Simulator │                                                │
│ (C++ offline)    │                                                │
└──────┬───────────┘                                                │
       │                                                             │
       ▼                                                             │
┌──────────────────┐                                                │
│ Death Records    │ ← D records with timestamps                    │
│ (oracle)         │                                                │
└──────┬───────────┘                                                │
       │                                                             │
       │                                                             │
       ├─────────────────────────────────────────────────────────────┤
       │                                                             │
       ▼ PHASE 2: ORACLE-GUIDED EXECUTION                           │
┌──────────────────┐                                                │
│ JVMTI Agent      │ ← Loads oracle                                 │
│ (Hertz-Berger)   │                                                │
└──────┬───────────┘                                                │
       │                                                             │
       ▼                                                             │
┌──────────────────┐                                                │
│ Run Java Program │                                                │
│ with Agent       │ ← malloc/free instead of GC                    │
└──────┬───────────┘                                                │
       │                                                             │
       ▼                                                             │
┌──────────────────┐                                                │
│ Explicit Memory  │                                                │
│ Management Stats │                                                │
└──────┬───────────┘                                                │
       │                                                             │
       │                                                             │
       ├─────────────────────────────────────────────────────────────┤
       │                                                             │
       ▼ PHASE 3: MICROARCHITECTURE ANALYSIS                        │
┌──────────────────┐         ┌──────────────────┐                  │
│ gem5 + Explicit  │         │ gem5 + GC        │                  │
│ (with agent)     │         │ (without agent)  │                  │
└──────┬───────────┘         └──────┬───────────┘                  │
       │                            │                               │
       ▼                            ▼                               │
┌──────────────────┐         ┌──────────────────┐                  │
│ stats.txt        │         │ stats.txt        │                  │
│ (explicit)       │         │ (GC)             │                  │
└──────┬───────────┘         └──────┬───────────┘                  │
       │                            │                               │
       └────────────┬───────────────┘                               │
                    │                                               │
                    ▼                                               │
           ┌──────────────────┐                                    │
           │ Analysis Scripts │                                    │
           │ (Python)         │                                    │
           └──────┬───────────┘                                    │
                  │                                                 │
                  ▼                                                 │
           ┌──────────────────┐                                    │
           │ Hertz-Berger     │                                    │
           │ Comparison Graph │                                    │
           └──────────────────┘                                    │
                                                                    │
└───────────────────────────────────────────────────────────────────┘
```

---

## Phase 1: Oracle Generation

### Goal
Generate ground truth for when objects die (become unreachable)

### Steps

#### Step 1.1: Build ElephantTracks Agent

```bash
cd javassist-inst/et2-instrumenter
mvn clean package
cd ../..
```

**Output**: `instrumenter-1.0-SNAPSHOT-jar-with-dependencies.jar`

---

#### Step 1.2: Run Java Program with ET3

```bash
java -javaagent:javassist-inst/et2-instrumenter/target/instrumenter-1.0-SNAPSHOT-jar-with-dependencies.jar \
     -cp java SimpleTrace
```

**What happens**:
- ET3 instruments bytecode at class load time
- Intercepts allocations, method calls, field updates
- Writes events to `trace` file
- Generates metadata files

**Output files**:
- `trace` - Event log (M, E, N, A, U, W records)
- `classs.list` - Class ID mappings
- `fields.list` - Field ID mappings  
- `methods.list` - Method ID mappings

**Example trace**:
```
M 62 1535128843 1950409828
N 1535128843 24 15 62 0 1950409828
E 62 1950409828
M 45 1836778768 1950409828
A 1836778768 16 8 45 4 1950409828
E 45 1950409828
```

---

#### Step 1.3: Convert Metadata Format

```bash
./shell_scripts/convert_metadata.sh pipeline_results/SimpleTrace
```

**What it does**: Converts ET3 CSV format to ET2 simulator format

**Input format** (ET3):
```
java.lang.String,15
java.lang.Object,8
```

**Output format** (ET2):
```
15 java.lang.String
8 java.lang.Object
```

**Output files**:
- `classes.txt`
- `fields.txt`
- `methods.txt`

---

#### Step 1.4: Run Merlin Simulator

```bash
./shell_scripts/run_simulator.sh pipeline_results/SimpleTrace
```

**What happens**:
1. Filters trace (removes old D records, keeps M/E/N/A/U/W)
2. Runs Merlin algorithm:
   - Builds object graph from trace
   - Tracks object references
   - Detects unreachability
   - Computes death times
3. Outputs death records

**Command executed**:
```bash
cat trace_filtered | simulator/build/simulator SIM \
    classes.txt fields.txt methods.txt \
    output_base NOCYCLE NOOBJDEBUG \
    SimpleTrace main
```

**Output**: `simulator_output.log`
```
D 1535128843 at time 4 (size: 24 bytes, type: java.lang.String)
D 1836778768 at time 8 (size: 16 bytes, type: java.lang.Object)
...
```

---

#### Step 1.5: Build Oracle (Optional)

```bash
python3 python_scripts/build_oracle.py trace --output oracle.txt
```

**What it does**: Combines allocations + deaths into event stream

**Output**: `oracle.txt`
```
t0: alloc(id=1535128843, size=24, site=62, thread=1950409828)
t4: free(id=1535128843, size=24)
t1: alloc(id=1836778768, size=16, site=45, thread=1950409828)
t8: free(id=1836778768, size=16)
```

**Use case**: Analysis, visualization, CSV export

---

### Phase 1 Summary

**Input**: Java program  
**Output**: Oracle (death times for all objects)  
**Time**: Minutes to hours (depends on program size)  
**Key files**: `simulator_output.log`

---

## Phase 2: Oracle-Guided Execution

### Goal
Run Java program with explicit memory management (malloc/free) instead of GC

### Steps

#### Step 2.1: Build Hertz-Berger Agent

```bash
cd hertz-berger-agent
make
cd ..
```

**Output**: `libHertzBergerAgent.so` (Linux) or `.dylib` (macOS)

---

#### Step 2.2: Run Program with Agent

```bash
java -agentpath:./hertz-berger-agent/libHertzBergerAgent.so=simulator_output.log \
     -cp java SimpleTrace
```

**What happens**:
1. Agent loads at JVM startup
2. Reads `simulator_output.log` (oracle)
3. Loads death records into min-heap (sorted by time)
4. Registers JVMTI callback for `VMObjectAlloc` event
5. **For each allocation**:
   - Increment logical clock
   - Check oracle: `while (deathQueue.top().time <= currentTime)`
   - Free dead objects: `free(ptr)`
   - Allocate new object: `malloc(size)`
   - Track in hashmap: `liveObjects[objectId] = ptr`

**Key difference from GC**: Objects freed at **exact death time** (oracle), not when GC runs

**Output** (to stderr):
```
[Hertz-Berger] Loading oracle from: simulator_output.log
[Hertz-Berger] Successfully loaded 35 death records
[Alloc] Object 1535128843 (24 bytes) at time 1 (live: 1)
[Alloc] Object 1836778768 (16 bytes) at time 2 (live: 2)
[Free] Object 1535128843 (24 bytes) at time 4 (lifetime: 3)
...
================================================================================
HERTZ-BERGER EXPLICIT MEMORY MANAGEMENT STATISTICS
================================================================================
Oracle:
  Death records loaded:  35
  Deaths remaining:      0

Allocations:
  Total allocations:     50
  Total frees:           35
  Still live:            15

Memory:
  Total allocated:       1280 bytes
  Total freed:           840 bytes
  Peak memory usage:     612 bytes
  Peak live objects:     18

Coverage:
  Free coverage:         70.0%
================================================================================
```

---

#### Step 2.3: Compare to Normal GC

```bash
# Run WITHOUT agent (normal GC)
java -cp java SimpleTrace
```

**Comparison**:
- Execution time
- Memory usage (peak)
- Behavior differences

---

### Phase 2 Summary

**Input**: Java program + Oracle  
**Output**: Explicit memory management execution  
**Time**: Same as normal execution  
**Key insight**: Follows actual execution path, not trace replay

---

## Phase 3: Microarchitecture Analysis

### Goal
Compare explicit vs GC at microarchitecture level (cycles, cache, TLB)

### Steps

#### Step 3.1: Run in gem5 with Agent (Explicit)

```bash
gem5.opt configs/se.py \
    --cmd="java" \
    --options="-agentpath:./hertz-berger-agent/libHertzBergerAgent.so=oracle.log -cp java SimpleTrace" \
    --cpu-type=TimingSimpleCPU \
    --caches --l2cache \
    --mem-type=DDR3_1600_8x8
```

**Output**: `m5out/stats.txt` with explicit memory management metrics

---

#### Step 3.2: Run in gem5 without Agent (GC)

```bash
gem5.opt configs/se.py \
    --cmd="java" \
    --options="-XX:+UseSerialGC -Xmx512m -cp java SimpleTrace" \
    --cpu-type=TimingSimpleCPU \
    --caches --l2cache \
    --mem-type=DDR3_1600_8x8
```

**Output**: `m5out/stats.txt` with GC metrics

---

#### Step 3.3: Extract Metrics

```bash
python3 python_scripts/analyze_results.py \
    --explicit explicit/stats.txt \
    --gc gc/stats.txt \
    --output comparison.png
```

**Metrics extracted**:
- `system.cpu.numCycles` - Total simulated cycles
- `system.cpu.dcache.overall_miss_rate::total` - L1-D miss rate
- `system.cpu.l2.overall_miss_rate::total` - L2 miss rate
- `system.cpu.dtb.rdMisses` - TLB read misses
- `system.mem_ctrls.bw_total::total` - Memory bandwidth

---

#### Step 3.4: Create Hertz-Berger Plot

```bash
python3 python_scripts/create_hertz_berger_plot.py \
    --data results.json \
    --output hertz_berger.png
```

**Graph**:
- **X-axis**: Heap size multiplier (1x, 2x, 3x, 4x, 5x minimum)
- **Y-axis**: Normalized simulated cycles
- **Lines**: 
  - Explicit (flat line at 1.0)
  - SerialGC (curve, higher at small heaps)
  - ParallelGC (curve)
  - G1GC (curve)

**Expected result**: GC needs ~5x memory to match explicit performance

---

### Phase 3 Summary

**Input**: Java program + Oracle  
**Output**: Microarchitecture comparison graphs  
**Time**: Hours to days (gem5 is slow)  
**Key insight**: Quantifies memory overhead of GC

---

## Data Flow

### File Flow Diagram

```
Java Program
    │
    ├─→ [ET3 Agent] ─→ trace ─┐
    │                          │
    │                          ├─→ [Merlin] ─→ simulator_output.log (oracle)
    │                          │
    │                          └─→ metadata (classes, fields, methods)
    │
    ├─→ [Hertz-Berger Agent + Oracle] ─→ Explicit execution
    │
    └─→ [Normal GC] ─→ GC execution

Explicit execution ─┐
                    ├─→ [gem5] ─→ stats.txt ─┐
GC execution ───────┘                        ├─→ [Analysis] ─→ Graphs
                                             │
                                             └─→ Comparison
```

### Data Formats

#### Trace Format (ET3)
```
M <method-id> <receiver-id> <thread-id>           # Method entry
E <method-id> <thread-id>                         # Method exit
N <obj-id> <size> <type-id> <site-id> 0 <thread> # Object allocation
A <obj-id> <size> <type-id> <site-id> <len> <th> # Array allocation
U <src-id> <tgt-id> <field-id> <thread-id>       # Field update
W <obj-id> <class-id> <thread-id>                # Field read (witness)
```

#### Death Record Format (Merlin)
```
D <object-id> at time <timestamp> (size: <bytes> bytes, type: <classname>)
```

#### Oracle Format (Optional)
```
t<timestamp>: alloc(id=<obj-id>, size=<bytes>, site=<site-id>, thread=<thread-id>)
t<timestamp>: free(id=<obj-id>, size=<bytes>)
```

#### gem5 Stats Format
```
system.cpu.numCycles                    1234567890
system.cpu.dcache.overall_miss_rate::total    0.0234
system.cpu.l2.overall_miss_rate::total        0.1234
```

---

## Directory Structure

```
et2-java/
├── javassist-inst/              # ElephantTracks 3 agent
│   └── et2-instrumenter/
│       ├── src/main/java/       # Java instrumentation code
│       │   └── veroy/research/et2/javassist/
│       │       ├── ETProxy.java           # Main callbacks
│       │       ├── InstrumentClass.java   # Bytecode rewriting
│       │       └── MerlinDeathTracker.java # Offline Merlin
│       └── target/              # Built JAR
│
├── simulator/                   # Merlin algorithm (C++)
│   ├── src/                     # Simulator source
│   ├── build/                   # Compiled binary
│   └── README.md
│
├── hertz-berger-agent/          # JVMTI agent for explicit memory
│   ├── HertzBergerAgent.cc      # Main implementation
│   ├── Makefile                 # Build system
│   └── README.md
│
├── python_scripts/              # Analysis and processing
│   ├── build_oracle.py          # Oracle builder
│   ├── analyze_results.py       # gem5 analysis
│   ├── create_hertz_berger_plot.py # Graphing
│   └── README.md
│
├── shell_scripts/               # Automation scripts
│   ├── run_simulator.sh         # Run Merlin
│   ├── run_dacapo.sh            # Run benchmarks
│   ├── test_hertz_berger_agent.sh # Test agent
│   └── README.md
│
├── docs/                        # Documentation
│   ├── implementation/          # Technical docs
│   ├── reference/               # Reference materials
│   └── getting-started/         # User guides
│
├── java/                        # Test programs
│   ├── SimpleTrace.java
│   ├── HelloWorld.java
│   └── ...
│
├── pipeline_results/            # Output directory
│   └── <program>/
│       ├── trace                # ET3 trace
│       ├── simulator_output.log # Merlin deaths
│       └── metadata files
│
└── ARCHITECTURE.md              # This file
```

---

## Key Technologies

### Languages
- **Java**: Target programs, ET3 instrumentation
- **C++**: Merlin simulator, JVMTI agent
- **Python**: Analysis scripts, oracle building
- **Bash**: Automation scripts

### Libraries & Frameworks
- **Javassist**: Bytecode instrumentation (Java agent)
- **JVMTI**: JVM Tool Interface (native agent)
- **ASM**: Underlying bytecode library
- **CMake**: Build system (simulator)
- **Maven**: Build system (ET3)

### Tools
- **gem5**: Cycle-accurate CPU simulator
- **DaCapo**: Java benchmark suite
- **matplotlib**: Graphing (Python)
- **pytest**: Testing (Python)

---

## Execution Examples

### Example 1: SimpleTrace (Small Test)

```bash
# Phase 1: Generate oracle
java -javaagent:et3-agent.jar -cp java SimpleTrace
./shell_scripts/run_simulator.sh pipeline_results/SimpleTrace

# Phase 2: Run with agent
./shell_scripts/test_hertz_berger_agent.sh

# Output:
# - 50 allocations
# - 35 deaths
# - 70% free coverage
# - Peak: 18 live objects
```

---

### Example 2: DaCapo Avrora (Real Benchmark)

```bash
# Phase 1: Generate oracle
./shell_scripts/run_dacapo.sh avrora small 1
./shell_scripts/run_simulator.sh dacapo_results/avrora_small

# Phase 2: Run with agent
java -agentpath:./hertz-berger-agent/libHertzBergerAgent.so=dacapo_results/avrora_small/simulator_output.log \
     -jar dacapo.jar avrora

# Phase 3: gem5 analysis
gem5.opt configs/se.py --cmd=java --options="..." # Explicit
gem5.opt configs/se.py --cmd=java --options="..." # GC
python3 python_scripts/analyze_results.py ...

# Output:
# - Millions of allocations
# - Detailed microarchitecture comparison
# - Hertz-Berger graph
```

---

## Automated Experimental Pipeline

### Overview

The `experiments/` directory contains a **complete automated pipeline** for running Hertz-Berger style experiments with heap size sweeps. This follows the methodology from the original ElephantTracks paper (Hertz & Berger, OOPSLA 2005).

### Quick Start

```bash
cd experiments
./run_experiment.sh
```

This runs all 5 steps automatically and generates comprehensive results.

---

### Five-Step Experimental Workflow

```
┌─────────────────────────────────────────────────────────────────┐
│  STEP 1: Calculate Minimum Heap Size                           │
│  Binary search to find minimum heap where program runs         │
│  Output: min_heap_config.txt (baseline for heap sweep)         │
└────────────────────────────┬────────────────────────────────────┘
                             │
┌────────────────────────────▼────────────────────────────────────┐
│  STEP 2: Run Native GC Benchmarks                              │
│  Run at 1.5×, 2×, 3×, 4×, 5× minimum heap                      │
│  - Uninstrumented (baseline performance)                       │
│  - Instrumented (ET3 tracing)                                  │
│  Output: Performance metrics + traces                          │
└────────────────────────────┬────────────────────────────────────┘
                             │
┌────────────────────────────▼────────────────────────────────────┐
│  STEP 3: Process Traces                                        │
│  For each heap size:                                           │
│  - Add death records (Merlin)                                  │
│  - Reorder deaths temporally                                   │
│  - Build oracle (CSV + text)                                   │
│  Output: Oracles for gem5 simulation                           │
└────────────────────────────┬────────────────────────────────────┘
                             │
┌────────────────────────────▼────────────────────────────────────┐
│  STEP 4: gem5 Simulation                                       │
│  Run microarchitecture simulation with oracle replay           │
│  Measure: cycles, cache misses, TLB, memory bandwidth          │
│  Output: stats.txt for each heap size                          │
└────────────────────────────┬────────────────────────────────────┘
                             │
┌────────────────────────────▼────────────────────────────────────┐
│  STEP 5: Analyze Results                                       │
│  Generate comprehensive analysis:                              │
│  - Performance vs heap size graphs                             │
│  - GC behavior analysis                                        │
│  - Time-space tradeoff plots                                   │
│  - Microarchitecture comparison                                │
│  Output: Plots, CSV, summary report                            │
└─────────────────────────────────────────────────────────────────┘
```

---

### Step 1: Calculate Minimum Heap Size

**Script**: `experiments/step1_calculate_min_heap.sh`

**Purpose**: Find the minimum heap size where the benchmark completes without `OutOfMemoryError`

**Algorithm**: Binary search
```
Start range: 8 MB to 512 MB
While (max - min) > 1 MB:
    mid = (min + max) / 2
    if test_heap_size(mid) succeeds:
        max = mid  # Try smaller
    else:
        min = mid  # Need larger
Add 10% buffer for stability
```

**Example**:
```bash
./step1_calculate_min_heap.sh LotsOfAllocs /path/to/results
```

**Output**:
```
step1_min_heap/
├── min_heap_config.txt       # Configuration for Steps 2-5
│   BENCHMARK=LotsOfAllocs
│   MIN_HEAP_EXACT_MB=14
│   MIN_HEAP_WITH_BUFFER_MB=15
│   GC_TYPE=G1GC
│   # Heap sizes for sweep:
│   # 1.5x = 23 MB
│   # 2.0x = 30 MB
│   # 3.0x = 45 MB
│   # 4.0x = 60 MB
│   # 5.0x = 75 MB
│
├── gc_detailed_minheap.log   # Detailed GC log at minimum
├── test_8mb.log              # Binary search attempts
├── test_16mb.log
└── ...
```

**Why this matters**: 
- Provides **baseline** for heap size sweep
- Ensures fair comparison (all runs use multiples of same minimum)
- Matches Hertz-Berger methodology (1x, 2x, 3x, 4x, 5x minimum)

---

### Step 2: Run Native GC Benchmarks

**Script**: `experiments/step2_run_native_gc.sh`

**Purpose**: Measure Java performance with G1GC at different heap sizes

**Two modes**:

#### A. Uninstrumented (Baseline)
- Pure Java + G1GC
- No tracing overhead
- Measures actual performance

#### B. Instrumented (ElephantTracks)
- Java + ET3 agent
- Generates traces for Step 3
- Measures instrumentation overhead

**Heap sizes tested**: 1.5×, 2×, 3×, 4×, 5× minimum

**Example**:
```bash
./step2_run_native_gc.sh LotsOfAllocs /path/to/results
```

**Output**:
```
step2_native_gc/
├── uninstrumented/
│   ├── 1.5x/
│   │   ├── metrics.txt       # Runtime, GC time, mutator time
│   │   ├── gc.log            # GC log (Java 21 unified logging)
│   │   └── output.txt        # Program output
│   ├── 2.0x/
│   ├── 3.0x/
│   ├── 4.0x/
│   └── 5.0x/
│
├── instrumented/
│   ├── 1.5x/
│   │   ├── trace             # ElephantTracks trace
│   │   ├── classs.list       # Metadata
│   │   ├── fields.list
│   │   ├── methods.list
│   │   ├── metrics.txt
│   │   └── gc.log
│   ├── 2.0x/
│   └── ...
│
└── summary.txt               # Comparison across heap sizes
```

**Metrics collected**:
- Total runtime (wall-clock)
- GC pause time
- GC concurrent time
- Mutator time (application execution)
- GC pause count
- Peak heap usage
- Peak RSS (resident set size)

---

### Step 3: Process Traces

**Script**: `experiments/step3_process_traces.sh`

**Purpose**: Convert ET3 traces into oracles for gem5

**For each heap size**:
1. **Add deaths**: Run MerlinDeathTracker (offline algorithm)
2. **Reorder deaths**: Move death records to correct temporal positions
3. **Build oracle**: Extract alloc/free events to CSV

**Example**:
```bash
./step3_process_traces.sh /path/to/results
```

**Output**:
```
step3_processed_traces/
├── 1.5x/
│   ├── trace                 # Original from Step 2
│   ├── trace_with_deaths     # After Merlin
│   ├── trace_reordered       # Deaths in temporal order
│   ├── oracle.csv            # gem5 input (machine-readable)
│   ├── oracle.txt            # Human-readable
│   └── summary.txt           # Processing statistics
├── 2.0x/
└── ...
```

**Oracle format** (CSV):
```csv
timestamp,event_type,object_id,size,site_id,thread_id
0,alloc,1535128843,24,62,1950409828
1,alloc,1836778768,16,45,1950409828
4,free,1535128843,24,,
8,free,1836778768,16,,
```

---

### Step 4: gem5 Simulation

**Script**: `experiments/step4_gem5_simulate.sh`

**Purpose**: Microarchitectural simulation with oracle replay

**Configuration**:
- **CPU**: TimingSimpleCPU @ 2GHz (in-order, timing-accurate)
- **L1 I-Cache**: 32 KB, 2-way, 64B lines
- **L1 D-Cache**: 32 KB, 2-way, 64B lines
- **L2 Cache**: 256 KB, 8-way, 64B lines
- **L3 Cache**: 2 MB, 16-way, 64B lines
- **Memory**: DDR3-1600, 4 GB

**Example**:
```bash
./step4_gem5_simulate.sh /path/to/results
```

**Output**:
```
step4_gem5_simulation/
├── 1.5x/
│   ├── oracle.csv            # Input oracle
│   ├── TraceReplayer.cpp     # C++ replayer binary
│   ├── simulation.log        # gem5 output
│   ├── stats.txt             # Microarchitecture stats
│   └── summary.txt
├── 2.0x/
└── ...
```

**Metrics extracted** (from `stats.txt`):
- `system.cpu.numCycles` - Total simulated cycles
- `system.cpu.cpi` - Cycles per instruction
- `system.cpu.ipc` - Instructions per cycle
- `system.cpu.dcache.overall_miss_rate::total` - L1-D miss rate
- `system.cpu.l2.overall_miss_rate::total` - L2 miss rate
- `system.cpu.dtb.rdMisses` - Data TLB read misses
- `system.mem_ctrls.bw_total::total` - Memory bandwidth

---

### Step 5: Analyze Results

**Script**: `experiments/step5_analyze_results.py`

**Purpose**: Comprehensive analysis and visualization

**Analyses**:
1. **Performance scaling**: Runtime vs heap size
2. **GC behavior**: GC time, pause count, percentage
3. **Time-space tradeoff**: Optimal heap size
4. **Instrumentation overhead**: ET3 impact
5. **Microarchitecture**: Cache, TLB, memory bandwidth

**Example**:
```bash
./step5_analyze_results.py /path/to/results
```

**Output**:
```
analysis/
├── summary_report.txt        # Comprehensive text report
│
├── plots/
│   ├── runtime_vs_heap.png       # Runtime scaling
│   ├── gc_time_vs_heap.png       # GC overhead
│   ├── gc_count_vs_heap.png      # GC frequency
│   ├── time_space_tradeoff.png   # Optimal heap
│   ├── instrumentation_overhead.png
│   ├── cache_miss_rates.png      # L1/L2/L3
│   ├── tlb_misses.png
│   └── memory_bandwidth.png
│
└── csv/
    ├── native_performance.csv
    ├── instrumented_performance.csv
    └── gem5_metrics.csv
```

**Example graph** (runtime vs heap):
```
Runtime vs Heap Size
│
│  ●  Uninstrumented
│  ■  Instrumented
│
│  ●
│     ●
│        ●
│           ●────●  (diminishing returns)
│  ■
│     ■
│        ■
│           ■────■
│
└────────────────────────────────
  1.5x  2x   3x   4x   5x
       Heap Size Multiplier
```

---

### Running Individual Steps

```bash
# Run only Step 1 (find minimum heap)
./run_experiment.sh --only-step 1

# Run only Step 2 (native benchmarks)
./run_experiment.sh --only-step 2

# Run only Step 3 (process traces)
./run_experiment.sh --only-step 3

# Run only Step 4 (gem5 simulation)
./run_experiment.sh --only-step 4

# Run only Step 5 (analysis)
./run_experiment.sh --only-step 5
```

### Skipping Steps

```bash
# Skip gem5 (if not available)
./run_experiment.sh --skip-step 4

# Skip analysis (run manually later)
./run_experiment.sh --skip-step 5
```

---

### Experimental Design

**Benchmark**: `LotsOfAllocs.java`
- 1000 object allocations
- Linked list structure
- Controlled workload for reproducibility

**GC**: G1GC (Garbage-First)
- Modern, production GC
- Concurrent and generational
- Adapts to different heap sizes

**Heap sizes**: 1.5×, 2×, 3×, 4×, 5× minimum
- Follows Hertz-Berger methodology
- Studies time-space tradeoff
- Identifies optimal heap size

**Metrics**:
- **Performance**: Runtime, GC time, mutator time
- **Memory**: Peak heap, RSS
- **Microarchitecture**: Cycles, cache misses, TLB, bandwidth

---

### Expected Results

#### Time-Space Tradeoff

**Smaller heaps** (1.5× minimum):
- ❌ More frequent GC
- ❌ Higher GC overhead (30-40% of runtime)
- ❌ Slower overall runtime

**Medium heaps** (2-3× minimum):
- ✅ Balanced GC frequency
- ✅ Moderate GC overhead (10-20%)
- ✅ Good performance

**Larger heaps** (4-5× minimum):
- ✅ Infrequent GC
- ✅ Low GC overhead (5-10%)
- ⚠️ Diminishing returns (marginal improvement)

#### Optimal Heap Size

Typically **2-3× minimum heap** provides best tradeoff:
- Acceptable memory usage
- Good performance
- Reasonable GC overhead

---

### Output Directory Structure

```
experiment_results/
└── 20241118_174530/          # Timestamped run
    ├── step1_min_heap/
    │   └── min_heap_config.txt (MIN_HEAP=15 MB)
    │
    ├── step2_native_gc/
    │   ├── uninstrumented/
    │   │   ├── 1.5x/ (23 MB)
    │   │   ├── 2.0x/ (30 MB)
    │   │   ├── 3.0x/ (45 MB)
    │   │   ├── 4.0x/ (60 MB)
    │   │   └── 5.0x/ (75 MB)
    │   └── instrumented/
    │       └── (same structure)
    │
    ├── step3_processed_traces/
    │   ├── 1.5x/ (oracle.csv)
    │   ├── 2.0x/
    │   └── ...
    │
    ├── step4_gem5_simulation/
    │   ├── 1.5x/ (stats.txt)
    │   ├── 2.0x/
    │   └── ...
    │
    ├── analysis/
    │   ├── summary_report.txt
    │   ├── plots/
    │   └── csv/
    │
    └── experiment.log
```

---

### Integration with Main Pipeline

The experimental pipeline **extends** the main 3-phase architecture:

**Main Pipeline** (single run):
1. Generate oracle (ET3 + Merlin)
2. Run with JVMTI agent (explicit memory)
3. Compare in gem5 (explicit vs GC)

**Experimental Pipeline** (heap sweep):
1. **Find minimum heap** (binary search)
2. **Run at multiple heap sizes** (1.5×, 2×, 3×, 4×, 5×)
3. **Process all traces** (Merlin + oracle building)
4. **Simulate all in gem5** (microarchitecture comparison)
5. **Analyze time-space tradeoff** (graphs + report)

**Key difference**: Experimental pipeline runs **multiple heap sizes** to study tradeoff, while main pipeline focuses on **single comparison** (explicit vs GC).

---

## Performance Characteristics

### Phase 1: Oracle Generation
- **Time**: 1-100x slower than normal execution
- **Space**: Trace files can be GBs
- **Bottleneck**: I/O (writing trace)

### Phase 2: Oracle-Guided Execution
- **Time**: ~1-2x slower than normal (JVMTI overhead)
- **Space**: Oracle file (MBs)
- **Bottleneck**: JVMTI callbacks

### Phase 3: gem5 Simulation
- **Time**: 1000-10000x slower than normal
- **Space**: stats.txt (MBs)
- **Bottleneck**: Simulation speed

---

## Key Insights

### Why This Architecture?

1. **Separation of concerns**: Tracing, death computation, and execution are separate phases
2. **Offline analysis**: Merlin runs offline, doesn't slow down program
3. **Ground truth**: Oracle provides perfect knowledge of object lifetimes
4. **Fair comparison**: Same program, same execution path, different memory management

### Why JVMTI Agent (Not Trace Replay)?

**Wrong approach**: Replay trace with TraceReplayer.c
- ❌ Doesn't follow actual execution
- ❌ Guesses allocation order
- ❌ Separate simulation

**Correct approach**: JVMTI agent during execution
- ✅ Follows actual execution path
- ✅ Real allocation order
- ✅ Direct comparison to GC

### Why gem5?

- Measures microarchitecture (cache, TLB, bandwidth)
- Cycle-accurate timing
- Deterministic (repeatable results)
- Can compare different memory management strategies

---

## Troubleshooting

### Common Issues

**"Agent JAR not found"**
```bash
cd javassist-inst/et2-instrumenter
mvn clean package
```

**"Simulator not found"**
```bash
cd simulator
mkdir build && cd build
cmake ..
make
```

**"No death records"**
- Check trace has allocations (N/A records)
- Verify simulator ran successfully
- Check `simulator_output.log` format

**"JVMTI agent won't load"**
```bash
# Use full path
java -agentpath:/full/path/to/libHertzBergerAgent.so=oracle.log ...
```

**"gem5 too slow"**
- Use smaller benchmarks first
- Use FastCPU for quick tests
- Run on powerful machine

---

## References

### Papers
1. **Hertz & Berger (OOPSLA 2005)**: "Quantifying the performance of garbage collection vs. explicit memory management"
2. **Hertz et al. (PLDI 2003)**: "Garbage collection without paging" (Merlin algorithm)
3. **Shaham et al. (OOPSLA 2000)**: "Automatic removal of array memory leaks in Java" (Elephant Tracks)

### Documentation
- `docs/implementation/HERTZ_BERGER_CORRECT_APPROACH.md` - Methodology
- `docs/reference/SIMULATOR_DEATH_TIMES_EXPLANATION.md` - Merlin details
- `hertz-berger-agent/README.md` - Agent usage
- `python_scripts/README.md` - Script documentation
- `shell_scripts/README.md` - Automation scripts

---

## Summary

This architecture implements a **three-phase pipeline** for comparing GC vs explicit memory management:

1. **Phase 1**: Generate oracle (death times) using ElephantTracks + Merlin
2. **Phase 2**: Run program with oracle-guided malloc/free (JVMTI agent)
3. **Phase 3**: Compare in gem5 (microarchitecture analysis)

**Key innovation**: JVMTI agent intercepts running program, not trace replay

**Research goal**: Quantify memory overhead of garbage collection

**Expected result**: GC needs ~5x memory to match explicit performance
