#!/bin/bash
################################################################################
# STEP 3: Process Traces and Generate Oracles
#
# This script processes the ElephantTracks traces generated in Step 2:
#   1. Add death records using offline Merlin algorithm
#   2. Reorder death records to correct temporal positions
#   3. Build oracle files (CSV format) for gem5 simulation
#
# For each trace from Step 2:
#   - trace                 : Raw trace from instrumented run
#   - trace_with_deaths     : Deaths added by MerlinDeathTracker
#   - trace_reordered       : Deaths in correct temporal order
#   - oracle.csv            : Final oracle for gem5 (alloc/death events)
#   - oracle.txt            : Human-readable oracle
#
# The oracle files provide deterministic allocation/deallocation sequences
# for gem5 memory allocator simulation.
#
# Usage:
#   ./step3_process_traces.sh <results_dir>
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
RESULTS_DIR=$1

if [ -z "$RESULTS_DIR" ]; then
    echo "Usage: $0 <results_dir>"
    exit 1
fi

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
AGENT_JAR="$PROJECT_ROOT/javassist-inst/et2-instrumenter/target/instrumenter-1.0-SNAPSHOT-jar-with-dependencies.jar"

# Scripts for trace processing
REORDER_SCRIPT="$PROJECT_ROOT/reorder_deaths.py"
ORACLE_SCRIPT="$PROJECT_ROOT/build_oracle.py"

# Check scripts exist
if [ ! -f "$REORDER_SCRIPT" ]; then
    echo -e "${RED}✗ reorder_deaths.py not found at $REORDER_SCRIPT${NC}"
    exit 1
fi

if [ ! -f "$ORACLE_SCRIPT" ]; then
    echo -e "${RED}✗ build_oracle.py not found at $ORACLE_SCRIPT${NC}"
    exit 1
fi

INPUT_DIR="$RESULTS_DIR/step2_native_gc/instrumented"
OUTPUT_DIR="$RESULTS_DIR/step3_processed_traces"
mkdir -p "$OUTPUT_DIR"

echo -e "${BLUE}════════════════════════════════════════════════════════════════${NC}"
echo -e "${BLUE}  STEP 3: Process Traces and Generate Oracles${NC}"
echo -e "${BLUE}════════════════════════════════════════════════════════════════${NC}"
echo ""

# Find all trace directories from Step 2
TRACE_DIRS=($(find "$INPUT_DIR" -type d -mindepth 1 -maxdepth 1 | sort))

if [ ${#TRACE_DIRS[@]} -eq 0 ]; then
    echo -e "${RED}✗ No trace directories found in $INPUT_DIR${NC}"
    echo -e "${YELLOW}  Make sure Step 2 has completed successfully.${NC}"
    exit 1
fi

echo "Found ${#TRACE_DIRS[@]} trace(s) to process"
echo ""

################################################################################
# Process each trace
################################################################################

TOTAL_TRACES=${#TRACE_DIRS[@]}
CURRENT_TRACE=0

for trace_dir in "${TRACE_DIRS[@]}"; do
    CURRENT_TRACE=$((CURRENT_TRACE + 1))
    
    # Extract multiplier from directory name (e.g., "1.5x")
    multiplier=$(basename "$trace_dir")
    
    echo -e "${CYAN}[$CURRENT_TRACE/$TOTAL_TRACES] Processing: $multiplier${NC}"
    
    # Check if trace exists
    if [ ! -f "$trace_dir/trace" ]; then
        echo -e "  ${RED}✗ No trace file found, skipping${NC}"
        continue
    fi
    
    # Create output directory for this trace
    process_dir="$OUTPUT_DIR/$multiplier"
    mkdir -p "$process_dir"
    
    # Copy original trace
    cp "$trace_dir/trace" "$process_dir/trace"
    
    #--------------------------------------------------------------------------
    # Step 3a: Add death records with offline Merlin
    #--------------------------------------------------------------------------
    
    echo -n "  [1/3] Adding death records (MerlinDeathTracker)... "
    
    if java -cp "$AGENT_JAR" veroy.research.et2.javassist.MerlinDeathTracker \
            "$process_dir/trace" \
            "$process_dir/trace_with_deaths" \
            > "$process_dir/merlin_output.txt" 2>&1; then
        
        # Count deaths added
        death_count=$(grep -c "^D" "$process_dir/trace_with_deaths" || echo 0)
        echo -e "${GREEN}OK${NC} [$death_count deaths]"
    else
        echo -e "${RED}FAILED${NC}"
        echo -e "  ${YELLOW}See: $process_dir/merlin_output.txt${NC}"
        continue
    fi
    
    #--------------------------------------------------------------------------
    # Step 3b: Reorder deaths to correct temporal positions
    #--------------------------------------------------------------------------
    
    echo -n "  [2/3] Reordering deaths... "
    
    if python3 "$REORDER_SCRIPT" \
            "$process_dir/trace_with_deaths" \
            "$process_dir/trace_reordered" \
            > "$process_dir/reorder_output.txt" 2>&1; then
        
        reordered_lines=$(wc -l < "$process_dir/trace_reordered" | tr -d ' ')
        echo -e "${GREEN}OK${NC} [$reordered_lines lines]"
    else
        echo -e "${RED}FAILED${NC}"
        echo -e "  ${YELLOW}See: $process_dir/reorder_output.txt${NC}"
        continue
    fi
    
    #--------------------------------------------------------------------------
    # Step 3c: Build oracle files for gem5
    #--------------------------------------------------------------------------
    
    echo -n "  [3/3] Building oracle... "
    
    if python3 "$ORACLE_SCRIPT" \
            "$process_dir/trace_reordered" \
            --output "$process_dir/oracle.txt" \
            --csv "$process_dir/oracle.csv" \
            --stats \
            > "$process_dir/oracle_output.txt" 2>&1; then
        
        # Count oracle events (subtract header line)
        oracle_events=$(($(wc -l < "$process_dir/oracle.csv" | tr -d ' ') - 1))
        echo -e "${GREEN}OK${NC} [$oracle_events events]"
    else
        echo -e "${RED}FAILED${NC}"
        echo -e "  ${YELLOW}See: $process_dir/oracle_output.txt${NC}"
        continue
    fi
    
    #--------------------------------------------------------------------------
    # Create summary for this trace
    #--------------------------------------------------------------------------
    
    # Extract statistics
    trace_lines=$(wc -l < "$process_dir/trace" | tr -d ' ')
    alloc_count=$(grep -c "^[NA]" "$process_dir/trace" || echo 0)
    
    cat > "$process_dir/summary.txt" << EOF
═══════════════════════════════════════════════════════════════════════
Trace Processing Summary: $multiplier
═══════════════════════════════════════════════════════════════════════

Original Trace:
  Lines: $trace_lines
  Allocations: $alloc_count

After Merlin:
  Deaths added: $death_count

After Reordering:
  Total lines: $reordered_lines

Oracle:
  Events: $oracle_events
  Format: CSV (timestamp, event_type, object_id, size, ...)

Files Generated:
  - trace                 : Original trace from instrumented run
  - trace_with_deaths     : Deaths appended by Merlin
  - trace_reordered       : Deaths in temporal order
  - oracle.txt            : Human-readable oracle
  - oracle.csv            : Machine-readable oracle for gem5
  - merlin_output.txt     : Merlin processing log
  - reorder_output.txt    : Reordering log
  - oracle_output.txt     : Oracle builder log and statistics

═══════════════════════════════════════════════════════════════════════
EOF
    
    echo -e "  ${GREEN}✓ Complete${NC}"
    echo ""
    
done

################################################################################
# Generate master summary
################################################################################

echo -e "${YELLOW}Generating master summary...${NC}"

SUMMARY_FILE="$OUTPUT_DIR/master_summary.txt"

cat > "$SUMMARY_FILE" << EOF
═══════════════════════════════════════════════════════════════════════
STEP 3: Trace Processing Master Summary
Generated: $(date)
═══════════════════════════════════════════════════════════════════════

Total traces processed: $TOTAL_TRACES

───────────────────────────────────────────────────────────────────────
Trace Statistics
───────────────────────────────────────────────────────────────────────

EOF

printf "%-10s %-15s %-15s %-15s %-15s\n" \
       "Heap" "Trace Lines" "Allocations" "Deaths" "Oracle Events" >> "$SUMMARY_FILE"
echo "───────────────────────────────────────────────────────────────────────" >> "$SUMMARY_FILE"

for trace_dir in "${TRACE_DIRS[@]}"; do
    multiplier=$(basename "$trace_dir")
    process_dir="$OUTPUT_DIR/$multiplier"
    
    if [ -f "$process_dir/oracle.csv" ]; then
        trace_lines=$(wc -l < "$process_dir/trace" | tr -d ' ')
        alloc_count=$(grep -c "^[NA]" "$process_dir/trace" || echo 0)
        death_count=$(grep -c "^D" "$process_dir/trace_with_deaths" || echo 0)
        oracle_events=$(($(wc -l < "$process_dir/oracle.csv" | tr -d ' ') - 1))
        
        printf "%-10s %-15s %-15s %-15s %-15s\n" \
               "$multiplier" "$trace_lines" "$alloc_count" "$death_count" "$oracle_events" >> "$SUMMARY_FILE"
    fi
done

cat >> "$SUMMARY_FILE" << EOF

═══════════════════════════════════════════════════════════════════════

Processing Pipeline:
  1. Raw trace from instrumented Java run
  2. MerlinDeathTracker adds death records (offline algorithm)
  3. reorder_deaths.py moves deaths to correct temporal positions
  4. build_oracle.py generates oracle files for gem5 simulation

Output Directory: $OUTPUT_DIR

Each trace has:
  - oracle.csv : Input for gem5 memory allocator simulation
  - summary.txt : Processing statistics and file listing

═══════════════════════════════════════════════════════════════════════
EOF

echo -e "${GREEN}✓ Master summary generated${NC}"
echo ""

# Display summary
cat "$SUMMARY_FILE"

echo ""
echo -e "${GREEN}════════════════════════════════════════════════════════════════${NC}"
echo -e "${GREEN}  Step 3 Complete${NC}"
echo -e "${GREEN}════════════════════════════════════════════════════════════════${NC}"
echo ""
echo "Processed traces saved to: $OUTPUT_DIR"
echo "Master summary: $SUMMARY_FILE"
echo ""
echo "Next: Run Step 4 to simulate with gem5"
echo ""
