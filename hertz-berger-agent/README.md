# Hertz-Berger JVMTI Agent

**Oracle-Guided Explicit Memory Management for Java**

This JVMTI agent implements the methodology from:
> Hertz, M., & Berger, E. D. (2005). *Quantifying the performance of garbage collection vs. explicit memory management.* OOPSLA.

## What It Does

Instead of using Java's garbage collector, this agent:

1. **Loads a death oracle** (from Merlin algorithm) at startup
2. **Intercepts every allocation** via JVMTI `VMObjectAlloc` event
3. **Before each allocation**, frees objects that should have died (according to oracle)
4. **Uses native malloc/free** instead of GC to manage memory

This allows direct comparison of:
- **Explicit memory management** (this agent + oracle)
- **Garbage collection** (normal Java execution)

## Building

```bash
cd hertz-berger-agent
make

# Output: libHertzBergerAgent.so (Linux) or libHertzBergerAgent.dylib (macOS)
```

### Requirements

- C++11 compiler (g++ or clang++)
- JDK with JVMTI support (Java 8+)
- Set `JAVA_HOME` environment variable

## Usage

### Step 1: Generate Oracle

First, run ElephantTracks + Merlin to generate death times:

```bash
# Trace with ElephantTracks
java -javaagent:et3-agent.jar YourBenchmark

# Run Merlin simulator
./simulator < trace > simulator_output.log
```

### Step 2: Run With Agent

Run the same benchmark with the agent:

```bash
java -agentpath:./libHertzBergerAgent.so=simulator_output.log \
     -jar YourBenchmark.jar
```

**Important**: The agent path must be the *full path* or *relative from execution directory*.

### Complete Example

```bash
# 1. Build agent
cd hertz-berger-agent
make
cd ..

# 2. Generate oracle
java -javaagent:et3-agent.jar -cp java SimpleTrace
./simulator < trace > pipeline_results/SimpleTrace/simulator_output.log

# 3. Run with explicit memory management
java -agentpath:./hertz-berger-agent/libHertzBergerAgent.so=pipeline_results/SimpleTrace/simulator_output.log \
     -cp java SimpleTrace
```

## Output

The agent prints detailed statistics at shutdown:

```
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
  Missed frees:          5 (phantom objects)

Memory:
  Total allocated:       1280 bytes (0.00 MB)
  Total freed:           840 bytes (0.00 MB)
  Peak memory usage:     612 bytes (0.00 MB)
  Peak live objects:     18
  Current bytes:         440 bytes (0.00 MB)

Coverage:
  Free coverage:         70.0%
================================================================================
```

### Key Metrics

- **Free coverage**: % of allocations that were freed by oracle (not 100% due to live objects at end)
- **Phantom objects**: Objects that died but had no allocation (allocated before tracing started)
- **Peak memory**: Maximum memory used (critical for comparing to GC heap sizes)

## Comparing to GC

### Run 1: With Agent (Explicit Memory Management)

```bash
java -agentpath:./libHertzBergerAgent.so=oracle.log \
     -XX:+UnlockExperimentalVMOptions \
     -XX:+UseSerialGC \
     -Xmx512m \
     -jar dacapo.jar avrora
```

**Measures**: Performance with explicit malloc/free at oracle-determined times

### Run 2: Without Agent (Garbage Collection)

```bash
java -XX:+UseSerialGC -Xmx512m -jar dacapo.jar avrora
```

**Measures**: Performance with normal GC

### Run Both in gem5

```bash
# Explicit
gem5.opt configs/se.py \
    --cmd="java" \
    --options="-agentpath:./libHertzBergerAgent.so=oracle.log -jar dacapo.jar avrora" \
    --cpu-type=TimingSimpleCPU --caches

# GC
gem5.opt configs/se.py \
    --cmd="java" \
    --options="-XX:+UseSerialGC -jar dacapo.jar avrora" \
    --cpu-type=TimingSimpleCPU --caches
```

Compare `simulated_cycles`, cache miss rates, TLB behavior from `stats.txt`.

## Troubleshooting

### "Failed to load oracle"

- Check oracle file path is correct
- Verify `simulator_output.log` has death records (lines starting with `D`)

### "Cannot find Java classes"

- Ensure `-cp` or `-jar` comes *after* the agent path
- Agent must be loaded before application

### "Segmentation fault"

- Verify JAVA_HOME is set correctly
- Try with `-XX:+UnlockExperimentalVMOptions` if on newer JVMs
- Check if malloc is failing (memory exhaustion)

### Low Free Coverage

- Normal: Not all objects die before program ends
- Expected: 60-90% coverage depending on benchmark
- Phantom objects: Objects allocated before tracing started

## Architecture

```
┌─────────────────────────────────────┐
│   Java Benchmark Executing          │
│   new Object() ← Allocation site    │
└──────────────┬──────────────────────┘
               │
               ↓ JVMTI VMObjectAlloc event
┌──────────────────────────────────────┐
│  HertzBergerAgent::onVMObjectAlloc   │
│  --------------------------------    │
│  1. logicalClock++                   │
│  2. freeDeadObjectsUpToTime(clock)   │
│     → free() dead objects            │
│  3. malloc(size) for new object      │
│  4. Track allocation                 │
└──────────────┬───────────────────────┘
               │
               ↓ Return to Java
        Continue execution
```

## Files

- `HertzBergerAgent.cc` - Main agent implementation
- `Makefile` - Build system
- `README.md` - This file

## Limitations

1. **No GC bypass**: This agent *tracks* allocations but doesn't actually prevent Java GC from running. To truly disable GC, you'd need JVM internals modification.

2. **ID matching**: Uses `System.identityHashCode()` to match objects between oracle and runtime. Hash collisions possible but rare.

3. **Overhead**: JVMTI callbacks have overhead. For pure performance comparison, use gem5 which models both approaches at the microarchitecture level.

4. **Phantom objects**: Objects allocated before tracing cannot be freed (no allocation record).

## Future Enhancements

- [ ] JNI integration to actually replace Java allocator
- [ ] Support for different oracle formats
- [ ] Heap size limits to match GC configurations
- [ ] Integration with gem5 for direct comparison

## License

Same as ElephantTracks (BSD-style)
