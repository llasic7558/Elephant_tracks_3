# Python Scripts

This directory contains Python utilities for processing ElephantTracks traces, building oracles, and analyzing results.

## 📊 Analysis & Visualization

### `analyze_results.py`
**Purpose**: Analyze and compare gem5 simulation results for explicit memory management vs garbage collection.

**What it does**:
- Parses gem5 `stats.txt` files
- Extracts performance metrics (cycles, cache miss rates, TLB behavior)
- Compares explicit memory management vs GC configurations
- Generates comparison plots

**Usage**:
```bash
python3 analyze_results.py --explicit results/explicit/stats.txt \
                           --gc results/gc/stats.txt \
                           --output comparison.png
```

**Output**: Performance comparison graphs and statistical analysis

---

### `create_hertz_berger_plot.py`
**Purpose**: Create Hertz-Berger style comparison plots showing GC vs explicit memory management.

**What it does**:
- Plots normalized performance vs heap size multiplier
- Shows the classic result: "GC needs 5x memory to match explicit performance"
- Generates publication-quality graphs

**Usage**:
```bash
python3 create_hertz_berger_plot.py --data results.json --output hertz_berger.png
```

**Output**: Hertz-Berger comparison graph (X: heap multiplier, Y: normalized cycles)

---

## 🔮 Oracle Building

### `build_oracle.py`
**Purpose**: Build oracle event stream from ElephantTracks trace + Merlin death records.

**What it does**:
- Reads ET3 trace file (allocations, method calls, field updates)
- Extracts Merlin death records (D lines)
- Constructs temporal sequence of alloc/free events
- Outputs oracle with allocation and death times

**Usage**:
```bash
python3 build_oracle.py trace_with_deaths.txt --output oracle.txt --verbose
```

**Input**: ET3 trace with death records appended  
**Output**: Oracle event stream (timestamp, event_type, object_id, size, etc.)

**Example output**:
```
t0: alloc(id=1535128843, size=24, site=62, thread=1950409828)
t1: alloc(id=1836778768, size=16, site=45, thread=1950409828)
t4: free(id=1535128843, size=24)
```

---

### `build_true_oracle.py`
**Purpose**: Alternative oracle builder with simplified format.

**What it does**:
- Similar to `build_oracle.py` but with cleaner output format
- Focuses on essential information (id, size, site, thread)
- Easier to parse for downstream tools

**Usage**:
```bash
python3 build_true_oracle.py trace_with_deaths.txt > oracle_simple.txt
```

**Output**: Simplified oracle format

---

### `oracle_to_csv.py`
**Purpose**: Convert oracle event stream to CSV format for analysis.

**What it does**:
- Parses oracle text format
- Converts to CSV with columns: event_idx, event_type, obj_id, size, site, thread
- Enables analysis in Excel, pandas, R, etc.

**Usage**:
```bash
python3 oracle_to_csv.py oracle.txt > oracle.csv
```

**Output CSV columns**:
```
event_idx,event_type,obj_id,size,site,thread
0,alloc,1535128843,24,62,1950409828
1,alloc,1836778768,16,45,1950409828
4,free,1535128843,24,,
```

---

## 🔄 Trace Processing

### `reorder_deaths.py`
**Purpose**: Reorder death records into correct temporal positions in trace.

**What it does**:
- Merlin appends all deaths to end of trace with timestamps
- This script inserts deaths at their correct logical clock positions
- Maintains temporal ordering based on method entry/exit events

**Usage**:
```bash
python3 reorder_deaths.py trace_with_deaths.txt trace_reordered.txt --verbose
```

**Why needed**: The Merlin offline algorithm outputs deaths at the end. For some analyses, you need deaths interleaved with allocations at the correct time.

**Logical clock**: Increments at:
- Method Entry (M records)
- Method Exit (E records)

---

### `merge_deaths_correct.py`
**Purpose**: Correctly merge death records into trace by understanding simulator's time counter.

**What it does**:
- Maps event indices to simulator's internal time counter
- Inserts death records at correct positions
- Handles edge cases (phantom objects, concurrent threads)

**Usage**:
```bash
python3 merge_deaths_correct.py trace.txt deaths.txt > merged_trace.txt
```

**Difference from `reorder_deaths.py`**: This script handles the mapping between event indices and the simulator's time counter more carefully.

---

## 🧪 Testing

### `et2_tests.py`
**Purpose**: Pytest functional tests for ElephantTracks agent.

**What it does**:
- Runs Java programs with ET2/ET3 agent
- Verifies trace output format
- Tests allocation tracking, method tracing, field updates
- Validates agent functionality

**Usage**:
```bash
pytest et2_tests.py --java_path=/path/to/java --agent_path=/path/to/et2
```

**Tests**:
- Agent loading
- Trace file generation
- Record format validation
- Multi-threaded programs

---

### `conftest.py`
**Purpose**: Pytest configuration for ET2 tests.

**What it does**:
- Defines command-line parameters for pytest
- Configures `--java_path` and `--agent_path` options
- Sets up test fixtures

**Usage**: Automatically loaded by pytest when running `et2_tests.py`

**Parameters**:
- `--java_path`: Path to Java 8 binary
- `--agent_path`: Path to ElephantTracks directory

---

### `test_merge_debug.py`
**Purpose**: Debug script for testing death record merging.

**What it does**:
- Parses death records from simulator output
- Validates death record format
- Helps debug merge issues
- Quick sanity checks

**Usage**:
```bash
python3 test_merge_debug.py
```

**Use case**: When death records aren't merging correctly, run this to inspect the parsed data.

---

## 📋 Workflow Examples

### Complete Oracle Generation Pipeline

```bash
# 1. Run ElephantTracks to generate trace
java -javaagent:et3-agent.jar -cp java SimpleTrace
# Output: trace

# 2. Run Merlin simulator to compute deaths
./simulator < trace > simulator_output.log
# Output: simulator_output.log with death records

# 3. Build oracle from trace + deaths
python3 python_scripts/build_oracle.py trace --output oracle.txt

# 4. Convert to CSV for analysis
python3 python_scripts/oracle_to_csv.py oracle.txt > oracle.csv
```

### gem5 Analysis Pipeline

```bash
# 1. Run gem5 simulations (explicit and GC)
gem5.opt configs/se.py --cmd=java --options="..." 
# Output: m5out/stats.txt

# 2. Analyze results
python3 python_scripts/analyze_results.py \
    --explicit explicit/stats.txt \
    --gc gc/stats.txt \
    --output comparison.png

# 3. Create Hertz-Berger plot
python3 python_scripts/create_hertz_berger_plot.py \
    --data results.json \
    --output hertz_berger.png
```

### Trace Processing Pipeline

```bash
# 1. Reorder deaths into temporal order
python3 python_scripts/reorder_deaths.py \
    trace_with_deaths.txt \
    trace_reordered.txt

# 2. Build oracle
python3 python_scripts/build_oracle.py \
    trace_reordered.txt \
    --output oracle.txt

# 3. Convert to CSV
python3 python_scripts/oracle_to_csv.py oracle.txt > oracle.csv
```

---

## 🔧 Dependencies

Most scripts require:
```bash
pip install -r ../requirements.txt
```

Common dependencies:
- `matplotlib` - For plotting
- `numpy` - For numerical analysis
- `pytest` - For testing (optional)

---

## 📝 File Relationships

```
ElephantTracks Trace
        ↓
    [trace file]
        ↓
Merlin Simulator
        ↓
[simulator_output.log with deaths]
        ↓
    ┌───┴───┐
    ↓       ↓
build_oracle.py  reorder_deaths.py
    ↓       ↓
[oracle.txt]
    ↓
oracle_to_csv.py
    ↓
[oracle.csv]
    ↓
analyze_results.py / create_hertz_berger_plot.py
    ↓
[graphs & analysis]
```

---

## 🐛 Troubleshooting

### "No death records found"
- Check that simulator output has lines starting with `D`
- Verify death record format: `D <obj-id> at time <time> (size: <size> bytes, type: ...)`

### "Event index mismatch"
- Use `merge_deaths_correct.py` instead of `reorder_deaths.py`
- Check logical clock increments (M and E records)

### "CSV parsing error"
- Verify oracle format matches expected pattern
- Check for special characters in object types

### "Plot generation fails"
- Ensure matplotlib is installed: `pip install matplotlib`
- Check that input data has required fields

---

## 📚 Related Documentation

- **ElephantTracks**: See `../docs/reference/et2docs.md`
- **Merlin Algorithm**: See `../docs/reference/SIMULATOR_DEATH_TIMES_EXPLANATION.md`
- **Hertz-Berger Methodology**: See `../docs/implementation/HERTZ_BERGER_CORRECT_APPROACH.md`
- **Oracle Format**: See `../docs/reference/PHANTOM_OBJECTS_ANALYSIS.md`

---

## 🎯 Quick Reference

| Task | Script |
|------|--------|
| Build oracle from trace | `build_oracle.py` |
| Reorder deaths temporally | `reorder_deaths.py` |
| Convert oracle to CSV | `oracle_to_csv.py` |
| Analyze gem5 results | `analyze_results.py` |
| Create comparison plots | `create_hertz_berger_plot.py` |
| Test ET agent | `et2_tests.py` |
| Debug death merging | `test_merge_debug.py` |

---

## 💡 Tips

1. **Always validate oracle**: Check that allocations and deaths are paired correctly
2. **Use verbose mode**: Most scripts have `--verbose` flag for debugging
3. **Check timestamps**: Ensure death times are after allocation times
4. **Phantom objects**: Some objects die without allocation records (allocated before tracing)
5. **CSV for analysis**: Convert to CSV for easier analysis in pandas/Excel

---

## 📧 Support

For issues or questions:
1. Check script docstrings: `python3 script.py --help`
2. Review related documentation in `../docs/`
3. Check trace format in ElephantTracks documentation
