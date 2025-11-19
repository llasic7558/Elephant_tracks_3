#!/bin/bash
################################################################################
# STEP 1: Calculate Minimum Heap Size
#
# This script determines the minimum heap size required for the benchmark
# to complete without OutOfMemoryError. This serves as the baseline for
# heap size sweeps (1.5×, 2×, 3×, 4×, 5× minimum).
#
# Methodology:
#   - Binary search starting from a small heap size
#   - Run the benchmark with G1GC at each heap size
#   - Find the smallest heap where the program completes successfully
#   - Add a small buffer (e.g., 10%) for stability
#
# Usage:
#   ./step1_calculate_min_heap.sh <benchmark_name> <results_dir>
#
# Example:
#   ./step1_calculate_min_heap.sh LotsOfAllocs /path/to/results
#
################################################################################

set -e

# Color codes
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
RED='\033[0;31m'
NC='\033[0m'

# Arguments
BENCHMARK=$1
RESULTS_DIR=$2

if [ -z "$BENCHMARK" ] || [ -z "$RESULTS_DIR" ]; then
    echo "Usage: $0 <benchmark_name> <results_dir>"
    exit 1
fi

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
JAVA_DIR="$PROJECT_ROOT/java"
OUTPUT_DIR="$RESULTS_DIR/step1_min_heap"
mkdir -p "$OUTPUT_DIR"

echo -e "${BLUE}════════════════════════════════════════════════════════════════${NC}"
echo -e "${BLUE}  STEP 1: Calculate Minimum Heap Size for $BENCHMARK${NC}"
echo -e "${BLUE}════════════════════════════════════════════════════════════════${NC}"
echo ""

################################################################################
# Compile the benchmark
################################################################################

echo -e "${YELLOW}[1/3] Compiling $BENCHMARK...${NC}"

# Compile to OUTPUT_DIR
if [ "$BENCHMARK" == "LotsOfAllocs" ]; then
    javac -d "$OUTPUT_DIR" "$JAVA_DIR/LotsOfAllocs.java" "$JAVA_DIR/FooClass.java"
else
    javac -d "$OUTPUT_DIR" "$JAVA_DIR/$BENCHMARK.java"
fi

echo -e "${GREEN}✓ Compiled successfully${NC}"
echo ""

################################################################################
# Binary search for minimum heap
################################################################################

echo -e "${YELLOW}[2/3] Finding minimum heap size (binary search)...${NC}"
echo ""

# Binary search parameters
# Starting range: 1 MB to 512 MB
MIN_HEAP_MB=8
MAX_HEAP_MB=512
CURRENT_MIN=0

# Function to test if heap size works
test_heap_size() {
    local heap_mb=$1
    local log_file="$OUTPUT_DIR/test_${heap_mb}mb.log"
    
    echo -n "  Testing ${heap_mb}MB... "
    
    # Run with specified heap size and G1GC (Java 21 unified logging)
    if java -Xms${heap_mb}m -Xmx${heap_mb}m \
            -XX:+UseG1GC \
            "-Xlog:gc*:file=$OUTPUT_DIR/gc_${heap_mb}mb.log" \
            -cp "$OUTPUT_DIR" \
            $BENCHMARK \
            > "$log_file" 2>&1; then
        echo -e "${GREEN}SUCCESS${NC}"
        return 0
    else
        echo -e "${RED}FAILED${NC}"
        return 1
    fi
}

# Binary search
while [ $((MAX_HEAP_MB - MIN_HEAP_MB)) -gt 1 ]; do
    MID_HEAP_MB=$(( (MIN_HEAP_MB + MAX_HEAP_MB) / 2 ))
    
    if test_heap_size $MID_HEAP_MB; then
        MAX_HEAP_MB=$MID_HEAP_MB
        CURRENT_MIN=$MID_HEAP_MB
    else
        MIN_HEAP_MB=$MID_HEAP_MB
    fi
done

# Verify the minimum
if [ $CURRENT_MIN -eq 0 ]; then
    # Try the upper bound
    if test_heap_size $MAX_HEAP_MB; then
        CURRENT_MIN=$MAX_HEAP_MB
    else
        echo -e "${RED}✗ Could not find a working heap size!${NC}"
        exit 1
    fi
fi

# Add 10% buffer for stability
MIN_HEAP_EXACT=$CURRENT_MIN
MIN_HEAP_WITH_BUFFER=$(awk "BEGIN {printf \"%.0f\", $MIN_HEAP_EXACT * 1.1}")

echo ""
echo -e "${GREEN}✓ Minimum heap found${NC}"
echo -e "  Exact minimum: ${MIN_HEAP_EXACT} MB"
echo -e "  With buffer (1.1×): ${MIN_HEAP_WITH_BUFFER} MB"
echo ""

################################################################################
# Run detailed analysis at minimum heap
################################################################################

echo -e "${YELLOW}[3/3] Running detailed analysis at minimum heap...${NC}"

# Run with detailed GC logging and monitoring (Java 21 unified logging)
java -Xms${MIN_HEAP_WITH_BUFFER}m -Xmx${MIN_HEAP_WITH_BUFFER}m \
     -XX:+UseG1GC \
     "-Xlog:gc*=debug:file=$OUTPUT_DIR/gc_detailed_minheap.log:time,level,tags" \
     -XX:+UnlockDiagnosticVMOptions \
     -XX:+PrintFlagsFinal \
     -cp "$OUTPUT_DIR" \
     $BENCHMARK \
     > "$OUTPUT_DIR/output_minheap.txt" 2>&1

echo -e "${GREEN}✓ Detailed analysis complete${NC}"
echo ""

################################################################################
# Save configuration
################################################################################

# Write min heap config to file for subsequent steps
cat > "$OUTPUT_DIR/min_heap_config.txt" << EOF
# Minimum Heap Configuration for $BENCHMARK
# Generated: $(date)

BENCHMARK=$BENCHMARK
MIN_HEAP_EXACT_MB=$MIN_HEAP_EXACT
MIN_HEAP_WITH_BUFFER_MB=$MIN_HEAP_WITH_BUFFER
GC_TYPE=G1GC
JAVA_VERSION="$(java -version 2>&1 | head -n 1)"

# Heap size multipliers for experiments
# These will be used in Step 2
# MULTIPLIERS=(1.5 2.0 3.0 4.0 5.0)

# Calculated heap sizes (MB) for reference:
# 1.5x = $(awk "BEGIN {printf \"%.0f\", $MIN_HEAP_WITH_BUFFER * 1.5}") MB
# 2.0x = $(awk "BEGIN {printf \"%.0f\", $MIN_HEAP_WITH_BUFFER * 2.0}") MB
# 3.0x = $(awk "BEGIN {printf \"%.0f\", $MIN_HEAP_WITH_BUFFER * 3.0}") MB
# 4.0x = $(awk "BEGIN {printf \"%.0f\", $MIN_HEAP_WITH_BUFFER * 4.0}") MB
# 5.0x = $(awk "BEGIN {printf \"%.0f\", $MIN_HEAP_WITH_BUFFER * 5.0}") MB
EOF

echo -e "${GREEN}════════════════════════════════════════════════════════════════${NC}"
echo -e "${GREEN}  Step 1 Complete: Minimum Heap = ${MIN_HEAP_WITH_BUFFER} MB${NC}"
echo -e "${GREEN}════════════════════════════════════════════════════════════════${NC}"
echo ""

# Display heap sizes for the sweep
echo "Heap sizes for experimental sweep:"
echo "  1.5x = $(awk "BEGIN {printf \"%.0f\", $MIN_HEAP_WITH_BUFFER * 1.5}") MB"
echo "  2.0x = $(awk "BEGIN {printf \"%.0f\", $MIN_HEAP_WITH_BUFFER * 2.0}") MB"
echo "  3.0x = $(awk "BEGIN {printf \"%.0f\", $MIN_HEAP_WITH_BUFFER * 3.0}") MB"
echo "  4.0x = $(awk "BEGIN {printf \"%.0f\", $MIN_HEAP_WITH_BUFFER * 4.0}") MB"
echo "  5.0x = $(awk "BEGIN {printf \"%.0f\", $MIN_HEAP_WITH_BUFFER * 5.0}") MB"
echo ""

echo "Configuration saved to: $OUTPUT_DIR/min_heap_config.txt"
echo ""
