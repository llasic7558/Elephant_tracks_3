# Hertz-Berger Methodology: The CORRECT Implementation

This document explains the **correct** approach to implementing the Hertz-Berger comparison between garbage collection and explicit memory management.

## ⚠️ Common Misunderstanding

**WRONG APPROACH** (What I initially suggested):
- ❌ Create a separate TraceReplayer.c that reads an oracle CSV
- ❌ Replay allocations/frees in a separate simulation
- ❌ Run this separately from the actual Java program

**CORRECT APPROACH** (What the paper actually does):
- ✅ Intercept the **running Java program** at allocation time
- ✅ Consult oracle and free dead objects **during** program execution
- ✅ Use native malloc/free **instead of** Java GC
- ✅ Follow the **actual execution path** of the program

## The Paper's Methodology (Section 2.2)

From Hertz & Berger (OOPSLA 2005):

> "Before each allocation, the simulator consults the oracle to determine if any objects should be freed. When freeing an object, it saves the function parameter (the size request for malloc) and jumps to free instead..."

### Key Insight

The oracle-guided execution must happen **during the actual program run**, not as a separate replay!

## Architecture Overview

```
┌─────────────────────────────────────────────────────────────┐
│  Phase 1: Generate Oracle (ElephantTracks + Merlin)         │
│  ─────────────────────────────────────────────────────────  │
│                                                              │
│  ┌──────────┐        ┌───────────┐       ┌──────────────┐  │
│  │ Run Java │───────▶│ ETProxy   │──────▶│ trace        │  │
│  │ Benchmark│        │ (tracing) │       │              │  │
│  └──────────┘        └───────────┘       └──────┬───────┘  │
│                                                  │          │
│                                                  ▼          │
│                                          ┌──────────────┐  │
│                                          │ Merlin       │  │
│                                          │ Simulator    │  │
│                                          └──────┬───────┘  │
│                                                  │          │
│                                                  ▼          │
│                                          ┌──────────────┐  │
│                                          │ Oracle:      │  │
│                                          │ Death Times  │  │
│                                          └──────────────┘  │
└─────────────────────────────────────────────────────────────┘

┌─────────────────────────────────────────────────────────────┐
│  Phase 2: Oracle-Guided Execution (Hertz-Berger Agent)      │
│  ─────────────────────────────────────────────────────────  │
│                                                              │
│  ┌──────────────────┐                                       │
│  │ Run SAME Java    │                                       │
│  │ Benchmark        │                                       │
│  └────────┬─────────┘                                       │
│           │                                                 │
│           │ new Object() ← Allocation site                  │
│           │                                                 │
│           ▼                                                 │
│  ┌─────────────────────────────────────┐                   │
│  │ JVMTI VMObjectAlloc Event           │                   │
│  │ ────────────────────────────────    │                   │
│  │ HertzBergerAgent intercepts         │                   │
│  └────────┬────────────────────────────┘                   │
│           │                                                 │
│           ▼                                                 │
│  ┌─────────────────────────────────────┐                   │
│  │ 1. logicalClock++                   │                   │
│  │ 2. freeDeadObjectsUpToTime(clock)   │                   │
│  │    - Consult oracle                 │                   │
│  │    - free() dead objects            │                   │
│  │ 3. malloc(size) for new object      │                   │
│  │ 4. Track allocation in hashmap      │                   │
│  └────────┬────────────────────────────┘                   │
│           │                                                 │
│           ▼                                                 │
│  Continue Java execution with object                        │
│                                                              │
└─────────────────────────────────────────────────────────────┘
```

## Implementation Components

### 1. ElephantTracks (Phase 1 - Tracing)

**File**: `javassist-inst/et2-instrumenter/src/main/java/veroy/research/et2/javassist/ETProxy.java`

**Purpose**: Record allocations, field updates, method calls for Merlin

**Status**: ✅ **DO NOT MODIFY** - Works correctly as-is

```bash
# Generate trace
java -javaagent:et3-agent.jar -cp java SimpleTrace
# Output: trace file
```

### 2. Merlin Simulator (Phase 1 - Oracle Generation)

**File**: `simulator/MerlinDeathTracker.java` or `simulator/` C++ implementation

**Purpose**: Compute object death times using Merlin algorithm

**Status**: ✅ **DO NOT MODIFY** - Works correctly as-is

```bash
# Generate oracle
./simulator < trace > simulator_output.log
# Output: Death times for each object
```

### 3. Hertz-Berger JVMTI Agent (Phase 2 - Oracle-Guided Execution)

**File**: `hertz-berger-agent/HertzBergerAgent.cc`

**Purpose**: Intercept Java allocations and use explicit memory management

**Status**: ✅ **NEW CORRECT IMPLEMENTATION**

```bash
# Build agent
cd hertz-berger-agent
make

# Run with oracle
java -agentpath:./libHertzBergerAgent.so=simulator_output.log \
     -cp java SimpleTrace
```

## What Each Component Does

### ETProxy (ElephantTracks)

```java
public static void onObjectAlloc(Object obj, int allocdClassID, int allocSiteID) {
    // Just record the allocation to trace
    // NO oracle consultation here!
    // NO explicit freeing here!
    
    int objectId = System.identityHashCode(obj);
    traceWriter.println("N " + objectId + " " + size + " ...");
}
```

**Key point**: ETProxy is **passive** - it only observes and records.

### HertzBergerAgent (JVMTI)

```cpp
void JNICALL onVMObjectAlloc(jvmtiEnv* jvmti, JNIEnv* jni, 
                              jthread thread, jobject object, 
                              jclass object_klass, jlong size) {
    
    logicalClock++;
    
    // BEFORE allocating this object, free dead objects
    freeDeadObjectsUpToTime(logicalClock);
    
    // Allocate native memory for this object
    void* ptr = malloc(size);
    registerAllocation(objectId, ptr, size);
}
```

**Key point**: HertzBergerAgent is **active** - it modifies memory management behavior.

## Why Two Separate Phases?

**Phase 1** (Tracing):
- Observes the "GC behavior" - what allocations happen, when objects die
- Generates the oracle
- Does NOT modify program behavior

**Phase 2** (Oracle-guided):
- Uses oracle to simulate explicit memory management
- Modifies program behavior (malloc/free instead of GC)
- Follows same execution path as Phase 1

This separation ensures:
1. ✅ Oracle is computed from **actual GC behavior**
2. ✅ Comparison is **fair** - same workload, different memory management
3. ✅ Each phase has **clear responsibility**

## Files Organization

### ✅ Keep (Correct Implementation)

```
hertz-berger-agent/
├── HertzBergerAgent.cc       # JVMTI agent (CORRECT approach)
├── Makefile                   # Build system
└── README.md                  # Documentation

javassist-inst/               # ElephantTracks tracing (unchanged)
simulator/                    # Merlin algorithm (unchanged)
build_oracle_from_simulator.py  # Oracle processing utilities
```

### ❌ Remove (Wrong Implementation)

```
gem5-simulation/src/TraceReplayer.c        # Wrong: separate replay
gem5-workspace/TraceReplayer.c             # Wrong: separate replay
HERTZ_BERGER_METHODOLOGY.md                # Describes wrong approach
QUICKSTART_HERTZ_BERGER.md                 # Describes wrong approach
run_hertz_berger_experiment.sh             # Uses wrong TraceReplayer
```

**Run cleanup**:
```bash
./cleanup_obsolete_files.sh
```

## Complete Workflow

### Step 1: Build Agent

```bash
cd hertz-berger-agent
make
cd ..
```

### Step 2: Generate Oracle

```bash
# A. Trace with ElephantTracks
java -javaagent:et3-agent.jar -cp java SimpleTrace
# → Creates: trace

# B. Run Merlin simulator
./simulator < trace > simulator_output.log
# → Creates: simulator_output.log with death times
```

### Step 3: Run With Oracle-Guided Execution

```bash
# Run with explicit memory management
java -agentpath:./hertz-berger-agent/libHertzBergerAgent.so=simulator_output.log \
     -cp java SimpleTrace

# Agent output shows:
# [Alloc] Object 12345 (24 bytes) at time 40
# [Free] Object 12345 (24 bytes) at time 90 (lifetime: 50)
```

### Step 4: Compare to GC

```bash
# Run WITHOUT agent (normal GC)
java -XX:+UseSerialGC -cp java SimpleTrace

# Compare:
# - Execution time
# - Memory usage
# - (In gem5) Cache misses, TLB behavior
```

## gem5 Integration

### Run Both Approaches in gem5

```bash
# Explicit memory management
gem5.opt configs/se.py \
    --cmd="java" \
    --options="-agentpath:./libHertzBergerAgent.so=oracle.log SimpleTrace" \
    --cpu-type=TimingSimpleCPU --caches --l2cache

# Garbage collection
gem5.opt configs/se.py \
    --cmd="java" \
    --options="-XX:+UseSerialGC SimpleTrace" \
    --cpu-type=TimingSimpleCPU --caches --l2cache
```

### Extract Metrics

```bash
# From stats.txt:
grep "system.cpu.numCycles" m5out/stats.txt
grep "dcache.miss_rate" m5out/stats.txt
grep "l2.miss_rate" m5out/stats.txt
```

### Create Comparison Graph

Vary heap size (1x, 2x, 3x, 4x, 5x minimum) and plot:
- **X-axis**: Heap multiplier
- **Y-axis**: Simulated cycles (normalized to explicit @ best)
- **Lines**: Explicit (flat) vs various GCs (curves)

## Key Differences: Wrong vs Correct

| Aspect | ❌ Wrong (TraceReplayer) | ✅ Correct (JVMTI Agent) |
|--------|------------------------|-------------------------|
| **When runs** | Separate from Java | During Java execution |
| **Allocation order** | From trace (guess) | Actual program order |
| **Integration** | Standalone C program | JVMTI agent in JVM |
| **Logical time** | Replayed from trace | Real program counter |
| **Comparison** | Indirect | Direct |

## Why This Matters

The paper's key finding:

> "GC needs 5x more memory to match explicit memory management performance"

This is only valid if:
1. ✅ Oracle uses **actual object lifetimes** from GC run
2. ✅ Explicit run follows **same execution path** as GC run
3. ✅ Only difference is **memory management strategy**

The JVMTI agent approach ensures all three conditions are met.

## Troubleshooting

### "Agent not loading"

```bash
# Check Java can find agent
java -agentpath:./hertz-berger-agent/libHertzBergerAgent.so=oracle.log --version

# Use full path if needed
java -agentpath:/full/path/to/libHertzBergerAgent.so=oracle.log YourProgram
```

### "No death records"

```bash
# Verify oracle has deaths
grep "^D " simulator_output.log | wc -l

# Should see lines like:
# D 1535128843 at time 4 (size: 24 bytes, type: java.lang.String)
```

### "Low free coverage"

This is normal! Not all objects die before program ends.
- Expected: 60-90% coverage
- Phantom objects: Allocated before tracing started

## References

1. **Paper**: Hertz, M., & Berger, E. D. (2005). Quantifying the performance of garbage collection vs. explicit memory management. OOPSLA.

2. **Merlin Algorithm**: Hertz, M., Berger, E. D., McKinley, K. S., & Zorn, B. G. (2003). Garbage collection without paging. PLDI.

3. **JVMTI Spec**: https://docs.oracle.com/javase/8/docs/platform/jvmti/jvmti.html

## Summary

✅ **Phase 1**: ElephantTracks + Merlin → Generate oracle  
✅ **Phase 2**: JVMTI Agent + Oracle → Simulate explicit memory management  
✅ **Compare**: Agent run vs Normal GC run  

This is the **correct** Hertz-Berger methodology!
