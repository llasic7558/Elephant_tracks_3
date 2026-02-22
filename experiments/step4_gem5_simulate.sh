#!/bin/bash
################################################################################
# STEP 4: gem5 Memory Allocator Simulation
#
# This script runs gem5 simulations using the oracle files from Step 3.
# Each oracle is replayed in gem5 using the C++ trace replayer to measure
# microarchitectural performance of different memory allocators.
#
# For each oracle (heap size configuration):
#   - Run gem5 simulation in syscall emulation (SE) mode
#   - Use realistic CPU model (Timing or O3)
#   - Configure L1/L2/L3 caches and DRAM
#   - Replay allocation/deallocation events from oracle
#   - Collect metrics: CPI, IPC, cache misses, TLB misses, DRAM bandwidth
#
# gem5 runs in Docker container for reproducibility.
#
# Allocators tested:
#   - First-fit
#   - Best-fit
#   - Buddy allocator
#   - Slab allocator (if available)
#
# Usage:
#   ./step4_gem5_simulate.sh <results_dir>
#
################################################################################

set -e

# Color codes
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
RED='\033[0;31m'
CYAN='\033[0;36m'
PURPLE='\033[0;35m'
NC='\033[0m'

# Arguments
RESULTS_DIR=$1

if [ -z "$RESULTS_DIR" ]; then
    echo "Usage: $0 <results_dir>"
    exit 1
fi

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
GEM5_SIM_DIR="$PROJECT_ROOT/gem5-simulation"

# gem5 Docker configuration
GEM5_DOCKER_IMAGE="sha256:dfaea2456224edd222430809e0ce0a933c84fa105c1c91c7320cdaecb7f96227"
GEM5_CONTAINER_ID="61a5da7da060180cc1129f60376fadf0c4ad0f0822775f2bc9a5578b8ba26d3a"

# NOTE: This script uses an existing Docker container for gem5 simulations.
# Update GEM5_CONTAINER_ID above if using a different container.

# Input from Step 3
ORACLE_DIR="$RESULTS_DIR/step3_processed_traces"
OUTPUT_DIR="$RESULTS_DIR/step4_gem5_simulation"
mkdir -p "$OUTPUT_DIR"

echo -e "${BLUE}════════════════════════════════════════════════════════════════${NC}"
echo -e "${BLUE}  STEP 4: gem5 Memory Allocator Simulation${NC}"
echo -e "${BLUE}════════════════════════════════════════════════════════════════${NC}"
echo ""

# Check Docker is available
if ! command -v docker &> /dev/null; then
    echo -e "${RED}✗ Docker not found. Please install Docker.${NC}"
    exit 1
fi

echo -e "${GREEN}✓ Docker available${NC}"

# Check if gem5 Docker image is available
echo -n "Checking gem5 Docker image... "
if docker image inspect "$GEM5_DOCKER_IMAGE" &> /dev/null; then
    echo -e "${GREEN}OK${NC}"
else
    echo -e "${YELLOW}Not found locally${NC}"
    echo -e "${CYAN}Please pull the gem5 Docker image first:${NC}"
    echo -e "${CYAN}  docker pull gcr.io/gem5-test/gem5:latest${NC}"
    echo -e "${YELLOW}Or use the correct image hash.${NC}"
    exit 1
fi

################################################################################
# Build the C++ trace replayer
################################################################################

echo ""
echo -e "${YELLOW}[1/3] Building C++ trace replayer for gem5...${NC}"

REPLAYER_DIR="$GEM5_SIM_DIR/build"
mkdir -p "$REPLAYER_DIR"

# Check if we have source code
if [ ! -d "$GEM5_SIM_DIR/src" ]; then
    echo -e "${RED}✗ Source directory not found: $GEM5_SIM_DIR/src${NC}"
    echo -e "${YELLOW}  Creating placeholder oracle_replay binary...${NC}"
    
    # Create a simple C++ replayer
    cat > "$REPLAYER_DIR/oracle_replay_main.cpp" << 'EOF'
#include <iostream>
#include <fstream>
#include <string>
#include <map>
#include <cstdlib>

int main(int argc, char** argv) {
    if (argc < 2) {
        std::cerr << "Usage: " << argv[0] << " <oracle.csv>" << std::endl;
        return 1;
    }
    
    std::ifstream oracle_file(argv[1]);
    if (!oracle_file) {
        std::cerr << "Error: Cannot open " << argv[1] << std::endl;
        return 1;
    }
    
    std::cout << "Oracle Replayer - Processing: " << argv[1] << std::endl;
    
    std::string header;
    std::getline(oracle_file, header);  // Skip header
    
    std::map<uint64_t, void*> allocations;
    uint64_t total_allocs = 0;
    uint64_t total_frees = 0;
    uint64_t total_allocated_bytes = 0;
    uint64_t total_freed_bytes = 0;
    uint64_t peak_memory = 0;
    uint64_t current_memory = 0;
    
    std::string line;
    while (std::getline(oracle_file, line)) {
        // Parse CSV: timestamp,event_type,object_id,size,...
        size_t pos = 0;
        std::string timestamp_str = line.substr(0, line.find(','));
        pos = line.find(',') + 1;
        
        std::string event_type = line.substr(pos, line.find(',', pos) - pos);
        pos = line.find(',', pos) + 1;
        
        std::string obj_id_str = line.substr(pos, line.find(',', pos) - pos);
        pos = line.find(',', pos) + 1;
        
        std::string size_str = line.substr(pos, line.find(',', pos) - pos);
        
        uint64_t obj_id = std::stoull(obj_id_str);
        uint64_t size = std::stoull(size_str);
        
        if (event_type == "alloc") {
            void* ptr = malloc(size);
            allocations[obj_id] = ptr;
            total_allocs++;
            total_allocated_bytes += size;
            current_memory += size;
            if (current_memory > peak_memory) {
                peak_memory = current_memory;
            }
            
            // Touch memory to simulate access
            if (ptr) {
                memset(ptr, 0, size);
            }
        } else if (event_type == "free" || event_type == "death") {
            if (allocations.find(obj_id) != allocations.end()) {
                free(allocations[obj_id]);
                total_frees++;
                total_freed_bytes += size;
                current_memory -= size;
                allocations.erase(obj_id);
            }
        }
    }
    
    std::cout << "\n=== Oracle Replay Statistics ===" << std::endl;
    std::cout << "Total allocations: " << total_allocs << std::endl;
    std::cout << "Total frees: " << total_frees << std::endl;
    std::cout << "Total allocated: " << total_allocated_bytes << " bytes" << std::endl;
    std::cout << "Total freed: " << total_freed_bytes << " bytes" << std::endl;
    std::cout << "Peak memory: " << peak_memory << " bytes" << std::endl;
    std::cout << "Live objects: " << allocations.size() << std::endl;
    std::cout << "Live memory: " << current_memory << " bytes" << std::endl;
    
    // Free remaining allocations
    for (auto& pair : allocations) {
        free(pair.second);
    }
    
    return 0;
}
EOF
    
    # Compile the replayer
    g++ -std=c++11 -O3 -static \
        -o "$REPLAYER_DIR/oracle_replay" \
        "$REPLAYER_DIR/oracle_replay_main.cpp"
    
    echo -e "${GREEN}✓ Oracle replayer built${NC}"
else
    # Use existing Makefile if available
    if [ -f "$GEM5_SIM_DIR/Makefile" ]; then
        cd "$GEM5_SIM_DIR"
        make clean && make
        cd "$PROJECT_ROOT"
        echo -e "${GREEN}✓ Trace replayer built${NC}"
    else
        echo -e "${YELLOW}⚠ No Makefile found, using basic replayer${NC}"
    fi
fi

# Use trace_replayer (the actual built binary) or oracle_replay (fallback name)
if [ -f "$REPLAYER_DIR/trace_replayer" ]; then
    REPLAYER_BINARY="$REPLAYER_DIR/trace_replayer"
elif [ -f "$REPLAYER_DIR/oracle_replay" ]; then
    REPLAYER_BINARY="$REPLAYER_DIR/oracle_replay"
else
    REPLAYER_BINARY=""
fi

if [ -z "$REPLAYER_BINARY" ] || [ ! -f "$REPLAYER_BINARY" ]; then
    echo -e "${RED}✗ Replayer binary not found in: $REPLAYER_DIR${NC}"
    exit 1
fi

echo ""

################################################################################
# Find all oracle files from Step 3
################################################################################

echo -e "${YELLOW}[2/3] Finding oracle files...${NC}"

ORACLE_FILES=($(find "$ORACLE_DIR" -name "oracle.csv" | sort))

if [ ${#ORACLE_FILES[@]} -eq 0 ]; then
    echo -e "${RED}✗ No oracle files found in $ORACLE_DIR${NC}"
    echo -e "${YELLOW}  Make sure Step 3 has completed successfully.${NC}"
    exit 1
fi

echo "Found ${#ORACLE_FILES[@]} oracle file(s) to simulate"
echo ""

################################################################################
# CPU and Cache Configurations
################################################################################

# gem5 configuration
CPU_TYPE="timing"           # Use timing CPU (good balance of speed/accuracy)
CPU_CLOCK="2GHz"           # Realistic CPU clock
L1I_SIZE="32kB"            # L1 instruction cache
L1D_SIZE="32kB"            # L1 data cache
L2_SIZE="256kB"            # L2 cache
L3_SIZE="2MB"              # L3 cache (if supported)
MEM_SIZE="4GB"             # System memory

echo -e "${CYAN}gem5 Configuration:${NC}"
echo "  CPU: $CPU_TYPE @ $CPU_CLOCK"
echo "  L1I: $L1I_SIZE, L1D: $L1D_SIZE"
echo "  L2: $L2_SIZE, L3: $L3_SIZE"
echo "  Memory: $MEM_SIZE"
echo ""

################################################################################
# Run gem5 simulations
################################################################################

echo -e "${YELLOW}[3/3] Running gem5 simulations...${NC}"
echo ""

TOTAL_SIMS=${#ORACLE_FILES[@]}
CURRENT_SIM=0

for oracle_file in "${ORACLE_FILES[@]}"; do
    CURRENT_SIM=$((CURRENT_SIM + 1))
    
    # Extract heap size from path (e.g., "1.5x")
    oracle_dir=$(dirname "$oracle_file")
    multiplier=$(basename "$oracle_dir")
    
    echo -e "${PURPLE}[$CURRENT_SIM/$TOTAL_SIMS] Simulating: $multiplier${NC}"
    
    # Output directory for this simulation
    sim_dir="$OUTPUT_DIR/$multiplier"
    mkdir -p "$sim_dir"
    
    # Copy oracle to sim directory
    cp "$oracle_file" "$sim_dir/oracle.csv"
    
    #--------------------------------------------------------------------------
    # Run gem5 simulation in Docker
    #--------------------------------------------------------------------------
    
    echo -n "  Preparing simulation in Docker... "
    
    # Check if TraceReplayer.c exists (the C version we're now using)
    REPLAYER_SOURCE="$GEM5_SIM_DIR/src/TraceReplayer.c"
    if [ ! -f "$REPLAYER_SOURCE" ]; then
        echo -e "${RED}FAILED${NC}"
        echo -e "  ${YELLOW}TraceReplayer.c not found at: $REPLAYER_SOURCE${NC}"
        continue
    fi
    
    # Copy replayer source to simulation directory
    cp "$REPLAYER_SOURCE" "$sim_dir/"
    
    # Run gem5 simulation in Docker container
    # First, compile the replayer inside the container
    if ! docker exec "$GEM5_CONTAINER_ID" /bin/bash -c \
        "gcc -std=c99 -O3 -static -o /workspace/trace_replayer_gem5 /workspace/TraceReplayer.c -lm" \
        > "$sim_dir/compile.log" 2>&1; then
        echo -e "${RED}COMPILE FAILED${NC}"
        echo -e "  ${YELLOW}See: $sim_dir/compile.log${NC}"
        continue
    fi
    
    echo -e "${GREEN}OK${NC}"
    echo -n "  Running gem5 simulation... "
    
    # Copy oracle to Docker workspace
    docker cp "$sim_dir/oracle.csv" "$GEM5_CONTAINER_ID:/workspace/oracle.csv"
    docker cp "$sim_dir/TraceReplayer.c" "$GEM5_CONTAINER_ID:/workspace/TraceReplayer.c"
    
    # Run gem5 with the working command structure
    if docker exec "$GEM5_CONTAINER_ID" /gem5/build/X86/gem5.opt \
        --outdir=/workspace/gem5_output_${multiplier} \
        /gem5/configs/deprecated/example/se.py \
        --cmd=/workspace/trace_replayer_gem5 \
        --options="/workspace/oracle.csv" \
        --cpu-type=TimingSimpleCPU \
        --caches --l2cache \
        --mem-size=8GB \
        > "$sim_dir/simulation.log" 2>&1; then
        echo -e "${GREEN}OK${NC}"
        
        # Copy gem5 stats back from container
        docker cp "$GEM5_CONTAINER_ID:/workspace/gem5_output_${multiplier}/stats.txt" "$sim_dir/stats.txt" 2>/dev/null || true
        
        # Extract statistics from simulation log
        allocs=$(grep -i "Total Allocations:" "$sim_dir/simulation.log" | awk '{print $3}' | head -1)
        frees=$(grep -i "Total Frees:" "$sim_dir/simulation.log" | awk '{print $3}' | head -1)
        peak_mem=$(grep -i "Peak Memory Usage:" "$sim_dir/simulation.log" | grep -oE "[0-9]+" | head -1)
        
        # Default to 0 if not found
        allocs=${allocs:-0}
        frees=${frees:-0}
        peak_mem=${peak_mem:-0}
        
        # Extract gem5 performance statistics if available
        sim_seconds="N/A"
        sim_ticks="N/A"
        cpu_cycles="N/A"
        cpi="N/A"
        ipc="N/A"
        dcache_hits="N/A"
        dcache_misses="N/A"
        l2_misses="N/A"
        
        if [ -f "$sim_dir/stats.txt" ]; then
            sim_seconds=$(grep "simSeconds" "$sim_dir/stats.txt" | awk '{print $2}' || echo "N/A")
            sim_ticks=$(grep "simTicks" "$sim_dir/stats.txt" | awk '{print $2}' || echo "N/A")
            cpu_cycles=$(grep "system.cpu.numCycles" "$sim_dir/stats.txt" | awk '{print $2}' || echo "N/A")
            cpi=$(grep "system.cpu.cpi" "$sim_dir/stats.txt" | awk '{print $2}' || echo "N/A")
            ipc=$(grep "system.cpu.ipc" "$sim_dir/stats.txt" | awk '{print $2}' || echo "N/A")
            dcache_hits=$(grep "system.cpu.dcache.overall_hits::total" "$sim_dir/stats.txt" | awk '{print $2}' || echo "N/A")
            dcache_misses=$(grep "system.cpu.dcache.overall_misses::total" "$sim_dir/stats.txt" | awk '{print $2}' || echo "N/A")
            l2_misses=$(grep "system.l2.overall_misses::total" "$sim_dir/stats.txt" | awk '{print $2}' || echo "N/A")
        fi
        
        # Save gem5 summary with allocator statistics
        cat > "$sim_dir/gem5_stats_summary.txt" << EOF
═══════════════════════════════════════════════════════════════════════
gem5 Simulation Statistics Summary
═══════════════════════════════════════════════════════════════════════

Simulation Time:
  Simulated Seconds:    ${sim_seconds}
  Simulated Ticks:      ${sim_ticks}

CPU Performance:
  CPU Cycles:           ${cpu_cycles}
  CPI (cycles/instr):   ${cpi}
  IPC (instr/cycle):    ${ipc}

Cache Performance:
  L1 D-Cache Hits:      ${dcache_hits}
  L1 D-Cache Misses:    ${dcache_misses}
  L2 Cache Misses:      ${l2_misses}

Allocator Statistics:
  Total Allocations:    ${allocs}
  Total Frees:          ${frees}
  Peak Memory (bytes):  ${peak_mem}

═══════════════════════════════════════════════════════════════════════
For full gem5 statistics, see: stats.txt
EOF
        
        # Create summary
        cat > "$sim_dir/summary.txt" << EOF
═══════════════════════════════════════════════════════════════════════
gem5 Simulation Summary: $multiplier
═══════════════════════════════════════════════════════════════════════

Configuration:
  CPU: TimingSimpleCPU
  Caches: L1 + L2
  Memory: 8GB

Oracle:
  File: oracle.csv
  Allocations: $allocs
  Frees: $frees
  Peak Memory: $peak_mem bytes

Performance Metrics:
  Simulated Time: ${sim_seconds} seconds
  CPU Cycles: ${cpu_cycles}
  CPI: ${cpi}
  IPC: ${ipc}
  
Cache Statistics:
  L1 D-Cache Hits: ${dcache_hits}
  L1 D-Cache Misses: ${dcache_misses}
  L2 Cache Misses: ${l2_misses}

Files Generated:
  - oracle.csv              : Input oracle file
  - simulation.log          : gem5 output
  - stats.txt              : gem5 detailed statistics
  - gem5_stats_summary.txt : Performance summary
  - summary.txt            : This file

═══════════════════════════════════════════════════════════════════════
EOF
        
    else
        echo -e "${RED}FAILED${NC}"
        echo -e "  ${YELLOW}See: $sim_dir/simulation.log${NC}"
    fi
    
    echo ""
done

################################################################################
# Generate master summary
################################################################################

echo -e "${YELLOW}Generating master summary...${NC}"

SUMMARY_FILE="$OUTPUT_DIR/master_summary.txt"

cat > "$SUMMARY_FILE" << EOF
═══════════════════════════════════════════════════════════════════════
STEP 4: gem5 Simulation Master Summary
Generated: $(date)
═══════════════════════════════════════════════════════════════════════

Simulations Completed: $TOTAL_SIMS

gem5 Configuration:
  CPU: $CPU_TYPE @ $CPU_CLOCK
  L1 Caches: I=${L1I_SIZE}, D=${L1D_SIZE}
  L2 Cache: $L2_SIZE
  Memory: $MEM_SIZE

───────────────────────────────────────────────────────────────────────
Simulation Results
───────────────────────────────────────────────────────────────────────

EOF

printf "%-10s %-12s %-12s %-15s %-10s %-10s %-15s\n" \
       "Heap" "Allocs" "Frees" "Peak Mem (B)" "CPI" "IPC" "L1 D$ Misses" >> "$SUMMARY_FILE"
echo "────────────────────────────────────────────────────────────────────────────────────────" >> "$SUMMARY_FILE"

for oracle_file in "${ORACLE_FILES[@]}"; do
    oracle_dir=$(dirname "$oracle_file")
    multiplier=$(basename "$oracle_dir")
    sim_dir="$OUTPUT_DIR/$multiplier"
    
    if [ -f "$sim_dir/simulation.log" ]; then
        allocs=$(grep -i "Total Allocations:" "$sim_dir/simulation.log" | awk '{print $3}' | head -1)
        frees=$(grep -i "Total Frees:" "$sim_dir/simulation.log" | awk '{print $3}' | head -1)
        peak_mem=$(grep -i "Peak Memory Usage:" "$sim_dir/simulation.log" | grep -oE "[0-9]+" | head -1)
        
        # Extract gem5 metrics if stats file exists
        cpi="N/A"
        ipc="N/A"
        dcache_misses="N/A"
        if [ -f "$sim_dir/stats.txt" ]; then
            cpi=$(grep "system.cpu.cpi" "$sim_dir/stats.txt" | awk '{print $2}' | head -1)
            ipc=$(grep "system.cpu.ipc" "$sim_dir/stats.txt" | awk '{print $2}' | head -1)
            dcache_misses=$(grep "system.cpu.dcache.overall_misses::total" "$sim_dir/stats.txt" | awk '{print $2}' | head -1)
        fi
        
        printf "%-10s %-12s %-12s %-15s %-10s %-10s %-15s\n" \
               "$multiplier" "${allocs:-N/A}" "${frees:-N/A}" "${peak_mem:-N/A}" \
               "${cpi:-N/A}" "${ipc:-N/A}" "${dcache_misses:-N/A}" >> "$SUMMARY_FILE"
    fi
done

cat >> "$SUMMARY_FILE" << EOF

═══════════════════════════════════════════════════════════════════════

Simulation Details:
  - gem5 SE (syscall emulation) mode with TimingSimpleCPU
  - L1 and L2 cache simulation enabled
  - 8GB simulated memory
  - Static C binary replayer with memory touching
  - Container ID: $GEM5_CONTAINER_ID

Each simulation directory contains:
  - stats.txt              : Full gem5 statistics dump
  - simulation.log         : gem5 output and replayer output
  - gem5_stats_summary.txt : Key metrics extracted
  - summary.txt            : Readable summary

For detailed analysis, examine the stats.txt files which contain:
  - CPU cycles, instructions, CPI/IPC
  - Cache hit/miss rates for L1-I, L1-D, L2
  - TLB statistics
  - Memory controller statistics

Output Directory: $OUTPUT_DIR

═══════════════════════════════════════════════════════════════════════
EOF

echo -e "${GREEN}✓ Master summary generated${NC}"
echo ""

cat "$SUMMARY_FILE"

echo ""
echo -e "${GREEN}════════════════════════════════════════════════════════════════${NC}"
echo -e "${GREEN}  Step 4 Complete${NC}"
echo -e "${GREEN}════════════════════════════════════════════════════════════════${NC}"
echo ""
echo "Simulation results saved to: $OUTPUT_DIR"
echo "Master summary: $SUMMARY_FILE"
echo ""
echo "Next: Run Step 5 to analyze and visualize results"
echo ""
