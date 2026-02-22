# Quick Start Guide - ElephantTracks Experiments

## What This Does

This experimental pipeline automates the complete workflow for your honors thesis research on memory management performance using ElephantTracks and gem5.

**Your Research Question**: How does heap size affect Java GC performance, and how does this compare to explicit memory management at the microarchitectural level?

## 3-Minute Setup

### 1. Prerequisites Check

```bash
# Check Java 21
java -version  # Should show version 21

# Check ElephantTracks agent is built
ls ../javassist-inst/et2-instrumenter/target/instrumenter-1.0-SNAPSHOT-jar-with-dependencies.jar

# If not built:
cd ../javassist-inst/et2-instrumenter
mvn clean package
cd ../../experiments
```

### 2. Run the Experiment

```bash
cd /Users/luka/Desktop/Honors_Thesis/et2-java/experiments
./run_experiment.sh
```

That's it! The pipeline will run for approximately 5-15 minutes depending on your machine.

## What Happens

### The Pipeline Executes 5 Steps:

**Step 1** (1-2 min): Find minimum heap size for LotsOfAllocs
- Binary search from 1 MB to 512 MB
- Tests with G1GC until program completes successfully
- Saves baseline: e.g., 15 MB minimum

**Step 2** (3-5 min): Run benchmarks at 5 heap sizes
- Uninstrumented: 1.5×, 2×, 3×, 4×, 5× minimum heap
- Instrumented: Same sizes with ElephantTracks tracing
- Collects: runtime, GC time, GC count, traces

**Step 3** (1-2 min): Process traces
- Add death records with Merlin algorithm
- Reorder deaths to temporal positions  
- Build oracle CSV files for gem5

**Step 4** (2-5 min): gem5 simulation
- Replay oracles in architectural simulator
- Measure cache misses, CPI, IPC, DRAM bandwidth
- Note: Requires Docker with gem5 image

**Step 5** (30 sec): Analyze results
- Generate comparative analysis
- Create plots (runtime, GC time, time-space tradeoff)
- Export CSV data

## Results Location

Everything goes into a timestamped directory:

```
experiment_results/20241118_174530/
├── step1_min_heap/
│   └── min_heap_config.txt        ← Shows minimum heap (e.g., 15 MB)
├── step2_native_gc/
│   ├── uninstrumented/            ← Baseline Java performance
│   ├── instrumented/              ← With ElephantTracks
│   └── summary.txt                ← Performance table
├── step3_processed_traces/
│   ├── 1.5x/, 2.0x/, ...
│   └── master_summary.txt         ← Trace statistics
├── step4_gem5_simulation/
│   ├── 1.5x/, 2.0x/, ...
│   └── master_summary.txt         ← Simulation results
├── analysis/
│   ├── summary_report.txt         ← READ THIS FIRST
│   ├── plots/                     ← Graphs for your thesis
│   │   ├── runtime_vs_heap.png
│   │   ├── gc_time_vs_heap.png
│   │   └── time_space_tradeoff.png
│   └── csv/                       ← Data for Excel/R
└── experiment.log                 ← Full pipeline log
```

## Your Key Results

After the pipeline completes, open:

**`analysis/summary_report.txt`** - Shows the time-space tradeoff table
**`analysis/plots/`** - Contains publication-ready graphs

## Common Issues

### "Agent JAR not found"
```bash
cd ../javassist-inst/et2-instrumenter
mvn clean package
```

### "Docker not found" (Step 4)
Skip gem5 simulation for now:
```bash
./run_experiment.sh --skip-step 4
```
You can still get Steps 1-3 results (Java performance and traces).

### "matplotlib not available"
```bash
pip3 install matplotlib numpy
```
Or run without plots (text reports still generated).

## Running Specific Steps

```bash
# Only calculate minimum heap
./run_experiment.sh --only-step 1

# Only run Java benchmarks  
./run_experiment.sh --only-step 2

# Only analyze (if you already have data)
./run_experiment.sh --only-step 5
```

## For Your Thesis

### Tables You Can Use:
- `step2_native_gc/summary.txt` - Runtime and GC statistics
- `analysis/csv/native_performance.csv` - All metrics in CSV

### Figures You Can Use:
- `analysis/plots/runtime_vs_heap.png` - Shows optimal heap size
- `analysis/plots/time_space_tradeoff.png` - GC overhead analysis
- `analysis/plots/gc_count_vs_heap.png` - GC frequency

### Key Findings to Report:
1. **Minimum heap**: X MB required for LotsOfAllocs
2. **Optimal heap**: ~2-3× minimum provides best tradeoff
3. **GC overhead**: Decreases from Y% at 1.5× to Z% at 5×
4. **Diminishing returns**: Beyond 3×, performance gains are minimal

## Next Steps

1. **Run the experiment**: `./run_experiment.sh`
2. **Review results**: Read `analysis/summary_report.txt`
3. **Use plots**: Copy from `analysis/plots/` to thesis
4. **Customize**: Edit scripts to test different benchmarks

## Getting Help

- **Full documentation**: See `README.md` in this directory
- **ElephantTracks docs**: See `../docs/`
- **gem5 setup**: See `../gem5-simulation/README.md`

---

**Pro Tip**: The pipeline is idempotent. If something fails, fix it and re-run. It will pick up where it left off (or skip completed steps if data exists).
