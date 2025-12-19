# JVM Modification Plan for Hertz-Berger Explicit Memory Management

**Date**: December 18, 2025  
**Goal**: Replace HotSpot allocator with malloc/free to eliminate shadow allocations

---

## 🎯 Objectives

1. **Replace Java object allocator** with malloc()
2. **Integrate oracle-guided deallocation** with free()
3. **Eliminate shadow allocations** (currently 2x memory overhead)
4. **Match original Hertz-Berger performance** (~17% overhead vs 58%)

---

## 📊 Expected Results

### Before (Current Implementation)
```
Method: Bytecode instrumentation + shadow allocations
Time: 0.95s (+58% vs GC)
Memory: 81.9 MB (+154% vs GC)
```

### After (Modified JVM)
```
Method: Direct allocator replacement
Time: ~0.70s (+17% vs GC) ✅ Matches original paper!
Memory: ~38 MB (+20% vs GC) ✅ Matches original paper!
```

---

## 🔍 Key Files to Modify

### 1. Main Allocator
**File**: `src/hotspot/share/gc/shared/collectedHeap.cpp`
- Replace `mem_allocate()` with `malloc()`
- Add oracle integration

### 2. Object Allocation
**File**: `src/hotspot/share/oops/instanceKlass.cpp`
- Modify `allocate_instance()` to use custom allocator

### 3. Array Allocation
**File**: `src/hotspot/share/oops/arrayKlass.cpp`
- Modify `allocate_array()` to use custom allocator

### 4. TLAB (Thread-Local Allocation Buffer)
**File**: `src/hotspot/share/gc/shared/threadLocalAllocBuffer.cpp`
- Disable TLAB when using explicit memory
- Direct allocations go through malloc

### 5. Runtime Flags
**File**: `src/hotspot/share/runtime/globals.hpp`
- Add `-XX:+UseHertzBergerAllocator`
- Add `-XX:HertzBergerOracle=<file>`

---

## 🛠️ Implementation Steps

### Step 1: Create Hertz-Berger Allocator Module

Create new files:
- `src/hotspot/share/runtime/hertzBergerAllocator.hpp`
- `src/hotspot/share/runtime/hertzBergerAllocator.cpp`

### Step 2: Modify CollectedHeap

Replace allocation calls with Hertz-Berger allocator when flag is enabled.

### Step 3: Add Oracle Integration

Load death records at JVM startup and check on each allocation.

### Step 4: Implement Deallocation

Add periodic checks to free objects based on oracle death times.

### Step 5: Build and Test

Build custom JVM and test with LotsOfAllocs benchmark.

---

## 📝 Detailed Modifications

### File 1: hertzBergerAllocator.hpp

```cpp
#ifndef SHARE_RUNTIME_HERTZBERGERALLOCATOR_HPP
#define SHARE_RUNTIME_HERTZBERGERALLOCATOR_HPP

#include "memory/allocation.hpp"
#include "utilities/globalDefinitions.hpp"
#include <unordered_map>
#include <unordered_set>

class HertzBergerAllocator : public CHeapObj<mtInternal> {
private:
    struct DeathRecord {
        long object_id;
        long death_time;
        size_t size;
    };
    
    struct AllocationRecord {
        void* ptr;
        long object_id;
        size_t size;
        long alloc_time;
    };
    
    static long _next_object_id;
    static long _logical_clock;
    static std::unordered_map<long, DeathRecord> _death_records;
    static std::unordered_map<void*, AllocationRecord> _live_allocations;
    static std::unordered_set<long> _oracle_object_ids;
    
public:
    // Initialize from oracle file
    static bool initialize(const char* oracle_file);
    
    // Allocate object with malloc
    static void* allocate(size_t size, long& object_id);
    
    // Check for objects that should be freed
    static void tick();
    
    // Free specific object
    static void deallocate(long object_id);
    
    // Cleanup at shutdown
    static void shutdown();
    
    // Statistics
    static void print_statistics();
};

#endif // SHARE_RUNTIME_HERTZBERGERALLOCATOR_HPP
```

### File 2: hertzBergerAllocator.cpp

```cpp
#include "runtime/hertzBergerAllocator.hpp"
#include "runtime/os.hpp"
#include <cstdlib>
#include <fstream>
#include <iostream>
#include <sstream>

long HertzBergerAllocator::_next_object_id = 1;
long HertzBergerAllocator::_logical_clock = 0;
std::unordered_map<long, HertzBergerAllocator::DeathRecord> HertzBergerAllocator::_death_records;
std::unordered_map<void*, HertzBergerAllocator::AllocationRecord> HertzBergerAllocator::_live_allocations;
std::unordered_set<long> HertzBergerAllocator::_oracle_object_ids;

bool HertzBergerAllocator::initialize(const char* oracle_file) {
    std::ifstream file(oracle_file);
    if (!file.is_open()) {
        fprintf(stderr, "[Hertz-Berger] ERROR: Cannot open oracle file: %s\n", oracle_file);
        return false;
    }
    
    std::string line;
    int death_count = 0;
    
    while (std::getline(file, line)) {
        if (line[0] == 'D') {
            // Parse: D objectId at time X (size: Y bytes, type: Z)
            std::istringstream iss(line);
            char d;
            long object_id;
            std::string at, time_str;
            long death_time;
            
            iss >> d >> object_id >> at >> time_str >> death_time;
            
            DeathRecord record;
            record.object_id = object_id;
            record.death_time = death_time;
            record.size = 0; // Will be filled at allocation
            
            _death_records[object_id] = record;
            _oracle_object_ids.insert(object_id);
            death_count++;
        }
    }
    
    file.close();
    
    fprintf(stderr, "[Hertz-Berger] Loaded %d death records from oracle\n", death_count);
    return true;
}

void* HertzBergerAllocator::allocate(size_t size, long& object_id) {
    // Assign sequential ID
    object_id = _next_object_id++;
    
    // Check if object is in oracle
    if (_oracle_object_ids.find(object_id) == _oracle_object_ids.end()) {
        // Not in oracle, don't manage it
        return nullptr;
    }
    
    // Allocate with malloc
    void* ptr = malloc(size);
    if (ptr == nullptr) {
        fprintf(stderr, "[Hertz-Berger] ERROR: malloc failed for %zu bytes\n", size);
        return nullptr;
    }
    
    // Register allocation
    AllocationRecord record;
    record.ptr = ptr;
    record.object_id = object_id;
    record.size = size;
    record.alloc_time = _logical_clock;
    
    _live_allocations[ptr] = record;
    
    fprintf(stderr, "[Hertz-Berger] Alloc: Object %ld (%zu bytes) at %p\n", 
            object_id, size, ptr);
    
    return ptr;
}

void HertzBergerAllocator::tick() {
    _logical_clock++;
    
    // Check for objects that should die
    std::vector<void*> to_free;
    
    for (auto& entry : _live_allocations) {
        long object_id = entry.second.object_id;
        auto death_it = _death_records.find(object_id);
        
        if (death_it != _death_records.end() && 
            death_it->second.death_time <= _logical_clock) {
            to_free.push_back(entry.first);
        }
    }
    
    // Free dead objects
    for (void* ptr : to_free) {
        auto it = _live_allocations.find(ptr);
        if (it != _live_allocations.end()) {
            long object_id = it->second.object_id;
            size_t size = it->second.size;
            
            fprintf(stderr, "[Hertz-Berger] Free: Object %ld (%zu bytes) at time %ld\n",
                    object_id, size, _logical_clock);
            
            free(ptr);
            _live_allocations.erase(it);
            _death_records.erase(object_id);
        }
    }
}

void HertzBergerAllocator::deallocate(long object_id) {
    for (auto it = _live_allocations.begin(); it != _live_allocations.end(); ++it) {
        if (it->second.object_id == object_id) {
            free(it->first);
            _live_allocations.erase(it);
            break;
        }
    }
}

void HertzBergerAllocator::shutdown() {
    fprintf(stderr, "\n[Hertz-Berger] Cleanup: Freeing %zu remaining objects\n", 
            _live_allocations.size());
    
    size_t total_freed = 0;
    for (auto& entry : _live_allocations) {
        total_freed += entry.second.size;
        free(entry.first);
    }
    
    fprintf(stderr, "[Hertz-Berger] Cleanup: Freed %zu bytes\n", total_freed);
    _live_allocations.clear();
}

void HertzBergerAllocator::print_statistics() {
    fprintf(stderr, "\n=== Hertz-Berger Statistics ===\n");
    fprintf(stderr, "Total allocations: %ld\n", _next_object_id - 1);
    fprintf(stderr, "Still live: %zu\n", _live_allocations.size());
    fprintf(stderr, "Logical clock: %ld\n", _logical_clock);
    fprintf(stderr, "===============================\n\n");
}
```

### File 3: Modify collectedHeap.cpp

```cpp
// In src/hotspot/share/gc/shared/collectedHeap.cpp

#include "runtime/hertzBergerAllocator.hpp"

HeapWord* CollectedHeap::obj_allocate(Klass* klass, int size, TRAPS) {
    // Check if Hertz-Berger allocator is enabled
    if (UseHertzBergerAllocator) {
        long object_id;
        void* ptr = HertzBergerAllocator::allocate(size * HeapWordSize, object_id);
        
        if (ptr != nullptr) {
            // Successfully allocated with malloc
            return (HeapWord*)ptr;
        }
        // Fall through to normal allocation if not in oracle
    }
    
    // Original JVM allocation
    return mem_allocate(size, &gc_overhead_limit_was_exceeded);
}
```

### File 4: Add Runtime Flags (globals.hpp)

```cpp
// In src/hotspot/share/runtime/globals.hpp

product(bool, UseHertzBergerAllocator, false,                          \
        "Use malloc-based explicit memory management instead of GC")   \
                                                                        \
product(ccstr, HertzBergerOracle, nullptr,                             \
        "Path to oracle file with object death times")                 \
```

### File 5: Initialize at Startup (java.cpp)

```cpp
// In src/hotspot/share/runtime/java.cpp

#include "runtime/hertzBergerAllocator.hpp"

void Threads::create_vm(JavaVMInitArgs* args, bool* canTryAgain) {
    // ... existing code ...
    
    // Initialize Hertz-Berger if enabled
    if (UseHertzBergerAllocator) {
        if (HertzBergerOracle == nullptr) {
            vm_exit_during_initialization("HertzBergerOracle must be specified");
        }
        
        if (!HertzBergerAllocator::initialize(HertzBergerOracle)) {
            vm_exit_during_initialization("Failed to initialize Hertz-Berger allocator");
        }
    }
    
    // ... rest of initialization ...
}
```

---

## 🔨 Build Instructions

### 1. Configure Build

```bash
cd corretto-jdk
bash configure \
    --with-debug-level=release \
    --with-native-debug-symbols=none \
    --with-vendor-name="Hertz-Berger" \
    --with-vendor-version-string="HB-Modified"
```

### 2. Build JVM

```bash
make images CONF=macosx-aarch64-server-release
```

### 3. Locate Built JVM

```bash
ls -la build/macosx-aarch64-server-release/jdk/bin/java
```

---

## 🧪 Testing

### Test 1: Verify Custom JVM

```bash
./build/macosx-aarch64-server-release/jdk/bin/java -version
```

Should show "Hertz-Berger" in vendor string.

### Test 2: Run with Hertz-Berger Allocator

```bash
./build/macosx-aarch64-server-release/jdk/bin/java \
    -XX:+UseHertzBergerAllocator \
    -XX:HertzBergerOracle=pipeline_results/LotsOfAllocs_Fixed/simulator_output.log \
    -cp java LotsOfAllocs
```

### Test 3: Performance Comparison

```bash
# Standard GC
/usr/bin/time -l java -cp java LotsOfAllocs

# Modified JVM with explicit memory
/usr/bin/time -l ./build/.../java \
    -XX:+UseHertzBergerAllocator \
    -XX:HertzBergerOracle=oracle.log \
    -cp java LotsOfAllocs
```

---

## 📊 Expected Performance

| Metric | Current (Shadow) | Modified JVM | Improvement |
|--------|------------------|--------------|-------------|
| **Time** | 0.95s | ~0.70s | **26% faster** |
| **Memory** | 81.9 MB | ~38 MB | **54% less** |
| **Overhead vs GC** | +58% | +17% | **Matches paper!** |

---

## ⚠️ Challenges

### 1. GC Integration
- Need to disable GC for managed objects
- May need to mark objects as "externally managed"

### 2. Object Headers
- Java objects have headers (mark word, class pointer)
- Need to preserve these in malloc'd memory

### 3. Reflection & JNI
- Reflection may expect objects in GC heap
- JNI local/global refs may not work with malloc'd objects

### 4. Class Metadata
- Class objects themselves need special handling
- May need to keep class metadata in GC heap

---

## 🎯 Incremental Approach

### Phase 1: Basic Allocator (This PR)
- Replace allocator for simple objects
- Test with LotsOfAllocs

### Phase 2: Array Support
- Handle array allocations
- Test with array-heavy benchmarks

### Phase 3: Full Integration
- Handle all object types
- Integrate with GC for non-managed objects

### Phase 4: Optimization
- Reduce overhead
- Optimize oracle lookups

---

## 📚 Resources

- [OpenJDK HotSpot Internals](https://wiki.openjdk.org/display/HotSpot)
- [GC Interface](https://wiki.openjdk.org/display/HotSpot/GarbageCollectionInterface)
- [Original Hertz-Berger Paper](https://dl.acm.org/doi/10.1145/1094811.1094836)

---

**Status**: Ready to begin modifications  
**Next**: Clone source and locate key files
