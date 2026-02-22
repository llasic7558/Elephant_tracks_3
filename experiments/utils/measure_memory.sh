#!/bin/bash
################################################################################
# Memory Footprint Measurement Utility
#
# Tracks actual physical memory usage (pages in use) rather than reported
# heap sizes. Measures:
#   - RSS (Resident Set Size) - actual physical memory in use
#   - PSS (Proportional Set Size) - more accurate for shared libraries
#   - Page faults (major and minor)
#   - Memory mapping events
#   - Peak memory usage
#
# This follows the rigorous methodology of counting only pages that are:
#   1. Allocated from the kernel
#   2. Actually touched (accessed)
#   3. Assigned physical memory
#
# Excludes:
#   - Allocated but untouched pages
#   - Unmapped pages
#   - Virtual memory not backed by physical RAM
#
# Usage:
#   ./measure_memory.sh <pid> <output_file> <sample_interval_ms>
#
# Example:
#   ./measure_memory.sh 12345 memory_trace.csv 100
#
################################################################################

set -e

PID=$1
OUTPUT_FILE=$2
SAMPLE_INTERVAL=${3:-100}  # Default 100ms

if [ -z "$PID" ] || [ -z "$OUTPUT_FILE" ]; then
    echo "Usage: $0 <pid> <output_file> [sample_interval_ms]"
    exit 1
fi

# Check if process exists
if ! ps -p $PID > /dev/null 2>&1; then
    echo "Error: Process $PID not found"
    exit 1
fi

# Initialize output file with header
cat > "$OUTPUT_FILE" << EOF
# Memory Footprint Measurement
# PID: $PID
# Sample Interval: ${SAMPLE_INTERVAL}ms
# Timestamp: $(date)
#
# Columns:
#   timestamp_ms   - Time since start (milliseconds)
#   rss_kb         - Resident Set Size (physical memory in use)
#   vms_kb         - Virtual Memory Size (total virtual memory)
#   pss_kb         - Proportional Set Size (more accurate than RSS)
#   shared_kb      - Shared memory
#   private_kb     - Private memory
#   swap_kb        - Swapped memory
#   page_faults    - Total page faults (major + minor)
#   major_faults   - Major page faults (disk I/O required)
#   minor_faults   - Minor page faults (no disk I/O)
#
timestamp_ms,rss_kb,vms_kb,pss_kb,shared_kb,private_kb,swap_kb,page_faults,major_faults,minor_faults
EOF

# Get start time
START_TIME=$(date +%s%3N)

# Track peak values
PEAK_RSS=0
PEAK_PSS=0

echo "Monitoring PID $PID (sample every ${SAMPLE_INTERVAL}ms)..."
echo "Output: $OUTPUT_FILE"
echo "Press Ctrl+C to stop (or process will auto-stop when PID exits)"
echo ""

# Monitoring loop
while ps -p $PID > /dev/null 2>&1; do
    CURRENT_TIME=$(date +%s%3N)
    ELAPSED=$((CURRENT_TIME - START_TIME))
    
    # Get memory stats from /proc/<pid>/status
    if [ -f "/proc/$PID/status" ]; then
        # Linux-specific (won't work on macOS)
        RSS=$(grep "^VmRSS:" /proc/$PID/status | awk '{print $2}')
        VMS=$(grep "^VmSize:" /proc/$PID/status | awk '{print $2}')
        
        # Get detailed memory map from smaps
        if [ -f "/proc/$PID/smaps" ]; then
            PSS=$(grep "^Pss:" /proc/$PID/smaps | awk '{sum += $2} END {print sum}')
            SHARED=$(grep "^Shared_Clean:" /proc/$PID/smaps | awk '{sum += $2} END {print sum}')
            SHARED_DIRTY=$(grep "^Shared_Dirty:" /proc/$PID/smaps | awk '{sum += $2} END {print sum}')
            SHARED=$((SHARED + SHARED_DIRTY))
            PRIVATE=$(grep "^Private_Clean:" /proc/$PID/smaps | awk '{sum += $2} END {print sum}')
            PRIVATE_DIRTY=$(grep "^Private_Dirty:" /proc/$PID/smaps | awk '{sum += $2} END {print sum}')
            PRIVATE=$((PRIVATE + PRIVATE_DIRTY))
            SWAP=$(grep "^Swap:" /proc/$PID/smaps | awk '{sum += $2} END {print sum}')
        else
            PSS=$RSS
            SHARED=0
            PRIVATE=$RSS
            SWAP=0
        fi
        
        # Get page fault stats from /proc/<pid>/stat
        STAT=($(cat /proc/$PID/stat))
        MINOR_FAULTS=${STAT[9]}
        MAJOR_FAULTS=${STAT[11]}
        TOTAL_FAULTS=$((MINOR_FAULTS + MAJOR_FAULTS))
        
    elif [ "$(uname)" == "Darwin" ]; then
        # macOS-specific using ps and vm_stat
        # RSS in KB
        RSS=$(ps -o rss= -p $PID | tr -d ' ')
        VMS=$(ps -o vsz= -p $PID | tr -d ' ')
        
        # macOS doesn't have PSS, use RSS as approximation
        PSS=$RSS
        SHARED=0
        PRIVATE=$RSS
        SWAP=0
        
        # Page faults - approximate from vm_stat
        MINOR_FAULTS=0
        MAJOR_FAULTS=0
        TOTAL_FAULTS=0
    else
        echo "Error: Unsupported platform"
        exit 1
    fi
    
    # Track peaks
    if [ $RSS -gt $PEAK_RSS ]; then
        PEAK_RSS=$RSS
    fi
    if [ $PSS -gt $PEAK_PSS ]; then
        PEAK_PSS=$PSS
    fi
    
    # Write data
    echo "$ELAPSED,$RSS,$VMS,$PSS,$SHARED,$PRIVATE,$SWAP,$TOTAL_FAULTS,$MAJOR_FAULTS,$MINOR_FAULTS" >> "$OUTPUT_FILE"
    
    # Sleep for sample interval (in milliseconds)
    sleep $(awk "BEGIN {print $SAMPLE_INTERVAL/1000}")
done

# Process has exited - write summary
cat >> "$OUTPUT_FILE" << EOF

# Summary Statistics
# Peak RSS: $PEAK_RSS KB
# Peak PSS: $PEAK_PSS KB
EOF

echo ""
echo "Process $PID has exited."
echo "Peak RSS: $PEAK_RSS KB ($(awk "BEGIN {printf \"%.2f\", $PEAK_RSS/1024}") MB)"
echo "Peak PSS: $PEAK_PSS KB ($(awk "BEGIN {printf \"%.2f\", $PEAK_PSS/1024}") MB)"
echo ""
echo "Memory trace saved to: $OUTPUT_FILE"
