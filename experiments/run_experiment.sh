#!/bin/bash
################################################################################
# ElephantTracks + gem5 Experimental Pipeline
# 
# This script orchestrates a complete experimental workflow for analyzing
# memory management performance with different heap sizes, following the
# methodology from the original ElephantTracks paper.
#
# Experimental Design:
# - Benchmark: LotsOfAllocs (1000 allocations, linked list)
# - GC: G1GC on Java 21 
# - Heap sizes: {1.5×, 2×, 3×, 4×, 5× minimum heap}
# - Metrics: Runtime, GC time, mutator time, peak RSS, cache misses, etc.
#
# Pipeline Steps:
#   1. Calculate minimum heap size for the workload
#   2. Run native Java (uninstrumented + instrumented) at each heap size
#   3. Process traces to generate oracles
#   4. Run gem5 simulations with different allocators
#   5. Analyze and visualize results
#
# Usage:
#   ./run_experiment.sh [--skip-step STEP] [--only-step STEP]
#
# Author: Luka
# Date: November 2025
################################################################################

set -e  # Exit on any error

# Color codes for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
PURPLE='\033[0;35m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

# Base directory
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

# Configuration
BENCHMARK="LotsOfAllocs"
JAVA_VERSION="21"
GC_TYPE="G1GC"
HEAP_MULTIPLIERS=(1.5 2.0 3.0 4.0 5.0)  # Multipliers for minimum heap

# Output directory
RESULTS_DIR="$PROJECT_ROOT/experiment_results/$(date +%Y%m%d_%H%M%S)"
mkdir -p "$RESULTS_DIR"

# Logging
LOG_FILE="$RESULTS_DIR/experiment.log"
exec > >(tee -a "$LOG_FILE") 2>&1

################################################################################
# Helper Functions
################################################################################

print_header() {
    echo ""
    echo -e "${PURPLE}═══════════════════════════════════════════════════════════════════════${NC}"
    echo -e "${PURPLE}  $1${NC}"
    echo -e "${PURPLE}═══════════════════════════════════════════════════════════════════════${NC}"
    echo ""
}

print_step() {
    echo ""
    echo -e "${CYAN}▶ STEP $1: $2${NC}"
    echo ""
}

print_success() {
    echo -e "${GREEN}✓ $1${NC}"
}

print_warning() {
    echo -e "${YELLOW}⚠ $1${NC}"
}

print_error() {
    echo -e "${RED}✗ $1${NC}"
}

print_info() {
    echo -e "${BLUE}ℹ $1${NC}"
}

################################################################################
# Parse Command Line Arguments
################################################################################

SKIP_STEP=""
ONLY_STEP=""

while [[ $# -gt 0 ]]; do
    case $1 in
        --skip-step)
            SKIP_STEP="$2"
            shift 2
            ;;
        --only-step)
            ONLY_STEP="$2"
            shift 2
            ;;
        -h|--help)
            echo "Usage: $0 [OPTIONS]"
            echo ""
            echo "Options:"
            echo "  --skip-step STEP    Skip a specific step (1-5)"
            echo "  --only-step STEP    Run only a specific step (1-5)"
            echo "  -h, --help          Show this help message"
            echo ""
            echo "Steps:"
            echo "  1: Calculate minimum heap size"
            echo "  2: Run native Java benchmarks"
            echo "  3: Process traces (reorder deaths, build oracles)"
            echo "  4: Run gem5 simulations"
            echo "  5: Analyze and visualize results"
            exit 0
            ;;
        *)
            print_error "Unknown option: $1"
            exit 1
            ;;
    esac
done

################################################################################
# Main Execution
################################################################################

print_header "ElephantTracks + gem5 Experimental Pipeline"

print_info "Benchmark: $BENCHMARK"
print_info "Java Version: $JAVA_VERSION"
print_info "GC Type: $GC_TYPE"
print_info "Heap Multipliers: ${HEAP_MULTIPLIERS[*]}"
print_info "Results Directory: $RESULTS_DIR"
print_info "Log File: $LOG_FILE"

# Check prerequisites
print_info "Checking prerequisites..."

# Check Java version
JAVA_ACTUAL=$(java -version 2>&1 | head -n 1 | cut -d'"' -f2 | cut -d'.' -f1)
if [ "$JAVA_ACTUAL" != "$JAVA_VERSION" ]; then
    print_warning "Java version mismatch: expected $JAVA_VERSION, found $JAVA_ACTUAL"
fi

# Check ElephantTracks agent
AGENT_JAR="$PROJECT_ROOT/javassist-inst/et2-instrumenter/target/instrumenter-1.0-SNAPSHOT-jar-with-dependencies.jar"
if [ ! -f "$AGENT_JAR" ]; then
    print_error "ElephantTracks agent not found. Building..."
    cd "$PROJECT_ROOT/javassist-inst/et2-instrumenter"
    mvn clean package -q
    cd "$PROJECT_ROOT"
fi

print_success "Prerequisites OK"

################################################################################
# STEP 1: Calculate Minimum Heap Size
################################################################################

should_run_step() {
    local step=$1
    if [ -n "$ONLY_STEP" ] && [ "$ONLY_STEP" != "$step" ]; then
        return 1
    fi
    if [ "$SKIP_STEP" == "$step" ]; then
        return 1
    fi
    return 0
}

if should_run_step "1"; then
    print_step "1" "Calculate Minimum Heap Size"
    bash "$SCRIPT_DIR/step1_calculate_min_heap.sh" "$BENCHMARK" "$RESULTS_DIR"
else
    print_warning "Skipping Step 1"
fi

################################################################################
# STEP 2: Run Native Java Benchmarks
################################################################################

if should_run_step "2"; then
    print_step "2" "Run Native Java Benchmarks (Uninstrumented + Instrumented)"
    bash "$SCRIPT_DIR/step2_run_native_gc.sh" "$BENCHMARK" "$RESULTS_DIR"
else
    print_warning "Skipping Step 2"
fi

################################################################################
# STEP 3: Process Traces
################################################################################

if should_run_step "3"; then
    print_step "3" "Process Traces (Reorder Deaths + Build Oracles)"
    bash "$SCRIPT_DIR/step3_process_traces.sh" "$RESULTS_DIR"
else
    print_warning "Skipping Step 3"
fi

################################################################################
# STEP 4: Run gem5 Simulations
################################################################################

if should_run_step "4"; then
    print_step "4" "Run gem5 Simulations"
    bash "$SCRIPT_DIR/step4_gem5_simulate.sh" "$RESULTS_DIR"
else
    print_warning "Skipping Step 4"
fi

################################################################################
# STEP 5: Analyze Results
################################################################################

if should_run_step "5"; then
    print_step "5" "Analyze and Visualize Results"
    python3 "$SCRIPT_DIR/step5_analyze_results.py" "$RESULTS_DIR"
else
    print_warning "Skipping Step 5"
fi

################################################################################
# Summary
################################################################################

print_header "Experiment Complete"

print_success "All steps completed successfully!"
print_info "Results saved to: $RESULTS_DIR"
print_info "Log file: $LOG_FILE"

echo ""
echo "Next steps:"
echo "  1. Review the analysis report: $RESULTS_DIR/analysis/summary_report.txt"
echo "  2. View plots: $RESULTS_DIR/analysis/plots/"
echo "  3. Examine raw data: $RESULTS_DIR/data/"
echo ""
