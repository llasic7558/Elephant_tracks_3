# Elephant Tracks 2 (ET2) - JNIF/JVMTI Agent

**Status**: DEPRECATED - Replaced by ET3 (Javassist-based)

These files are from the ET2 implementation that used:
- JNIF library for native bytecode instrumentation
- JVMTI agent written in C++
- CMake build system

## Why Deprecated

From the main README:
> "Instead of using the [JNIF] library for instrumentation through 
> the JVMTI interface, ET3 uses the Javassist library"

ET2 couldn't successfully run DaCapo benchmarks, so ET3 was created
using Javassist (pure Java) instead.

## Current Implementation

See `javassist-inst/et2-instrumenter/` for ET3 (current version).

## Files

- `main.cc/h` - JVMTI agent entry point
- `Callbacks.cc/h` - JVMTI event callbacks
- `InstrumentBytecode.cc/h` - JNIF bytecode rewriting
- `ClassTable.cc/h` - Class ID mapping
- `ObjectSize.cc/h` - Object size calculation
- `ETProxy.java/h` - Old proxy class
- [CMakeLists.txt](cci:7://file:///Users/luka/Desktop/Honors_Thesis/et2-java/CMakeLists.txt:0:0-0:0) - Build system

## Historical Note

Kept for reference to understand the evolution from ET1 → ET2 → ET3.
