#!/bin/bash
################################################################################
# STEP 2 ENHANCED: Run Native Java Benchmarks with Memory Footprint Tracking
#
# This enhanced version tracks ACTUAL physical memory usage (pages in use)
# rather than just JVM-reported heap sizes, following the rigorous methodology:
#
# Physical Pages In Use = Pages that are:
#   1. Allocated from the kernel
#   2. Actually touched (accessed)
#   3. Assigned physical memory (RSS/PSS)
#
# Excludes:
#   - Allocated but untouched pages (not in RSS)
#   - Unmapped pages
#   - Virtual memory not backed by physical RAM
#
# Metrics Collected:
#   - RSS (Resident Set Size) - actual physical memory
#   - PSS (Proportional Set Size) - more accurate for shared libs
#   - Page faults (major and minor)
#   - Peak memory footprint (max pages in use)
#   - Memory mapping timeline
#
# Usage:
#   ./step2_run_native_gc_enhanced.sh <benchmark_name> <results_dir>
#
################################################################################

set -e

# Color codes
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
RED='\033[0;31m'
CYAN='\033[0;36m'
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
AGENT_JAR="$PROJECT_ROOT/javassist-inst/et2-instrumenter/target/instrumenter-1.0-SNAPSHOT-jar-with-dependencies.jar"
MEMORY_MONITOR="$SCRIPT_DIR/utils/measure_memory.sh"

# Make memory monitor executable
chmod +x "$MEMORY_MONITOR" 2>/dev/null || true

# Load minimum heap configuration
MIN_HEAP_CONFIG="$RESULTS_DIR/step1_min_heap/min_heap_config.txt"
if [ ! -f "$MIN_HEAP_CONFIG" ]; then
    echo -e "${RED}✗ Min heap config not found. Run Step 1 first.${NC}"
    exit 1
fi

source "$MIN_HEAP_CONFIG"

# Calculate heap sizes
HEAP_SIZES=(
    $(awk "BEGIN {printf \"%.0f\", $MIN_HEAP_WITH_BUFFER_MB * 1.5}")
    $(awk "BEGIN {printf \"%.0f\", $MIN_HEAP_WITH_BUFFER_MB * 2.0}")
    $(awk "BEGIN {printf \"%.0f\", $MIN_HEAP_WITH_BUFFER_MB * 3.0}")
    $(awk "BEGIN {printf \"%.0f\", $MIN_HEAP_WITH_BUFFER_MB * 4.0}")
    $(awk "BEGIN {printf \"%.0f\", $MIN_HEAP_WITH_BUFFER_MB * 5.0}")
)

MULTIPLIERS=("1.5x" "2.0x" "3.0x" "4.0x" "5.0x")

OUTPUT_DIR="$RESULTS_DIR/step2_native_gc_enhanced"
mkdir -p "$OUTPUT_DIR"

echo -e "${BLUE}════════════════════════════════════════════════════════════════${NC}"
echo -e "${BLUE}  STEP 2 ENHANCED: Native Java + Memory Footprint Tracking${NC}"
echo -e "${BLUE}════════════════════════════════════════════════════════════════${NC}"
echo ""
echo "Benchmark: $BENCHMARK"
echo "Memory tracking: RSS, PSS, Page Faults"
echo "Heap sizes: ${HEAP_SIZES[*]} MB"
echo ""

################################################################################
# Compile benchmark
################################################################################

echo -e "${YELLOW}[1/3] Compiling $BENCHMARK...${NC}"

COMPILE_DIR="$(cd "$OUTPUT_DIR" && pwd)/compiled"
mkdir -p "$COMPILE_DIR"

if [ "$BENCHMARK" == "LotsOfAllocs" ]; then
    javac -d "$COMPILE_DIR" "$JAVA_DIR/LotsOfAllocs.java" "$JAVA_DIR/FooClass.java"
else
    javac -d "$COMPILE_DIR" "$JAVA_DIR/$BENCHMARK.java"
fi

echo -e "${GREEN}✓ Compiled${NC}"
echo ""

################################################################################
# Enhanced benchmark function with memory monitoring
################################################################################

run_benchmark_with_memory_tracking() {
    local mode=$1           # "uninstrumented" or "instrumented"
    local heap_mb=$2        # Heap size in MB
    local multiplier=$3     # Multiplier label
    
    local run_dir="$OUTPUT_DIR/${mode}/${multiplier}"
    mkdir -p "$run_dir"
    
    echo -ne "  ${multiplier} (${heap_mb}MB): "
    
    # Prepare Java command (Java 21 unified logging)
    local java_cmd=(
        java
        -Xms${heap_mb}m
        -Xmx${heap_mb}m
        -XX:+UseG1GC
        "-Xlog:gc*:file=gc.log:time,level,tags"
        # Add NativeMemoryTracking for detailed JVM memory breakdown
        -XX:NativeMemoryTracking=detail
    )
    
    # Add instrumentation if needed
    if [ "$mode" == "instrumented" ]; then
        java_cmd+=(-javaagent:"$AGENT_JAR")
    fi
    
    java_cmd+=(-cp "$COMPILE_DIR" "$BENCHMARK")
    
    # Run in background so we can monitor memory
    cd "$run_dir"
    
    # Start Java process in background
    "${java_cmd[@]}" > output.txt 2>&1 &
    local java_pid=$!
    
    # Start memory monitoring in background
    local memory_trace="memory_footprint.csv"
    
    # Platform-specific memory monitoring
    if [ "$(uname)" == "Darwin" ]; then
        # macOS: Use ps to track RSS/VSZ
        echo "timestamp_ms,rss_kb,vsz_kb" > "$memory_trace"
        local start_time=$(date +%s)
        
        while ps -p $java_pid > /dev/null 2>&1; do
            local current_time=$(date +%s)
            local elapsed=$(( (current_time - start_time) * 1000 ))
            local rss=$(ps -o rss= -p $java_pid 2>/dev/null | tr -d ' ' || echo 0)
            local vsz=$(ps -o vsz= -p $java_pid 2>/dev/null | tr -d ' ' || echo 0)
            echo "$elapsed,$rss,$vsz" >> "$memory_trace"
            sleep 0.1  # Sample every 100ms
        done &
        local monitor_pid=$!
    else
        # Linux: Use detailed /proc monitoring
        if [ -x "$MEMORY_MONITOR" ]; then
            "$MEMORY_MONITOR" $java_pid "$memory_trace" 100 > memory_monitor.log 2>&1 &
            local monitor_pid=$!
        else
            monitor_pid=""
        fi
    fi
    
    # Wait for Java process
    local start_time=$(date +%s.%N)
    wait $java_pid
    local exit_code=$?
    local end_time=$(date +%s.%N)
    local runtime=$(awk "BEGIN {printf \"%.3f\", $end_time - $start_time}")
    
    # Stop memory monitor
    if [ -n "$monitor_pid" ]; then
        kill $monitor_pid 2>/dev/null || true
        wait $monitor_pid 2>/dev/null || true
    fi
    
    cd "$PROJECT_ROOT"
    
    if [ $exit_code -eq 0 ]; then
        # Parse GC statistics
        local total_gc_time=0
        local gc_count=0
        
        if [ -f "$run_dir/gc.log" ]; then
            # Parse Java 21 unified logging format
            gc_count=$(grep -c "Pause " "$run_dir/gc.log" || echo 0)
            total_gc_time=$(grep "Pause " "$run_dir/gc.log" | \
                           grep -oE "[0-9]+\.[0-9]+ms" | \
                           sed 's/ms//' | \
                           awk '{sum += $1} END {printf "%.3f", sum/1000}' || echo "0.000")
        fi
        
        local mutator_time=$(awk "BEGIN {printf \"%.3f\", $runtime - $total_gc_time}")
        
        # Analyze memory footprint
        local peak_rss=0
        local peak_pss=0
        local avg_rss=0
        
        if [ -f "$run_dir/$memory_trace" ]; then
            # Find peak RSS (column 2)
            peak_rss=$(tail -n +2 "$memory_trace" | cut -d',' -f2 | \
                      awk 'BEGIN {max=0} {if($1>max) max=$1} END {print max}')
            
            # Calculate average RSS
            avg_rss=$(tail -n +2 "$memory_trace" | cut -d',' -f2 | \
                     awk '{sum+=$1; count++} END {if(count>0) printf "%.0f", sum/count; else print 0}')
            
            # PSS if available (column 4)
            if [ "$(head -1 "$memory_trace" | grep -c pss_kb)" -gt 0 ]; then
                peak_pss=$(tail -n +2 "$memory_trace" | cut -d',' -f4 | \
                          awk 'BEGIN {max=0} {if($1>max) max=$1} END {print max}')
            else
                peak_pss=$peak_rss
            fi
        fi
        
        # Get Native Memory Tracking summary
        jcmd $java_pid VM.native_memory summary > native_memory.txt 2>/dev/null || true
        
        # Save comprehensive metrics
        cat > "${run_dir}/metrics.txt" << EOF
# Performance Metrics (Enhanced)
# Mode: $mode
# Heap Size: ${heap_mb} MB (${multiplier} min heap)
# Benchmark: $BENCHMARK

# Runtime Metrics
RUNTIME_SECONDS=$runtime
GC_TIME_SECONDS=$total_gc_time
MUTATOR_TIME_SECONDS=$mutator_time
GC_COUNT=$gc_count

# Configuration
HEAP_SIZE_MB=$heap_mb
MODE=$mode
MULTIPLIER=$multiplier

# Memory Footprint (Actual Physical Pages)
PEAK_RSS_KB=$peak_rss
PEAK_RSS_MB=$(awk "BEGIN {printf \"%.2f\", $peak_rss/1024}")
PEAK_PSS_KB=$peak_pss
PEAK_PSS_MB=$(awk "BEGIN {printf \"%.2f\", $peak_pss/1024}")
AVG_RSS_KB=$avg_rss
AVG_RSS_MB=$(awk "BEGIN {printf \"%.2f\", $avg_rss/1024}")

# Memory Overhead
HEAP_TO_RSS_RATIO=$(awk "BEGIN {printf \"%.2f\", ($peak_rss/1024)/$heap_mb}")
METADATA_OVERHEAD_MB=$(awk "BEGIN {printf \"%.2f\", ($peak_rss/1024)-$heap_mb}")
EOF

        # Add trace info for instrumented mode
        if [ "$mode" == "instrumented" ] && [ -f "$run_dir/trace" ]; then
            local trace_lines=$(wc -l < "$run_dir/trace" | tr -d ' ')
            local alloc_count=$(grep -c "^[NA]" "$run_dir/trace" || echo 0)
            echo "TRACE_LINES=$trace_lines" >> "${run_dir}/metrics.txt"
            echo "TRACE_ALLOCATIONS=$alloc_count" >> "${run_dir}/metrics.txt"
            echo -e "${GREEN}OK${NC} [${runtime}s, RSS=${peak_rss}KB, trace=${trace_lines}]"
        else
            echo -e "${GREEN}OK${NC} [${runtime}s, GC=${total_gc_time}s, RSS=${peak_rss}KB ($(awk "BEGIN {printf \"%.1f\", $peak_rss/1024}")MB)]"
        fi
        
        return 0
    else
        echo -e "${RED}FAILED${NC}"
        return 1
    fi
}

################################################################################
# Run uninstrumented benchmarks
################################################################################

echo -e "${YELLOW}[2/3] Running UNINSTRUMENTED benchmarks with memory tracking...${NC}"
echo ""

for i in "${!HEAP_SIZES[@]}"; do
    heap_mb=${HEAP_SIZES[$i]}
    multiplier=${MULTIPLIERS[$i]}
    run_benchmark_with_memory_tracking "uninstrumented" "$heap_mb" "$multiplier"
done

echo ""
echo -e "${GREEN}✓ Uninstrumented benchmarks complete${NC}"
echo ""

################################################################################
# Run instrumented benchmarks
################################################################################

echo -e "${YELLOW}[3/3] Running INSTRUMENTED benchmarks with memory tracking...${NC}"
echo ""

for i in "${!HEAP_SIZES[@]}"; do
    heap_mb=${HEAP_SIZES[$i]}
    multiplier=${MULTIPLIERS[$i]}
    run_benchmark_with_memory_tracking "instrumented" "$heap_mb" "$multiplier"
done

echo ""
echo -e "${GREEN}✓ Instrumented benchmarks complete${NC}"
echo ""

################################################################################
# Generate enhanced summary
################################################################################

echo -e "${YELLOW}Generating enhanced summary report...${NC}"

SUMMARY_FILE="$OUTPUT_DIR/summary_enhanced.txt"

cat > "$SUMMARY_FILE" << EOF
═══════════════════════════════════════════════════════════════════════
STEP 2 ENHANCED: Physical Memory Footprint Analysis
═══════════════════════════════════════════════════════════════════════

Benchmark: $BENCHMARK
GC: G1GC (Java 21)
Minimum Heap: ${MIN_HEAP_WITH_BUFFER_MB} MB

Methodology: Tracking ACTUAL physical pages in use (RSS/PSS)
  - Pages allocated from kernel AND touched
  - Excludes allocated but untouched pages
  - Includes JVM metadata and overhead

───────────────────────────────────────────────────────────────────────
ACTUAL MEMORY FOOTPRINT (Pages In Use)
───────────────────────────────────────────────────────────────────────

EOF

printf "%-10s %-12s %-15s %-15s %-15s %-12s\n" \
       "Heap" "Heap MB" "Peak RSS MB" "Avg RSS MB" "Overhead MB" "Ratio" >> "$SUMMARY_FILE"
echo "───────────────────────────────────────────────────────────────────────" >> "$SUMMARY_FILE"

for i in "${!HEAP_SIZES[@]}"; do
    heap_mb=${HEAP_SIZES[$i]}
    multiplier=${MULTIPLIERS[$i]}
    metrics_file="$OUTPUT_DIR/uninstrumented/${multiplier}/metrics.txt"
    
    if [ -f "$metrics_file" ]; then
        source "$metrics_file"
        printf "%-10s %-12s %-15s %-15s %-15s %-12s\n" \
               "$multiplier" "$heap_mb" "$PEAK_RSS_MB" "$AVG_RSS_MB" \
               "$METADATA_OVERHEAD_MB" "$HEAP_TO_RSS_RATIO" >> "$SUMMARY_FILE"
    fi
done

cat >> "$SUMMARY_FILE" << EOF

Notes:
  - Peak RSS MB: Maximum physical memory actually in use
  - Avg RSS MB: Average physical memory during execution
  - Overhead MB: RSS - Heap (includes JVM metadata, code cache, etc.)
  - Ratio: Peak RSS / Configured Heap

───────────────────────────────────────────────────────────────────────
PERFORMANCE METRICS
───────────────────────────────────────────────────────────────────────

EOF

printf "%-10s %-15s %-15s %-15s %-10s\n" \
       "Heap" "Runtime (s)" "GC Time (s)" "Mutator (s)" "GC Count" >> "$SUMMARY_FILE"
echo "───────────────────────────────────────────────────────────────────────" >> "$SUMMARY_FILE"

for i in "${!HEAP_SIZES[@]}"; do
    multiplier=${MULTIPLIERS[$i]}
    metrics_file="$OUTPUT_DIR/uninstrumented/${multiplier}/metrics.txt"
    
    if [ -f "$metrics_file" ]; then
        source "$metrics_file"
        printf "%-10s %-15s %-15s %-15s %-10s\n" \
               "$multiplier" "$RUNTIME_SECONDS" "$GC_TIME_SECONDS" \
               "$MUTATOR_TIME_SECONDS" "$GC_COUNT" >> "$SUMMARY_FILE"
    fi
done

echo "" >> "$SUMMARY_FILE"
echo "═══════════════════════════════════════════════════════════════════════" >> "$SUMMARY_FILE"

echo -e "${GREEN}✓ Enhanced summary generated${NC}"
echo ""

# Display summary
cat "$SUMMARY_FILE"

echo ""
echo -e "${GREEN}════════════════════════════════════════════════════════════════${NC}"
echo -e "${GREEN}  Step 2 Enhanced Complete${NC}"
echo -e "${GREEN}════════════════════════════════════════════════════════════════${NC}"
echo ""
echo "Results saved to: $OUTPUT_DIR"
echo "Enhanced summary: $SUMMARY_FILE"
echo ""
echo "Memory footprint traces: */memory_footprint.csv"
echo "  - Use these for detailed timeline analysis"
echo "  - Peak RSS represents actual pages in use"
echo ""
