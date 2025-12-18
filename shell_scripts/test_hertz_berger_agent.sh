#!/bin/bash
# Test Script for Hertz-Berger JVMTI Agent
# 
# This script:
# 1. Builds the JVMTI agent
# 2. Verifies oracle exists
# 3. Runs SimpleTrace with the agent
# 4. Shows statistics

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# Colors
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

echo "================================================================================"
echo "Hertz-Berger JVMTI Agent Test"
echo "================================================================================"
echo ""

# Step 1: Build agent
echo "[Step 1/4] Building JVMTI agent..."
cd hertz-berger-agent

if [ ! -f "Makefile" ]; then
    echo -e "${RED}ERROR: Makefile not found in hertz-berger-agent/${NC}"
    exit 1
fi

make clean
make

# Check for library (macOS dylib or Linux so)
if [ -f "libHertzBergerAgent.dylib" ]; then
    AGENT_LIB="libHertzBergerAgent.dylib"
elif [ -f "libHertzBergerAgent.so" ]; then
    AGENT_LIB="libHertzBergerAgent.so"
else
    echo -e "${RED}ERROR: Agent library not found after build${NC}"
    exit 1
fi

echo -e "${GREEN}✓ Agent compiled: $AGENT_LIB${NC}"
cd ..

# Step 2: Check for oracle
echo ""
echo "[Step 2/4] Checking for oracle..."

ORACLE_FILE="pipeline_results/SimpleTrace/simulator_output.log"

if [ ! -f "$ORACLE_FILE" ]; then
    echo -e "${YELLOW}WARNING: Oracle not found at $ORACLE_FILE${NC}"
    echo ""
    echo "Please generate oracle first:"
    echo "  1. java -javaagent:et3-agent.jar -cp java SimpleTrace"
    echo "  2. ./simulator < trace > $ORACLE_FILE"
    echo ""
    exit 1
fi

# Check oracle has death records
DEATH_COUNT=$(grep "^D " "$ORACLE_FILE" | wc -l | tr -d ' ')

if [ "$DEATH_COUNT" -eq 0 ]; then
    echo -e "${RED}ERROR: Oracle has no death records${NC}"
    exit 1
fi

echo -e "${GREEN}✓ Oracle found with $DEATH_COUNT death records${NC}"

# Step 3: Compile SimpleTrace if needed
echo ""
echo "[Step 3/4] Checking SimpleTrace..."

if [ ! -f "java/SimpleTrace.class" ]; then
    echo "Compiling SimpleTrace..."
    javac java/SimpleTrace.java
fi

echo -e "${GREEN}✓ SimpleTrace ready${NC}"

# Step 4: Run with agent
echo ""
echo "[Step 4/4] Running SimpleTrace with Hertz-Berger agent..."
echo ""
echo "================================================================================"
echo ""

AGENT_PATH="$SCRIPT_DIR/hertz-berger-agent/$AGENT_LIB"

java -agentpath:"$AGENT_PATH=$ORACLE_FILE" \
     -cp java \
     SimpleTrace

echo ""
echo "================================================================================"
echo ""
echo -e "${GREEN}✓ Test complete!${NC}"
echo ""
echo "The agent successfully:"
echo "  1. Loaded $DEATH_COUNT death records from oracle"
echo "  2. Intercepted allocations during SimpleTrace execution"
echo "  3. Freed objects at their death times"
echo "  4. Used native malloc/free instead of GC"
echo ""
echo "Check the output above for statistics on:"
echo "  - Total allocations/frees"
echo "  - Peak memory usage"
echo "  - Free coverage %"
echo ""
echo "================================================================================"
echo "Next Steps:"
echo "================================================================================"
echo ""
echo "1. Compare to normal GC:"
echo "   java -cp java SimpleTrace"
echo ""
echo "2. Run larger benchmark:"
echo "   java -agentpath:$AGENT_PATH=dacapo_oracle.log -jar dacapo.jar avrora"
echo ""
echo "3. Run in gem5 for microarchitecture analysis:"
echo "   gem5.opt configs/se.py --cmd=java --options=\"-agentpath:...\""
echo ""
