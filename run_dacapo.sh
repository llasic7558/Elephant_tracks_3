#!/bin/bash
# Run DaCapo benchmark with ET2 instrumentation

set -e

BENCHMARK=$1
SIZE=${2:-small}  # default to small workload
ITERATIONS=${3:-1}  # default to 1 iteration

if [ -z "$BENCHMARK" ]; then
    echo "Usage: $0 <benchmark> [size] [iterations]"
    echo ""
    echo "Available benchmarks:"
    echo "  avrora batik biojava cassandra eclipse fop graphchi h2 h2o jme"
    echo "  jython kafka luindex lusearch pmd spring sunflow tomcat"
    echo "  tradebeans tradesoap xalan zxing"
    echo ""
    echo "Sizes: small, default, large"
    echo ""
    echo "Example: $0 avrora small 1"
    exit 1
fi

DACAPO_JAR="../dacapo-23.11-MR2-chopin/dacapo-23.11-MR2-chopin.jar"
INSTRUMENTER_JAR="./javassist-inst/et2-instrumenter/target/instrumenter-1.0-SNAPSHOT-jar-with-dependencies.jar"

if [ ! -f "$DACAPO_JAR" ]; then
    echo "Error: DaCapo jar not found at $DACAPO_JAR"
    exit 1
fi

if [ ! -f "$INSTRUMENTER_JAR" ]; then
    echo "Error: Instrumenter jar not found at $INSTRUMENTER_JAR"
    exit 1
fi

# Create output directory
OUTPUT_DIR="dacapo_results/${BENCHMARK}_${SIZE}"
mkdir -p "$OUTPUT_DIR"

echo "=== Running DaCapo Benchmark with ET2 Instrumentation ==="
echo "Benchmark: $BENCHMARK"
echo "Workload size: $SIZE"
echo "Iterations: $ITERATIONS"
echo "Output directory: $OUTPUT_DIR"
echo ""

# Clean previous ET2 output files
rm -f classes.list methods.list fields.list trace

# Run the benchmark
echo "Starting benchmark..."
java -javaagent:"$INSTRUMENTER_JAR" \
     -jar "$DACAPO_JAR" \
     --no-validation \
     -s "$SIZE" \
     -n "$ITERATIONS" \
     "$BENCHMARK" 2>&1 | tee "$OUTPUT_DIR/benchmark_output.txt"

echo ""
echo "=== Benchmark Complete ==="

# Move ET2 output files to output directory
if [ -f "trace" ]; then
    mv trace "$OUTPUT_DIR/"
    echo "✓ Moved trace file"
fi

if [ -f "classes.list" ]; then
    mv classes.list "$OUTPUT_DIR/"
    echo "✓ Moved classes.list"
fi

if [ -f "methods.list" ]; then
    mv methods.list "$OUTPUT_DIR/"
    echo "✓ Moved methods.list"
fi

if [ -f "fields.list" ]; then
    mv fields.list "$OUTPUT_DIR/"
    echo "✓ Moved fields.list"
fi

# Generate summary
echo ""
echo "=== Trace Summary ==="
if [ -f "$OUTPUT_DIR/trace" ]; then
    TOTAL_LINES=$(wc -l < "$OUTPUT_DIR/trace")
    echo "Total trace records: $TOTAL_LINES"
    echo ""
    echo "Record type counts:"
    grep -o "^." "$OUTPUT_DIR/trace" | sort | uniq -c | awk '{print "  " $2 " records: " $1}'
    echo ""
    echo "Output saved in: $OUTPUT_DIR"
else
    echo "Warning: No trace file generated"
fi

echo ""
echo "To process with pipeline, run:"
echo "  ./convert_metadata.sh $OUTPUT_DIR"
echo "  ./run_simulator.sh $OUTPUT_DIR"
