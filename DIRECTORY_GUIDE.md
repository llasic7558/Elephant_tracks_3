# Directory Guide

Quick reference for understanding and using this repository.

---

## 📁 Core Directories

### `javassist-inst/et2-instrumenter/`
**ElephantTracks 3 (ET3) Java Agent** - Traces Java program execution

**Build**:
```bash
cd javassist-inst/et2-instrumenter
mvn clean package
```

**Run**:
```bash
# Trace a Java program
java -javaagent:javassist-inst/et2-instrumenter/target/instrumenter-1.0-SNAPSHOT-jar-with-dependencies.jar \
     -cp java YourProgram

# Output: trace, classs.list, fields.list, methods.list
```

**What it does**: Instruments Java bytecode to record allocations, method calls, field updates

---

### `simulator/`
**Merlin Algorithm** - Computes object death times from traces

**Build**:
```bash
cd simulator
mkdir build && cd build
cmake ..
make
```

**Run**:
```bash
# Convert metadata first (ET3 → ET2 format)
./shell_scripts/convert_metadata.sh <trace_directory>

# Run simulator
cat trace_filtered | simulator/build/simulator SIM \
    classes.txt fields.txt methods.txt \
    output_base NOCYCLE NOOBJDEBUG \
    ProgramName main

# Output: simulator_output.log with death records
```

**What it does**: Analyzes traces to determine when objects become unreachable (die)

---

### `hertz-berger-agent/`
**JVMTI Agent** - Oracle-guided explicit memory management

**Build**:
```bash
cd hertz-berger-agent
make
```

**Run**:
```bash
# Run Java program with explicit malloc/free (instead of GC)
java -agentpath:./hertz-berger-agent/libHertzBergerAgent.so=simulator_output.log \
     -cp java YourProgram
```

**What it does**: Replaces Java GC with explicit memory management using oracle death times

---

### `experiments/`
**Automated Experimental Pipeline** - Heap size sweep experiments

**Run**:
```bash
cd experiments
./run_experiment.sh
```

**What it does**: 
1. Finds minimum heap size (binary search)
2. Runs benchmarks at 1.5×, 2×, 3×, 4×, 5× minimum heap
3. Processes traces with Merlin
4. Runs gem5 simulations
5. Generates analysis graphs

---

## 📜 Script Directories

### `shell_scripts/`
Automation scripts for tracing, simulation, and testing

**Key scripts**:
- `run_simulator.sh` - Run Merlin simulator on trace
- `run_dacapo.sh` - Run DaCapo benchmarks with ET3
- `test_hertz_berger_agent.sh` - Test JVMTI agent
- `convert_metadata.sh` - Convert ET3 → ET2 metadata format

See `shell_scripts/README.md` for details.

---

### `python_scripts/`
Analysis and oracle building scripts

**Key scripts**:
- `build_oracle.py` - Build oracle from trace + deaths
- `analyze_results.py` - Analyze gem5 simulation results
- `reorder_deaths.py` - Reorder death records temporally

See `python_scripts/README.md` for details.

---

## 📚 Documentation

### `docs/`
Current documentation

**Structure**:
- `getting-started/` - Build, run, test guides
- `implementation/` - Technical details, Hertz-Berger methodology
- `reference/` - Trace formats, simulator analysis, DaCapo usage
- `development/` - Bug fixes, oracle construction

---

### `docs-archive/`
Historical documentation (evolution of project)

**Contains**: Design decisions, bug analyses, mode comparisons (online vs offline Merlin)

---

## 🧪 Test & Example Directories

### `java/`
Test Java programs

**Programs**:
- `SimpleTrace.java` - Basic allocation test
- `LotsOfAllocs.java` - 1000 allocations (benchmark)
- `HelloWorld.java`, `Methods.java`, `NewCall.java` - Various tests

**Run**:
```bash
javac java/*.java
java -javaagent:et3-agent.jar -cp java SimpleTrace
```

---

### `pipeline_results/`
Output directory for trace processing results

**Structure**:
```
pipeline_results/
└── <program_name>/
    ├── trace
    ├── simulator_output.log
    └── metadata files
```

---

## 🔧 Build & Utility Directories

### `gem5-simulation/`
Gem5 microarchitecture simulation files

**Contains**: Trace replayer, gem5 configs, analysis scripts

---

### `build/`
Build output directory (generated)

---

### `asm-instrument/`
ASM bytecode instrumentation utilities

---

## 🗄️ Archive Directories

### `z-ARCHIVE/`
Deprecated code and old implementations

**Contains**:
- ET2 JVMTI/JNIF agent (replaced by ET3)
- Old build files (CMake, Makefile)
- Deprecated Java files

**Status**: Historical reference only, not used

---

### `manual_test/`, `scratch/`, `scripts/`, `test_results/`
Temporary/experimental directories

---

## 📄 Root Files

### `ARCHITECTURE.md`
**Comprehensive architecture documentation**

Covers:
- System overview (3-phase pipeline)
- Component details (ET3, Merlin, JVMTI agent)
- Experimental pipeline (5 steps)
- Data flow and formats

---

### `Readme.md`
Project overview and history (ET1 → ET2 → ET3)

---

### `LICENSE`
Project license

---

### `requirements.txt`
Python dependencies

```bash
pip install -r requirements.txt
```

---

## 🚀 Quick Start Workflow

### 1. Build Everything

```bash
# Build ET3 agent
cd javassist-inst/et2-instrumenter
mvn clean package
cd ../..

# Build Merlin simulator
cd simulator
mkdir build && cd build
cmake ..
make
cd ../..

# Build Hertz-Berger agent
cd hertz-berger-agent
make
cd ..
```

---

### 2. Run a Simple Trace

```bash
# Compile test program
javac java/SimpleTrace.java

# Run with ET3 agent
java -javaagent:javassist-inst/et2-instrumenter/target/instrumenter-1.0-SNAPSHOT-jar-with-dependencies.jar \
     -cp java SimpleTrace

# Output: trace, classs.list, fields.list, methods.list
```

---

### 3. Compute Death Times

```bash
# Create output directory
mkdir -p pipeline_results/SimpleTrace
mv trace classs.list fields.list methods.list pipeline_results/SimpleTrace/

# Run simulator
./shell_scripts/run_simulator.sh pipeline_results/SimpleTrace

# Output: simulator_output.log with death records
```

---

### 4. Run with Explicit Memory Management

```bash
# Test Hertz-Berger agent
./shell_scripts/test_hertz_berger_agent.sh

# Or run manually
java -agentpath:./hertz-berger-agent/libHertzBergerAgent.so=pipeline_results/SimpleTrace/simulator_output.log \
     -cp java SimpleTrace
```

---

### 5. Run Full Experiment

```bash
cd experiments
./run_experiment.sh

# Output: experiment_results/<timestamp>/ with analysis graphs
```

---

## 📊 Directory Tree

```
et2-java/
├── javassist-inst/          # ET3 Java agent (Javassist)
├── simulator/               # Merlin algorithm (C++)
├── hertz-berger-agent/      # JVMTI agent (explicit memory)
├── experiments/             # Automated experimental pipeline
├── shell_scripts/           # Automation scripts
├── python_scripts/          # Analysis scripts
├── docs/                    # Current documentation
├── docs-archive/            # Historical documentation
├── java/                    # Test programs
├── pipeline_results/        # Output directory
├── gem5-simulation/         # gem5 files
├── z-ARCHIVE/               # Deprecated code (ET2)
├── ARCHITECTURE.md          # Architecture guide
├── DIRECTORY_GUIDE.md       # This file
└── Readme.md                # Project overview
```

---

## 🎯 Common Tasks

### Trace a Java Program
```bash
java -javaagent:javassist-inst/et2-instrumenter/target/instrumenter-1.0-SNAPSHOT-jar-with-dependencies.jar \
     -cp <classpath> YourProgram
```

### Run Merlin Simulator
```bash
./shell_scripts/run_simulator.sh <trace_directory>
```

### Run DaCapo Benchmark
```bash
./shell_scripts/run_dacapo.sh avrora small 1
```

### Test Hertz-Berger Agent
```bash
./shell_scripts/test_hertz_berger_agent.sh
```

### Run Complete Experiment
```bash
cd experiments && ./run_experiment.sh
```

---

## 📖 Further Reading

- **Architecture**: See `ARCHITECTURE.md` for detailed system design
- **Shell Scripts**: See `shell_scripts/README.md` for script documentation
- **Python Scripts**: See `python_scripts/README.md` for analysis tools
- **Experiments**: See `experiments/README.md` for experimental pipeline
- **Hertz-Berger**: See `hertz-berger-agent/README.md` for JVMTI agent details
- **Implementation**: See `docs/implementation/` for technical details

---

## 💡 Tips

- **Start small**: Use `SimpleTrace.java` before running large benchmarks
- **Check output**: Verify `trace` file is generated before running simulator
- **Use scripts**: Shell scripts automate common workflows
- **Read logs**: Check `simulator_output.log` for death records
- **Experiments**: Use `experiments/` for automated heap size sweeps

---

## 🐛 Troubleshooting

**No trace generated?**
- Check ET3 agent JAR exists: `javassist-inst/et2-instrumenter/target/instrumenter-1.0-SNAPSHOT-jar-with-dependencies.jar`
- Build with: `cd javassist-inst/et2-instrumenter && mvn clean package`

**Simulator not found?**
- Build simulator: `cd simulator && mkdir build && cd build && cmake .. && make`

**No death records?**
- Verify trace has allocations (N/A records)
- Check `simulator_output.log` for errors
- Run with: `./shell_scripts/run_simulator.sh <trace_directory>`

**Agent won't load?**
- Use full path: `-agentpath:/full/path/to/libHertzBergerAgent.so=oracle.log`
- Check agent built: `cd hertz-berger-agent && make`
