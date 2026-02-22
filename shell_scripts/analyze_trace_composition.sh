#!/bin/bash
# Analyze trace composition from sample

TRACE_FILE=${1:-trace}
SAMPLE_SIZE=${2:-1000000}

echo "Analyzing trace composition..."
echo "Trace file: $TRACE_FILE"
echo "Sample size: $SAMPLE_SIZE records"
echo ""

# Get total size and line count
TOTAL_LINES=$(wc -l < "$TRACE_FILE")
FILE_SIZE=$(ls -lh "$TRACE_FILE" | awk '{print $5}')

echo "Total records: $TOTAL_LINES"
echo "File size: $FILE_SIZE"
echo ""

# Sample the trace (first million records)
echo "Record type distribution (from first $SAMPLE_SIZE records):"
head -n "$SAMPLE_SIZE" "$TRACE_FILE" | grep -o "^." | sort | uniq -c | sort -rn | \
  awk -v total="$SAMPLE_SIZE" '{
    pct = ($1 / total) * 100;
    printf "  %s: %10d records (%.1f%%)\n", $2, $1, pct
  }'

echo ""
echo "Estimated full trace composition:"
head -n "$SAMPLE_SIZE" "$TRACE_FILE" | grep -o "^." | sort | uniq -c | sort -rn | \
  awk -v total="$TOTAL_LINES" -v sample="$SAMPLE_SIZE" '{
    estimated = int(($1 / sample) * total);
    pct = ($1 / sample) * 100;
    printf "  %s: ~%11d records (%.1f%%)\n", $2, estimated, pct
  }'

echo ""
echo "Impact of removing record types:"
echo ""

# Calculate sizes without W
W_PCT=$(head -n "$SAMPLE_SIZE" "$TRACE_FILE" | grep -o "^." | sort | uniq -c | grep "W" | awk -v s="$SAMPLE_SIZE" '{print ($1/s)*100}')
echo "Without W (Witness) records:"
echo "  - Trace size reduction: ~${W_PCT}%"
echo "  - Impact: Lose field read tracking, but type inference still works via M records"
echo ""

# Calculate sizes without U  
U_PCT=$(head -n "$SAMPLE_SIZE" "$TRACE_FILE" | grep -o "^." | sort | uniq -c | grep "U" | awk -v s="$SAMPLE_SIZE" '{print ($1/s)*100}')
echo "Without U (Update) records:"
echo "  - Trace size reduction: ~${U_PCT}%"
echo "  - Impact: CRITICAL - Cannot compute accurate object death times!"
echo ""

# Calculate combined
COMBINED_PCT=$(head -n "$SAMPLE_SIZE" "$TRACE_FILE" | grep -o "^." | sort | uniq -c | grep -E "^.*[WU]$" | awk -v s="$SAMPLE_SIZE" '{sum+=$1} END {print (sum/s)*100}')
echo "Without both W and U records:"
echo "  - Trace size reduction: ~${COMBINED_PCT}%"
echo "  - Impact: Cannot accurately track object lifetimes"
