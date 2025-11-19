#!/bin/bash
################################################################################
# STEP 2: Run Native Java Benchmarks
#
# This script runs the benchmark with different heap sizes in two modes:
#   A. Uninstrumented - Pure Java + G1GC for baseline performance metrics
#   B. Instrumented   - Java + ElephantTracks agent to generate traces
#
# For each heap size (1.5×, 2×, 3×, 4×, 5× minimum):
#   - Measure total runtime
#   - Measure GC time (pause time, concurrent time)
#   - Measure mutator time  
#   - Track GC statistics (collections, pause distributions)
#   - Monitor peak RSS/heap usage
#   - Generate ElephantTracks traces (instrumented only)
#
# Output:
#   - Performance metrics for each configuration
#   - GC logs with detailed statistics
#   - ElephantTracks traces for Step 3
#
# Usage:
#   ./step2_run_native_gc.sh <benchmark_name> <results_dir>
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

# Load minimum heap configuration from Step 1
MIN_HEAP_CONFIG="$RESULTS_DIR/step1_min_heap/min_heap_config.txt"
if [ ! -f "$MIN_HEAP_CONFIG" ]; then
    echo -e "${RED}✗ Min heap config not found. Run Step 1 first.${NC}"
    exit 1
fi

# Source the config to get MIN_HEAP_WITH_BUFFER_MB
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

OUTPUT_DIR="$RESULTS_DIR/step2_native_gc"
mkdir -p "$OUTPUT_DIR"

echo -e "${BLUE}════════════════════════════════════════════════════════════════${NC}"
echo -e "${BLUE}  STEP 2: Run Native Java Benchmarks${NC}"
echo -e "${BLUE}════════════════════════════════════════════════════════════════${NC}"
echo ""
echo "Benchmark: $BENCHMARK"
echo "Minimum heap: ${MIN_HEAP_WITH_BUFFER_MB} MB"
echo "Heap sizes: ${HEAP_SIZES[*]} MB"
echo "Multipliers: ${MULTIPLIERS[*]}"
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
# Function to run benchmark and collect metrics
################################################################################

run_benchmark() {
    local mode=$1           # "uninstrumented" or "instrumented"
    local heap_mb=$2        # Heap size in MB
    local multiplier=$3     # Multiplier label (e.g., "1.5x")
    
    # Make run_dir absolute path since we cd to COMPILE_DIR
    local run_dir="$(cd "$OUTPUT_DIR" && pwd)/${mode}/${multiplier}"
    mkdir -p "$run_dir"
    
    echo -ne "  ${multiplier} (${heap_mb}MB): "
    
    # Prepare Java command (Java 21 unified logging)
    local java_cmd=(
        java
    )
    
    # ElephantTracks agent needs ~3MB heap overhead
    # For instrumented runs, ensure minimum 6MB or add 3MB to configured size
    local actual_heap_mb=$heap_mb
    if [ "$mode" == "instrumented" ]; then
        if [ $heap_mb -lt 6 ]; then
            actual_heap_mb=6
            echo -n "[adjusted to ${actual_heap_mb}MB for agent] "
        fi
    fi
    
    java_cmd+=(-Xms${actual_heap_mb}m)
    java_cmd+=(-Xmx${actual_heap_mb}m)
    java_cmd+=(-XX:+UseG1GC)
    java_cmd+=(-Xlog:gc*:file=gc.log:time,level,tags)
    
    # Add instrumentation if needed
    if [ "$mode" == "instrumented" ]; then
        java_cmd+=(-javaagent:"$AGENT_JAR")
    fi
    
    # We'll cd to COMPILE_DIR, so use "." for classpath
    java_cmd+=(-cp "." "$BENCHMARK")
    
    # Run and measure time with memory tracking
    local start_time=$(date +%s.%N)
    
    # Change to COMPILE_DIR so agent can find classes and create trace there
    cd "$COMPILE_DIR"
    
    # Use /usr/bin/time to track memory statistics
    # -l flag gives detailed resource usage including RSS and page faults
    if /usr/bin/time -l "${java_cmd[@]}" > "$run_dir/output.txt" 2> "$run_dir/time_stats.txt"; then
        local end_time=$(date +%s.%N)
        local runtime=$(awk "BEGIN {printf \"%.3f\", $end_time - $start_time}")
        
        # Move generated files to run_dir
        [ -f "gc.log" ] && mv gc.log "$run_dir/"
        [ -f "trace" ] && mv trace "$run_dir/"
        [ -f "classs.list" ] && mv classs.list "$run_dir/"
        [ -f "fields.list" ] && mv fields.list "$run_dir/"
        [ -f "methods.list" ] && mv methods.list "$run_dir/"
        
        # Parse GC log for statistics
        local total_gc_time=0
        local gc_count=0
        
        if [ -f "$run_dir/gc.log" ]; then
            # Extract GC pause times (Java 21 unified logging format)
            # Look for "Pause" events and extract duration in ms
            gc_count=$(grep -c "Pause " "$run_dir/gc.log" 2>/dev/null | tr -d '\n\r ')
            # Default to 0 if empty
            gc_count=${gc_count:-0}
            
            # Sum up all GC pause times (convert from ms to seconds)
            # Format: "Pause Young ... XXX.XXXms" or "GC(X) Pause ... XXX.XXXms"
            total_gc_time=$(grep "Pause " "$run_dir/gc.log" 2>/dev/null | \
                           grep -oE "[0-9]+\.[0-9]+ms" | \
                           sed 's/ms//' | \
                           awk '{sum += $1} END {printf "%.3f", sum/1000}')
            # Default to 0.000 if empty
            total_gc_time=${total_gc_time:-0.000}
        fi
        
        # Calculate mutator time
        local mutator_time=$(awk "BEGIN {printf \"%.3f\", $runtime - $total_gc_time}")
        
        # Parse memory statistics from time output
        local max_rss_bytes=0
        local page_reclaims=0
        local page_faults=0
        
        if [ -f "$run_dir/time_stats.txt" ]; then
            # Extract maximum resident set size (in bytes on macOS)
            max_rss_bytes=$(grep "maximum resident set size" "$run_dir/time_stats.txt" 2>/dev/null | awk '{print $1}' | tr -d '\n\r ')
            max_rss_bytes=${max_rss_bytes:-0}
            # Extract page reclaims (soft page faults)
            page_reclaims=$(grep "page reclaims" "$run_dir/time_stats.txt" 2>/dev/null | awk '{print $1}' | tr -d '\n\r ')
            page_reclaims=${page_reclaims:-0}
            # Extract page faults (hard page faults)
            page_faults=$(grep "page faults" "$run_dir/time_stats.txt" 2>/dev/null | awk '{print $1}' | tr -d '\n\r ')
            page_faults=${page_faults:-0}
        fi
        
        # Convert RSS to MB for easier comparison
        local max_rss_mb=$(awk "BEGIN {printf \"%.2f\", $max_rss_bytes / 1024 / 1024}")
        
        # Calculate total pages accessed (approximation using 4KB pages)
        local total_pages=$((page_reclaims + page_faults))
        local footprint_mb=$(awk "BEGIN {printf \"%.2f\", $total_pages * 4096 / 1024 / 1024}")
        
        # Save metrics to run_dir
        cat > "$run_dir/metrics.txt" <<'METRICS_EOF'
# Performance Metrics
RUNTIME_SECONDS=RUNTIME_VALUE
GC_TIME_SECONDS=GC_TIME_VALUE
MUTATOR_TIME_SECONDS=MUTATOR_TIME_VALUE
GC_COUNT=GC_COUNT_VALUE
HEAP_SIZE_MB=HEAP_SIZE_VALUE
ACTUAL_HEAP_SIZE_MB=ACTUAL_HEAP_SIZE_VALUE
MODE=MODE_VALUE
MULTIPLIER=MULTIPLIER_VALUE

# Memory Footprint (Actual Physical Memory Usage)
MAX_RSS_MB=MAX_RSS_VALUE
PAGE_RECLAIMS=PAGE_RECLAIMS_VALUE
PAGE_FAULTS=PAGE_FAULTS_VALUE
TOTAL_PAGES=TOTAL_PAGES_VALUE
FOOTPRINT_MB=FOOTPRINT_VALUE
METRICS_EOF
        
        # Use sed to replace placeholders with actual values (macOS compatible)
        sed -i '' \
            -e "s/RUNTIME_VALUE/$runtime/" \
            -e "s/GC_TIME_VALUE/$total_gc_time/" \
            -e "s/MUTATOR_TIME_VALUE/$mutator_time/" \
            -e "s/GC_COUNT_VALUE/$gc_count/" \
            -e "s/HEAP_SIZE_VALUE/$heap_mb/" \
            -e "s/ACTUAL_HEAP_SIZE_VALUE/$actual_heap_mb/" \
            -e "s/MODE_VALUE/$mode/" \
            -e "s/MULTIPLIER_VALUE/$multiplier/" \
            -e "s/MAX_RSS_VALUE/$max_rss_mb/" \
            -e "s/PAGE_RECLAIMS_VALUE/$page_reclaims/" \
            -e "s/PAGE_FAULTS_VALUE/$page_faults/" \
            -e "s/TOTAL_PAGES_VALUE/$total_pages/" \
            -e "s/FOOTPRINT_VALUE/$footprint_mb/" \
            "$run_dir/metrics.txt"

        # Check if trace was generated (instrumented mode)
        if [ "$mode" == "instrumented" ] && [ -f "$run_dir/trace" ]; then
            local trace_lines=$(wc -l < "$run_dir/trace" | tr -d ' ')
            local alloc_count=$(grep -c "^[NA]" "$run_dir/trace" || echo 0)
            echo "TRACE_LINES=$trace_lines" >> "$run_dir/metrics.txt"
            echo "TRACE_ALLOCATIONS=$alloc_count" >> "$run_dir/metrics.txt"
            echo -e "${GREEN}OK${NC} [${runtime}s, GC=${total_gc_time}s, trace=${trace_lines} lines]"
        else
            echo -e "${GREEN}OK${NC} [${runtime}s, GC=${total_gc_time}s, mutator=${mutator_time}s]"
        fi
        
        cd "$PROJECT_ROOT"
        return 0
    else
        echo -e "${RED}FAILED${NC}"
        cd "$PROJECT_ROOT"
        return 1
    fi
}

################################################################################
# Run uninstrumented benchmarks (baseline)
################################################################################

echo -e "${YELLOW}[2/3] Running UNINSTRUMENTED benchmarks (baseline performance)...${NC}"
echo ""

for i in "${!HEAP_SIZES[@]}"; do
    heap_mb=${HEAP_SIZES[$i]}
    multiplier=${MULTIPLIERS[$i]}
    run_benchmark "uninstrumented" "$heap_mb" "$multiplier"
done

echo ""
echo -e "${GREEN}✓ Uninstrumented benchmarks complete${NC}"
echo ""

################################################################################
# Run instrumented benchmarks (generate traces)
################################################################################

echo -e "${YELLOW}[3/3] Running INSTRUMENTED benchmarks (with ElephantTracks)...${NC}"
echo ""
echo -e "${CYAN}Note: Instrumented runs are slower due to tracing overhead.${NC}"
echo -e "${CYAN}We only care about trace correctness, not timing.${NC}"
echo ""

for i in "${!HEAP_SIZES[@]}"; do
    heap_mb=${HEAP_SIZES[$i]}
    multiplier=${MULTIPLIERS[$i]}
    run_benchmark "instrumented" "$heap_mb" "$multiplier"
done

echo ""
echo -e "${GREEN}✓ Instrumented benchmarks complete${NC}"
echo ""

################################################################################
# Generate summary report
################################################################################

echo -e "${YELLOW}Generating summary report...${NC}"

SUMMARY_FILE="$OUTPUT_DIR/summary.txt"

cat > "$SUMMARY_FILE" << EOF
═══════════════════════════════════════════════════════════════════════
STEP 2: Native Java Benchmarks Summary
═══════════════════════════════════════════════════════════════════════

Benchmark: $BENCHMARK
GC: G1GC (Java 21)
Minimum Heap: ${MIN_HEAP_WITH_BUFFER_MB} MB

───────────────────────────────────────────────────────────────────────
UNINSTRUMENTED RESULTS (Baseline Performance)
───────────────────────────────────────────────────────────────────────

EOF

printf "%-10s %-12s %-15s %-15s %-10s %-15s %-15s\n" \
       "Heap" "Size (MB)" "Runtime (s)" "GC Time (s)" "GC Count" "Max RSS (MB)" "Pages Used" >> "$SUMMARY_FILE"
echo "────────────────────────────────────────────────────────────────────────────────────────────────" >> "$SUMMARY_FILE"

for i in "${!HEAP_SIZES[@]}"; do
    heap_mb=${HEAP_SIZES[$i]}
    multiplier=${MULTIPLIERS[$i]}
    metrics_file="$OUTPUT_DIR/uninstrumented/${multiplier}/metrics.txt"
    
    if [ -f "$metrics_file" ]; then
        source "$metrics_file"
        printf "%-10s %-12s %-15s %-15s %-10s %-15s %-15s\n" \
               "$multiplier" "$heap_mb" "$RUNTIME_SECONDS" "$GC_TIME_SECONDS" "$GC_COUNT" \
               "${MAX_RSS_MB:-N/A}" "${TOTAL_PAGES:-N/A}" >> "$SUMMARY_FILE"
    fi
done

cat >> "$SUMMARY_FILE" << EOF

───────────────────────────────────────────────────────────────────────
INSTRUMENTED RESULTS (ElephantTracks Tracing)
───────────────────────────────────────────────────────────────────────

EOF

printf "%-10s %-12s %-15s %-15s %-15s\n" \
       "Heap" "Size (MB)" "Runtime (s)" "Trace Lines" "Allocations" >> "$SUMMARY_FILE"
echo "───────────────────────────────────────────────────────────────────────" >> "$SUMMARY_FILE"

for i in "${!HEAP_SIZES[@]}"; do
    heap_mb=${HEAP_SIZES[$i]}
    multiplier=${MULTIPLIERS[$i]}
    metrics_file="$OUTPUT_DIR/instrumented/${multiplier}/metrics.txt"
    
    if [ -f "$metrics_file" ]; then
        source "$metrics_file"
        printf "%-10s %-12s %-15s %-15s %-15s\n" \
               "$multiplier" "$heap_mb" "$RUNTIME_SECONDS" \
               "${TRACE_LINES:-N/A}" "${TRACE_ALLOCATIONS:-N/A}" >> "$SUMMARY_FILE"
    fi
done

cat >> "$SUMMARY_FILE" << EOF

───────────────────────────────────────────────────────────────────────
MEMORY FOOTPRINT ANALYSIS (Actual vs Reported)
───────────────────────────────────────────────────────────────────────

Compares reported heap size (JVM -Xmx) with actual physical memory usage
measured by maximum resident set size (RSS) and heap pages accessed.

EOF

printf "%-10s %-15s %-15s %-15s %-15s\n" \
       "Heap" "Reported (MB)" "Actual RSS (MB)" "Overhead (MB)" "Overhead %" >> "$SUMMARY_FILE"
echo "────────────────────────────────────────────────────────────────────────────────────" >> "$SUMMARY_FILE"

for i in "${!HEAP_SIZES[@]}"; do
    heap_mb=${HEAP_SIZES[$i]}
    multiplier=${MULTIPLIERS[$i]}
    metrics_file="$OUTPUT_DIR/uninstrumented/${multiplier}/metrics.txt"
    
    if [ -f "$metrics_file" ]; then
        source "$metrics_file"
        if [ -n "$MAX_RSS_MB" ] && [ "$MAX_RSS_MB" != "0.00" ]; then
            overhead=$(awk "BEGIN {printf \"%.2f\", $MAX_RSS_MB - $heap_mb}")
            overhead_pct=$(awk "BEGIN {printf \"%.1f\", ($MAX_RSS_MB - $heap_mb) / $heap_mb * 100}")
            printf "%-10s %-15s %-15s %-15s %-15s\n" \
                   "$multiplier" "$heap_mb" "$MAX_RSS_MB" "$overhead" "$overhead_pct%" >> "$SUMMARY_FILE"
        fi
    fi
done

echo "" >> "$SUMMARY_FILE"
echo "Note: Overhead includes JVM metadata, code cache, thread stacks, etc." >> "$SUMMARY_FILE"
echo "" >> "$SUMMARY_FILE"
echo "═══════════════════════════════════════════════════════════════════════" >> "$SUMMARY_FILE"

echo -e "${GREEN}✓ Summary generated${NC}"
echo ""

# Display summary
cat "$SUMMARY_FILE"

echo ""
echo -e "${GREEN}════════════════════════════════════════════════════════════════${NC}"
echo -e "${GREEN}  Step 2 Complete${NC}"
echo -e "${GREEN}════════════════════════════════════════════════════════════════${NC}"
echo ""
echo "Results saved to: $OUTPUT_DIR"
echo "Summary: $SUMMARY_FILE"
echo ""
echo "Next: Run Step 3 to process traces and generate oracles"
echo ""
