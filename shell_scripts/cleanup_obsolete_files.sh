#!/bin/bash
# Cleanup Script: Remove obsolete files from wrong Hertz-Berger approach
#
# This script identifies and optionally removes files from the incorrect
# trace-replay approach that has been replaced by the JVMTI agent approach.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

echo "================================================================================"
echo "Hertz-Berger Cleanup Script"
echo "================================================================================"
echo ""
echo "This script identifies obsolete files from the WRONG approach (trace replay)"
echo "that should be removed now that we have the CORRECT approach (JVMTI agent)."
echo ""

# Files to remove (from wrong trace-replay approach)
OBSOLETE_FILES=(
    # Old TraceReplayer files (wrong approach - replays trace separately)
    "gem5-simulation/src/TraceReplayer.c"
    "gem5-simulation/src/TraceReplayerEnhanced.cpp"
    "gem5-simulation/src/TraceReplayer_OLD.cpp"
    "gem5-workspace/TraceReplayer.c"
    "manual_test/TraceReplayer.cpp"
    
    # Old build scripts for TraceReplayer
    "gem5-simulation/build_and_test.sh"
    
    # Old (wrong) methodology documentation
    "HERTZ_BERGER_METHODOLOGY.md"  # Describes wrong approach
    "QUICKSTART_HERTZ_BERGER.md"   # Describes wrong approach
    "run_hertz_berger_experiment.sh"  # Uses wrong TraceReplayer
    "create_hertz_berger_plot.py"  # Still useful, but needs update
)

# Directories to clean
OBSOLETE_DIRS=(
    "test_results/20251118_180743"  # Old test results
)

echo "================================================================================"
echo "OBSOLETE FILES (Wrong Approach - Trace Replay)"
echo "================================================================================"
echo ""

# Check which files exist
FILES_TO_DELETE=()
MISSING_FILES=()

for file in "${OBSOLETE_FILES[@]}"; do
    if [ -f "$file" ]; then
        size=$(du -h "$file" | cut -f1)
        echo -e "${RED}[DELETE]${NC} $file ($size)"
        FILES_TO_DELETE+=("$file")
    elif [ ! -e "$file" ]; then
        echo -e "${GREEN}[MISSING]${NC} $file (already removed)"
        MISSING_FILES+=("$file")
    fi
done

echo ""
echo "================================================================================"
echo "OBSOLETE DIRECTORIES"
echo "================================================================================"
echo ""

DIRS_TO_DELETE=()
for dir in "${OBSOLETE_DIRS[@]}"; do
    if [ -d "$dir" ]; then
        size=$(du -sh "$dir" | cut -f1)
        items=$(find "$dir" -type f | wc -l | tr -d ' ')
        echo -e "${RED}[DELETE]${NC} $dir/ ($size, $items files)"
        DIRS_TO_DELETE+=("$dir")
    else
        echo -e "${GREEN}[MISSING]${NC} $dir/ (already removed)"
    fi
done

echo ""
echo "================================================================================"
echo "KEEP (Still Valid or Useful)"
echo "================================================================================"
echo ""

KEEP_FILES=(
    "build_oracle_from_simulator.py"  # Still needed to build oracle CSV
    "build_true_oracle.py"  # Alternative oracle builder
    "analyze_results.py"  # For analyzing gem5 results
    "hertz-berger-agent/"  # NEW CORRECT implementation
)

for item in "${KEEP_FILES[@]}"; do
    if [ -e "$item" ]; then
        echo -e "${GREEN}[KEEP]${NC} $item"
    fi
done

echo ""
echo "================================================================================"
echo "SUMMARY"
echo "================================================================================"
echo ""

total_files=${#FILES_TO_DELETE[@]}
total_dirs=${#DIRS_TO_DELETE[@]}

echo "Files to delete:       $total_files"
echo "Directories to delete: $total_dirs"
echo ""

if [ $total_files -eq 0 ] && [ $total_dirs -eq 0 ]; then
    echo -e "${GREEN}✓ All obsolete files already removed!${NC}"
    exit 0
fi

# Ask for confirmation
echo -e "${YELLOW}WARNING: This will permanently delete the above files!${NC}"
echo ""
read -p "Do you want to proceed with deletion? (y/N): " -n 1 -r
echo ""

if [[ ! $REPLY =~ ^[Yy]$ ]]; then
    echo "Cancelled. No files were deleted."
    exit 0
fi

echo ""
echo "================================================================================"
echo "DELETING FILES"
echo "================================================================================"
echo ""

# Delete files
for file in "${FILES_TO_DELETE[@]}"; do
    echo "Deleting: $file"
    rm -f "$file"
done

# Delete directories
for dir in "${DIRS_TO_DELETE[@]}"; do
    echo "Deleting: $dir/"
    rm -rf "$dir"
done

echo ""
echo -e "${GREEN}✓ Cleanup complete!${NC}"
echo ""
echo "================================================================================"
echo "NEXT STEPS"
echo "================================================================================"
echo ""
echo "1. Build the correct Hertz-Berger agent:"
echo "   cd hertz-berger-agent && make"
echo ""
echo "2. Generate oracle with ElephantTracks + Merlin:"
echo "   java -javaagent:et3-agent.jar YourBenchmark"
echo "   ./simulator < trace > simulator_output.log"
echo ""
echo "3. Run with oracle-guided explicit memory management:"
echo "   java -agentpath:./hertz-berger-agent/libHertzBergerAgent.so=simulator_output.log \\"
echo "        -jar YourBenchmark.jar"
echo ""
echo "See hertz-berger-agent/README.md for complete instructions."
echo ""
