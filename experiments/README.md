# ElephantTracks + gem5 Experimental Pipeline

This directory contains a complete experimental pipeline for evaluating memory management performance using ElephantTracks and gem5 simulation. The pipeline follows the methodology from the original ElephantTracks paper (Hertz & Berger, 2005) for analyzing time-space tradeoffs.

## Overview

The experimental framework consists of 5 automated steps:

1. **Calculate Minimum Heap Size** - Binary search to find the minimum heap
2. **Run Native GC Benchmarks** - Measure Java performance with G1GC at different heap sizes
3. **Process Traces** - Add death records, reorder, and build oracles
4. **Run gem5 Simulations** - Microarchitectural simulation with oracle replay
5. **Analyze Results** - Generate comparative analysis and visualizations

## Quick Start

### Run Complete Experiment

```bash
cd experiments
./run_experiment.sh
```

This will execute all 5 steps sequentially and generate comprehensive results.

### Run Individual Steps

```bash
# Step 1: Calculate minimum heap
./run_experiment.sh --only-step 1

# Step 2: Run native benchmarks
./run_experiment.sh --only-step 2

# Step 3: Process traces
./run_experiment.sh --only-step 3

# Step 4: Run gem5 simulations
./run_experiment.sh --only-step 4

# Step 5: Analyze results
./run_experiment.sh --only-step 5
```

### Skip Specific Steps

```bash
# Skip gem5 simulation (if gem5 not available)
./run_experiment.sh --skip-step 4
```

## Experimental Design

### Benchmark
- **Program**: `LotsOfAllocs.java` (1000 object allocations, linked list)
- **Java Version**: Java 21
- **GC**: G1GC (Garbage-First Garbage Collector)

### Heap Size Sweep
Following the original ElephantTracks paper methodology:
- **Baseline**: Minimum heap required to run without OutOfMemoryError
- **Multipliers**: 1.5×, 2×, 3×, 4×, 5× minimum heap
- **Purpose**: Study time-space tradeoffs

### Metrics Collected

#### Native Java Performance (Step 2)
- Total runtime (wall-clock time)
- GC time (pause time + concurrent time)
- Mutator time (application execution time)
- GC pause count and distribution
- Peak heap usage / RSS

#### ElephantTracks Instrumentation (Step 2)
- Trace generation (allocation, death, method, field events)
- Instrumentation overhead
- Trace completeness (all allocations tracked)

#### gem5 Microarchitectural Metrics (Step 4)
- CPI (Cycles Per Instruction)
- IPC (Instructions Per Cycle)
- L1/L2/L3 cache miss rates
- TLB miss rates
- DRAM reads/writes
- Memory bandwidth utilization
- Row buffer hits/misses

## Pipeline Details

### Step 1: Calculate Minimum Heap Size

**Script**: `step1_calculate_min_heap.sh`

Uses binary search to find the minimum heap size where the benchmark completes successfully:
- Start range: 1 MB to 512 MB
- Test with G1GC at each size
- Add 10% buffer for stability
- Generate configuration file for subsequent steps

**Output**:
```
step1_min_heap/
├── min_heap_config.txt       # Configuration for Steps 2-5
├── gc_detailed_minheap.log   # Detailed GC log
└── test_*.log                # Binary search test logs
```

### Step 2: Run Native GC Benchmarks

**Script**: `step2_run_native_gc.sh`

Runs the benchmark in two modes at each heap size:

**A. Uninstrumented (Baseline)**
- Pure Java + G1GC
- Measure actual performance
- GC statistics from GC logs
- No tracing overhead

**B. Instrumented (ElephantTracks)**
- Java + ET3 agent
- Generate allocation/death traces
- Measure instrumentation overhead
- Trace used in Step 3

**Output**:
```
step2_native_gc/
├── uninstrumented/
│   ├── 1.5x/
│   │   ├── metrics.txt       # Performance metrics
│   │   ├── gc.log            # GC log
│   │   └── output.txt        # Program output
│   ├── 2.0x/
│   └── ...
├── instrumented/
│   ├── 1.5x/
│   │   ├── trace             # ElephantTracks trace
│   │   ├── metrics.txt
│   │   └── gc.log
│   └── ...
└── summary.txt
```

### Step 3: Process Traces and Generate Oracles

**Script**: `step3_process_traces.sh`

Processes each trace from Step 2:

1. **Add Deaths**: Run MerlinDeathTracker (offline algorithm)
   - Analyzes trace to detect object deaths
   - Appends D (death) records with timestamps

2. **Reorder Deaths**: Run `reorder_deaths.py`
   - Moves death records to correct temporal positions
   - Based on logical clock (method entry/exit)

3. **Build Oracle**: Run `build_oracle.py`
   - Extracts allocation/death events
   - Generates CSV format for gem5
   - Human-readable text format

**Output**:
```
step3_processed_traces/
├── 1.5x/
│   ├── trace                 # Original trace
│   ├── trace_with_deaths     # Deaths added
│   ├── trace_reordered       # Deaths in temporal order
│   ├── oracle.csv            # gem5 input (machine-readable)
│   ├── oracle.txt            # Human-readable oracle
│   └── summary.txt
└── ...
```

### Step 4: gem5 Simulation

**Script**: `step4_gem5_simulate.sh`

Runs gem5 architectural simulation using oracle files:

**Configuration**:
- CPU: Timing CPU @ 2GHz (good balance of speed/accuracy)
- L1 I-Cache: 32 KB
- L1 D-Cache: 32 KB
- L2 Cache: 256 KB
- L3 Cache: 2 MB
- Memory: DDR3-1600, 4 GB

**Execution**:
- Runs in Docker container (gem5 image)
- C++ oracle replayer binary
- Replays allocation/free events from oracle
- Collects microarchitectural statistics

**Output**:
```
step4_gem5_simulation/
├── 1.5x/
│   ├── oracle.csv
│   ├── simulation.log        # Simulation output
│   ├── stats.txt             # gem5 statistics
│   └── summary.txt
└── ...
```

### Step 5: Analyze and Visualize Results

**Script**: `step5_analyze_results.py`

Comprehensive analysis of all experimental data:

**Analyses**:
- Performance scaling with heap size
- GC behavior (time, count, percentage)
- Time-space tradeoffs
- ElephantTracks instrumentation overhead
- gem5 microarchitectural metrics

**Outputs**:
```
analysis/
├── summary_report.txt        # Comprehensive text report
├── plots/
│   ├── runtime_vs_heap.png
│   ├── gc_time_vs_heap.png
│   ├── gc_count_vs_heap.png
│   └── time_space_tradeoff.png
└── csv/
    ├── native_performance.csv
    └── instrumented_performance.csv
```

## Requirements

### Software
- **Java 21** (OpenJDK or Oracle JDK)
- **Maven 3.9+** (for building ElephantTracks)
- **Python 3.6+** (for analysis scripts)
- **Docker** (for gem5 simulation)

### Optional
- **matplotlib** (for plotting): `pip install matplotlib numpy`
- **gem5** (can run in Docker or local installation)

### ElephantTracks Agent
The instrumentation agent must be built before running:
```bash
cd ../javassist-inst/et2-instrumenter
mvn clean package
```

## Results Interpretation

### Time-Space Tradeoff
- **Smaller heaps**: More frequent GC, higher GC overhead, slower runtime
- **Larger heaps**: Less frequent GC, lower GC overhead, faster runtime (diminishing returns)

### Optimal Heap Size
- Balance between memory usage and performance
- Typically 2-3× minimum heap provides good tradeoff
- Beyond 4-5×, improvements are marginal

### GC Behavior with G1GC
- G1GC adapts well to different heap sizes
- Concurrent GC reduces pause times
- Larger heaps allow longer intervals between collections

### ElephantTracks Overhead
- Instrumentation adds runtime overhead (expected)
- Overhead is consistent across heap sizes
- Trace quality: complete allocation and death tracking

## Troubleshooting

### OutOfMemoryError in Step 1
- Increase MAX_HEAP_MB in `step1_calculate_min_heap.sh`
- Check Java version compatibility

### No traces generated in Step 2
- Verify ElephantTracks agent JAR exists
- Check compilation succeeded
- Review `program_output.txt` for errors

### Missing deaths in Step 3
- Ensure MerlinDeathTracker ran successfully
- Check `merlin_output.txt` for warnings
- Verify trace format is correct

### gem5 simulation fails in Step 4
- Verify Docker is running
- Check gem5 Docker image is pulled
- Can skip Step 4 with `--skip-step 4`

### No plots in Step 5
- Install matplotlib: `pip install matplotlib numpy`
- Plots are optional; CSV and text reports still generated

## File Organization

```
experiments/
├── README.md                      # This file
├── run_experiment.sh              # Main orchestration script
├── step1_calculate_min_heap.sh    # Step 1
├── step2_run_native_gc.sh         # Step 2
├── step3_process_traces.sh        # Step 3
├── step4_gem5_simulate.sh         # Step 4
└── step5_analyze_results.py       # Step 5

experiment_results/
└── YYYYMMDD_HHMMSS/               # Timestamped run
    ├── step1_min_heap/
    ├── step2_native_gc/
    ├── step3_processed_traces/
    ├── step4_gem5_simulation/
    ├── analysis/
    └── experiment.log
```

## Example Output

After running the complete pipeline, you'll see:

```
════════════════════════════════════════════════════════════════
  ElephantTracks + gem5 Experimental Pipeline
════════════════════════════════════════════════════════════════

Benchmark: LotsOfAllocs
Minimum heap: 15 MB
Heap sizes: 23 MB, 30 MB, 45 MB, 60 MB, 75 MB

STEP 1: Calculate Minimum Heap Size ✓
STEP 2: Run Native GC Benchmarks ✓
STEP 3: Process Traces ✓
STEP 4: Run gem5 Simulations ✓
STEP 5: Analyze Results ✓

════════════════════════════════════════════════════════════════
  Experiment Complete
════════════════════════════════════════════════════════════════

Results: experiment_results/20241118_174530/
```

## References

- **ElephantTracks**: Hertz, M., & Berger, E. D. (2005). Quantifying the performance of garbage collection vs. explicit memory management. OOPSLA.
- **Merlin Algorithm**: Hertz, M., Blackburn, S. M., Moss, J. E. B., McKinley, K. S., & Stefanović, D. (2006). Generating object lifetime traces with Merlin. ACM TOPLAS.
- **gem5**: Binkert, N., et al. (2011). The gem5 simulator. ACM SIGARCH Computer Architecture News.
- **G1GC**: Detlefs, D., et al. (2004). Garbage-first garbage collection. ISMM.

## Contact

For questions or issues with the experimental framework:
- Check the main project README: `../Readme.md`
- Review documentation: `../docs/`
- Examine test results: `../pipeline_results/`
