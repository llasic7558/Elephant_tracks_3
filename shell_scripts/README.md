# Shell Scripts

This directory contains bash scripts for running ElephantTracks traces, Merlin simulations, benchmarks, and analysis workflows.

## 🔬 Analysis & Debugging

### `analyze_trace_composition.sh`
**Purpose**: Analyze the composition and statistics of ElephantTracks trace files.

**What it does**:
- Counts total records and file size
- Shows distribution of record types (M, E, N, A, U, D, W)
- Calculates percentages for each record type
- Estimates impact of removing certain record types
- Samples first million records for quick analysis

**Usage**:
```bash
./analyze_trace_composition.sh [trace_file] [sample_size]

# Examples:
./analyze_trace_composition.sh trace
./analyze_trace_composition.sh trace 500000
```

**Output**:
```
Total records: 15234567
File size: 2.3G

Record type distribution (from first 1000000 records):
  M:    450000 records (45.0%)
  E:    450000 records (45.0%)
  N:     50000 records (5.0%)
  A:     30000 records (3.0%)
  U:     20000 records (2.0%)
```

**Use case**: Understanding trace composition before processing, estimating memory requirements

---

### `compare_online_offline.sh`
**Purpose**: Compare online (MerlinTracker) vs offline (MerlinDeathTracker) Merlin implementations.

**What it does**:
- Runs test programs with both online and offline Merlin
- Compares death records produced by each approach
- Verifies equivalence between implementations
- Tests: SimpleTrace, LotsOfAllocs, Methods, NewCall, HelloWorld

**Usage**:
```bash
./compare_online_offline.sh
```

**Output**:
```
Running SimpleTrace with online Merlin...
Running SimpleTrace with offline Merlin...
Comparing death records...
  ✓ Death counts match: 35 deaths
  ✓ Object IDs match
  ✓ Timestamps match
```

**Use case**: Validating that offline Merlin produces same results as online version

---

## 🔄 Trace Processing

### `convert_metadata.sh`
**Purpose**: Convert ET3 metadata format to ET2 simulator format.

**What it does**:
- Converts `classs.list` → `classes.txt` (format: `ID ClassName`)
- Converts `fields.list` → `fields.txt` (format: `ID ClassName fieldName`)
- Converts `methods.list` → `methods.txt` (format: `ID ClassName methodName`)
- Required for running ET2 simulator on ET3 traces

**Usage**:
```bash
./convert_metadata.sh <trace_directory>

# Example:
./convert_metadata.sh pipeline_results/SimpleTrace
```

**Input format** (ET3):
```
ClassName,ID
ClassName#fieldName,ID
ClassName#methodName,ID
```

**Output format** (ET2):
```
ID ClassName
ID ClassName fieldName
ID ClassName methodName
```

**Use case**: Preprocessing ET3 traces before running Merlin simulator

---

### `run_simulator.sh`
**Purpose**: Complete workflow to run ET2 Merlin simulator on ET3 traces.

**What it does**:
1. Converts metadata files (calls `convert_metadata.sh`)
2. Filters trace (removes D records, keeps M/E/N/A/U/W)
3. Runs Merlin simulator to compute death times
4. Outputs `simulator_output.log` with death records

**Usage**:
```bash
./run_simulator.sh <trace_directory>

# Example:
./run_simulator.sh pipeline_results/SimpleTrace
```

**Output files**:
- `trace_filtered` - Filtered trace without death records
- `simulator_output.log` - Death records with timestamps
- `classes.txt`, `fields.txt`, `methods.txt` - Converted metadata

**Use case**: Running Merlin algorithm to compute object death times

---

### `create_oracle_trace.sh`
**Purpose**: Create oracle trace with death records from simulator.

**What it does**:
- Runs Merlin simulator on trace
- Captures death records
- Creates oracle with allocation and death events
- Logs simulator output for debugging

**Usage**:
```bash
./create_oracle_trace.sh <trace_directory>

# Example:
./create_oracle_trace.sh pipeline_results/SimpleTrace_simulator_mode
```

**Output**:
- `oracle_trace_<name>/` - Directory with oracle files
- `simulator_run.log` - Simulator execution log
- Death records with format: `D <obj-id> at time <time> (size: <size> bytes, type: ...)`

**Use case**: Building oracle for Hertz-Berger experiments

---

## 🧪 Testing & Validation

### `run_all_tests_pipeline.sh`
**Purpose**: Run complete ET3 offline pipeline on all test programs.

**What it does**:
1. Generates runtime traces (no deaths) for all test programs
2. Adds deaths offline with MerlinDeathTracker
3. Reorders deaths to correct temporal positions
4. Builds oracle for gem5 simulation
5. Runs all tests: SimpleTrace, HelloWorld, Methods, NewCall, LotsOfAllocs

**Usage**:
```bash
./run_all_tests_pipeline.sh
```

**Steps for each test**:
```
[1/5] SimpleTrace
  ✓ Generated trace (1234 records)
  ✓ Added deaths (35 deaths)
  ✓ Reordered deaths
  ✓ Built oracle
  ✓ Validated
```

**Output**: `pipeline_results/<test_name>/` for each test

**Use case**: Comprehensive testing of entire ET3 + Merlin pipeline

---

### `test_hertz_berger_agent.sh`
**Purpose**: Test the Hertz-Berger JVMTI agent end-to-end.

**What it does**:
1. Builds the JVMTI agent (`libHertzBergerAgent.so` or `.dylib`)
2. Verifies oracle exists
3. Compiles SimpleTrace if needed
4. Runs SimpleTrace with agent
5. Shows allocation/deallocation statistics

**Usage**:
```bash
./test_hertz_berger_agent.sh
```

**Output**:
```
[Step 1/4] Building JVMTI agent...
✓ Agent compiled: libHertzBergerAgent.dylib

[Step 2/4] Checking for oracle...
✓ Oracle found with 35 death records

[Step 3/4] Checking SimpleTrace...
✓ SimpleTrace ready

[Step 4/4] Running SimpleTrace with Hertz-Berger agent...
[Alloc] Object 1535128843 (24 bytes) at time 1
[Free] Object 1535128843 (24 bytes) at time 4 (lifetime: 3)
...
✓ Test complete!
```

**Use case**: Validating Hertz-Berger agent implementation

---

## 🏃 Benchmarks

### `run_dacapo.sh`
**Purpose**: Run DaCapo benchmarks with ET2/ET3 instrumentation.

**What it does**:
- Runs any DaCapo benchmark with ElephantTracks agent
- Configurable workload size (small, default, large)
- Configurable iteration count
- Captures traces and metadata

**Usage**:
```bash
./run_dacapo.sh <benchmark> [size] [iterations]

# Examples:
./run_dacapo.sh avrora small 1
./run_dacapo.sh luindex default 3
./run_dacapo.sh xalan large 5
```

**Available benchmarks**:
- avrora, batik, biojava, cassandra, eclipse, fop, graphchi, h2, h2o, jme
- jython, kafka, luindex, lusearch, pmd, spring, sunflow, tomcat
- tradebeans, tradesoap, xalan, zxing

**Output**: `dacapo_results/<benchmark>_<size>/`
- `trace` - ElephantTracks trace
- `classs.list`, `fields.list`, `methods.list` - Metadata
- Benchmark execution logs

**Use case**: Generating traces for real-world Java benchmarks

---

## 🧹 Maintenance

### `cleanup_obsolete_files.sh`
**Purpose**: Remove obsolete files from incorrect Hertz-Berger implementation.

**What it does**:
- Identifies files from wrong trace-replay approach
- Lists obsolete TraceReplayer files
- Lists obsolete documentation
- Safely deletes with user confirmation

**Usage**:
```bash
./cleanup_obsolete_files.sh
```

**Will remove**:
- `gem5-simulation/src/TraceReplayer*.c/cpp` (wrong approach)
- Old Hertz-Berger documentation (describes wrong methodology)
- Old test results

**Interactive**:
```
Files to delete: 7
Directories to delete: 1

WARNING: This will permanently delete the above files!
Do you want to proceed with deletion? (y/N):
```

**Use case**: Cleaning up after switching to correct JVMTI agent approach

---

### `run_hertz_berger_experiment.sh`
**Purpose**: Run complete Hertz-Berger experiment (OBSOLETE - empty file).

**Status**: ⚠️ **OBSOLETE** - This script was for the wrong trace-replay approach.

**Replacement**: Use `test_hertz_berger_agent.sh` instead with the JVMTI agent.

**Should be removed**: Yes, part of cleanup

---

## 📋 Workflow Examples

### Complete Trace → Oracle Pipeline

```bash
# 1. Run program with ElephantTracks
java -javaagent:et3-agent.jar -cp java SimpleTrace
# Output: trace, metadata files

# 2. Run Merlin simulator
./run_simulator.sh pipeline_results/SimpleTrace
# Output: simulator_output.log with deaths

# 3. Build oracle
python3 ../python_scripts/build_oracle.py trace --output oracle.txt

# 4. Convert to CSV for analysis
python3 ../python_scripts/oracle_to_csv.py oracle.txt > oracle.csv
```

### DaCapo Benchmark Analysis

```bash
# 1. Run benchmark with tracing
./run_dacapo.sh avrora small 1
# Output: dacapo_results/avrora_small/

# 2. Analyze trace composition
./analyze_trace_composition.sh dacapo_results/avrora_small/trace

# 3. Run simulator
./run_simulator.sh dacapo_results/avrora_small

# 4. Create oracle
./create_oracle_trace.sh dacapo_results/avrora_small
```

### Hertz-Berger Experiment

```bash
# 1. Generate oracle (if not already done)
java -javaagent:et3-agent.jar -cp java SimpleTrace
./run_simulator.sh pipeline_results/SimpleTrace

# 2. Test agent
./test_hertz_berger_agent.sh

# 3. Run with agent (explicit memory management)
java -agentpath:../hertz-berger-agent/libHertzBergerAgent.so=oracle.log \
     -cp java SimpleTrace

# 4. Run without agent (garbage collection)
java -cp java SimpleTrace

# 5. Compare results
```

### Complete Test Suite

```bash
# Run all tests through complete pipeline
./run_all_tests_pipeline.sh

# Compare online vs offline Merlin
./compare_online_offline.sh

# Analyze each test's trace
for test in SimpleTrace HelloWorld Methods NewCall LotsOfAllocs; do
    ./analyze_trace_composition.sh pipeline_results/$test/trace
done
```

---

## 🔧 Script Dependencies

### Prerequisites

Most scripts require:
- Java 8+ (for running programs)
- ElephantTracks agent (ET3)
- Merlin simulator (compiled)
- Python 3 (for some processing scripts)

### Build Requirements

```bash
# Build ET3 agent
cd javassist-inst/et2-instrumenter
mvn clean package

# Build Merlin simulator
cd simulator
mkdir build && cd build
cmake ..
make

# Build Hertz-Berger agent
cd hertz-berger-agent
make
```

---

## 📊 Script Relationships

```
┌─────────────────────────────────────────────────┐
│  Trace Generation                               │
│  ─────────────────────────────────────────────  │
│  run_dacapo.sh                                  │
│  run_all_tests_pipeline.sh                      │
│         ↓                                       │
│    [trace files]                                │
└─────────────────┬───────────────────────────────┘
                  │
┌─────────────────▼───────────────────────────────┐
│  Trace Analysis                                 │
│  ─────────────────────────────────────────────  │
│  analyze_trace_composition.sh                   │
│  convert_metadata.sh                            │
└─────────────────┬───────────────────────────────┘
                  │
┌─────────────────▼───────────────────────────────┐
│  Merlin Simulation                              │
│  ─────────────────────────────────────────────  │
│  run_simulator.sh                               │
│  create_oracle_trace.sh                         │
│         ↓                                       │
│  [simulator_output.log with deaths]             │
└─────────────────┬───────────────────────────────┘
                  │
┌─────────────────▼───────────────────────────────┐
│  Oracle Building                                │
│  ─────────────────────────────────────────────  │
│  Python scripts (build_oracle.py, etc.)         │
│         ↓                                       │
│    [oracle files]                               │
└─────────────────┬───────────────────────────────┘
                  │
┌─────────────────▼───────────────────────────────┐
│  Hertz-Berger Experiments                       │
│  ─────────────────────────────────────────────  │
│  test_hertz_berger_agent.sh                     │
│  (JVMTI agent with oracle)                      │
└─────────────────────────────────────────────────┘

┌─────────────────────────────────────────────────┐
│  Testing & Validation                           │
│  ─────────────────────────────────────────────  │
│  compare_online_offline.sh                      │
│  run_all_tests_pipeline.sh                      │
└─────────────────────────────────────────────────┘

┌─────────────────────────────────────────────────┐
│  Maintenance                                    │
│  ─────────────────────────────────────────────  │
│  cleanup_obsolete_files.sh                      │
└─────────────────────────────────────────────────┘
```

---

## 🐛 Troubleshooting

### "Agent JAR not found"
```bash
# Build the agent
cd javassist-inst/et2-instrumenter
mvn clean package
cd ../..
```

### "Simulator not found"
```bash
# Build the simulator
cd simulator
mkdir build && cd build
cmake ..
make
cd ../..
```

### "Metadata conversion failed"
- Ensure trace directory has `classs.list`, `fields.list`, `methods.list`
- Check file format (should be CSV: `ClassName,ID`)

### "Oracle has no death records"
- Verify simulator ran successfully
- Check `simulator_output.log` for errors
- Ensure trace has allocations (N and A records)

### "Permission denied"
```bash
# Make scripts executable
chmod +x shell_scripts/*.sh
```

---

## 💡 Tips

1. **Always check prerequisites**: Run scripts from project root directory
2. **Use absolute paths**: Some scripts expect specific directory structure
3. **Check output directories**: Most scripts create output in `pipeline_results/` or similar
4. **Verbose mode**: Many scripts support verbose output for debugging
5. **Test on small programs first**: Use SimpleTrace before running large benchmarks
6. **Monitor disk space**: Traces can be very large (GBs for DaCapo benchmarks)

---

## 📚 Related Documentation

- **ElephantTracks**: See `../docs/reference/et2docs.md`
- **Merlin Algorithm**: See `../docs/reference/SIMULATOR_DEATH_TIMES_EXPLANATION.md`
- **Hertz-Berger**: See `../docs/implementation/HERTZ_BERGER_CORRECT_APPROACH.md`
- **Python Scripts**: See `../python_scripts/README.md`

---

## 🎯 Quick Reference

| Task | Script |
|------|--------|
| Analyze trace composition | `analyze_trace_composition.sh` |
| Convert ET3 → ET2 metadata | `convert_metadata.sh` |
| Run Merlin simulator | `run_simulator.sh` |
| Create oracle | `create_oracle_trace.sh` |
| Run DaCapo benchmark | `run_dacapo.sh` |
| Test complete pipeline | `run_all_tests_pipeline.sh` |
| Compare Merlin modes | `compare_online_offline.sh` |
| Test Hertz-Berger agent | `test_hertz_berger_agent.sh` |
| Clean obsolete files | `cleanup_obsolete_files.sh` |

---

## 📧 Support

For issues:
1. Check script help: `./script.sh` (without arguments)
2. Review error messages in output logs
3. Verify prerequisites are installed
4. Check related documentation in `../docs/`
