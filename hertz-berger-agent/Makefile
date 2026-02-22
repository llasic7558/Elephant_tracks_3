# Makefile for Hertz-Berger JVMTI Agent
# 
# Compiles a JVMTI agent that implements oracle-guided explicit memory management
# as described in Hertz & Berger (OOPSLA 2005)

# Detect OS
UNAME_S := $(shell uname -s)

# Compiler
CXX = g++

# Java paths
JAVA_HOME ?= $(shell /usr/libexec/java_home)
JAVA_INCLUDE = -I$(JAVA_HOME)/include

# OS-specific settings
ifeq ($(UNAME_S),Darwin)
    # macOS
    JAVA_INCLUDE += -I$(JAVA_HOME)/include/darwin
    AGENT_LIB = libHertzBergerAgent.dylib
    LDFLAGS = -dynamiclib
else ifeq ($(UNAME_S),Linux)
    # Linux
    JAVA_INCLUDE += -I$(JAVA_HOME)/include/linux
    AGENT_LIB = libHertzBergerAgent.so
    LDFLAGS = -shared
else
    $(error Unsupported OS: $(UNAME_S))
endif

# Compiler flags
CXXFLAGS = -std=c++11 -O2 -Wall -Wextra -fPIC $(JAVA_INCLUDE)

# Source files
SOURCES = HertzBergerAgent.cc
OBJECTS = $(SOURCES:.cc=.o)

# Targets
.PHONY: all clean install test help

all: $(AGENT_LIB)

$(AGENT_LIB): $(OBJECTS)
	@echo "Linking JVMTI agent: $@"
	$(CXX) $(LDFLAGS) -o $@ $^
	@echo "✓ Agent compiled successfully: $(AGENT_LIB)"

%.o: %.cc
	@echo "Compiling: $<"
	$(CXX) $(CXXFLAGS) -c $< -o $@

clean:
	@echo "Cleaning build artifacts..."
	rm -f $(OBJECTS) $(AGENT_LIB)
	@echo "✓ Clean complete"

install: $(AGENT_LIB)
	@echo "Installing agent to ../lib/"
	mkdir -p ../lib
	cp $(AGENT_LIB) ../lib/
	@echo "✓ Installed to ../lib/$(AGENT_LIB)"

test: $(AGENT_LIB)
	@echo "Testing agent with SimpleTrace..."
	@echo "Make sure you have:"
	@echo "  1. Compiled SimpleTrace.java"
	@echo "  2. Generated oracle with ElephantTracks + Merlin"
	@echo ""
	@echo "Run:"
	@echo "  java -agentpath:./$(AGENT_LIB)=../pipeline_results/SimpleTrace/simulator_output.log \\"
	@echo "       -cp ../java SimpleTrace"

help:
	@echo "Hertz-Berger JVMTI Agent Build System"
	@echo ""
	@echo "Targets:"
	@echo "  all      - Build the agent (default)"
	@echo "  clean    - Remove build artifacts"
	@echo "  install  - Install agent to ../lib/"
	@echo "  test     - Show test command"
	@echo "  help     - Show this help"
	@echo ""
	@echo "Usage:"
	@echo "  make                  # Build agent"
	@echo "  make install          # Build and install"
	@echo ""
	@echo "Running:"
	@echo "  java -agentpath:./$(AGENT_LIB)=oracle.log -jar benchmark.jar"
