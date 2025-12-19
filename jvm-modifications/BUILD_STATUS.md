# JVM Modification Build Status

**Date**: December 18, 2025  
**Status**: ✅ Code modifications complete, ready to build

---

## ✅ Modifications Complete

### Files Modified

1. **`src/hotspot/share/runtime/hertzBergerAllocator.hpp`** ✅
   - Custom allocator header file
   - Defines HertzBergerAllocator class

2. **`src/hotspot/share/runtime/hertzBergerAllocator.cpp`** ✅
   - Custom allocator implementation
   - malloc/free based allocation
   - Oracle loading and death time checking

3. **`src/hotspot/share/gc/shared/memAllocator.cpp`** ✅
   - Modified `oop MemAllocator::allocate()` at line 350
   - Added Hertz-Berger hook before normal GC allocation
   - Falls back to GC if object not in oracle

4. **`src/hotspot/share/runtime/globals.hpp`** ✅
   - Added `-XX:+UseHertzBergerAllocator` flag
   - Added `-XX:HertzBergerOracle=<file>` flag

5. **`src/hotspot/share/runtime/init.cpp`** ✅
   - Added initialization in `init_globals()`
   - Loads oracle at JVM startup

6. **`src/hotspot/share/runtime/java.cpp`** ✅
   - Added shutdown in `before_exit()`
   - Frees remaining memory at JVM exit

---

## 🔨 Build Instructions

### Step 1: Configure Build

```bash
cd jvm-modifications/corretto-jdk

# Fast debug build (recommended for testing)
bash configure \
    --with-debug-level=fastdebug \
    --with-native-debug-symbols=internal \
    --disable-warnings-as-errors

# OR release build (optimized, slower to compile)
bash configure \
    --with-debug-level=release \
    --with-native-debug-symbols=none \
    --disable-warnings-as-errors
```

**Expected time**: 2-5 minutes

### Step 2: Build JVM

```bash
# Build just HotSpot (faster)
make hotspot

# OR build full JDK (slower but complete)
make images
```

**Expected time**: 
- HotSpot only: 30-60 minutes
- Full JDK: 60-120 minutes

### Step 3: Locate Built JVM

```bash
# Find the java binary
find build -name "java" -type f | grep bin/java

# Typical location:
# build/macosx-aarch64-server-fastdebug/jdk/bin/java
# OR
# build/macosx-x86_64-server-fastdebug/jdk/bin/java
```

---

## 🧪 Testing

### Test 1: Verify Custom JVM

```bash
./build/*/jdk/bin/java -version
```

Should show Java version information.

### Test 2: Check Hertz-Berger Flags

```bash
./build/*/jdk/bin/java -XX:+PrintFlagsFinal | grep HertzBerger
```

Should show:
```
bool UseHertzBergerAllocator = false
ccstr HertzBergerOracle = nullptr
```

### Test 3: Run LotsOfAllocs with Explicit Memory

```bash
cd /Users/luka/Desktop/Honors_Thesis/et2-java

# First, generate trace and oracle (if not already done)
./run_pipeline.sh LotsOfAllocs

# Then run with custom JVM
./jvm-modifications/corretto-jdk/build/*/jdk/bin/java \
    -XX:+UseHertzBergerAllocator \
    -XX:HertzBergerOracle=pipeline_results/LotsOfAllocs_Fixed/simulator_output.log \
    -cp java LotsOfAllocs
```

### Test 4: Performance Comparison

```bash
# Standard GC
/usr/bin/time -l java -cp java LotsOfAllocs

# Modified JVM with explicit memory
/usr/bin/time -l ./jvm-modifications/corretto-jdk/build/*/jdk/bin/java \
    -XX:+UseHertzBergerAllocator \
    -XX:HertzBergerOracle=pipeline_results/LotsOfAllocs_Fixed/simulator_output.log \
    -cp java LotsOfAllocs
```

---

## 📊 Expected Results

### Before (Shadow Allocations)
```
Method: Bytecode instrumentation + JVMTI
Time: 0.95s (+58% vs GC)
Memory: 81.9 MB (+154% vs GC)
```

### After (Modified JVM)
```
Method: Direct allocator replacement
Time: ~0.70s (+17% vs GC) ✅ Should match original paper!
Memory: ~38 MB (+20% vs GC) ✅ Should match original paper!
```

---

## ⚠️ Potential Issues

### Issue 1: Build Failures

**Symptom**: Compilation errors in hertzBergerAllocator.cpp

**Solution**: 
- Check C++ syntax
- Verify all includes are correct
- May need to adjust for HotSpot conventions

### Issue 2: Linker Errors

**Symptom**: Undefined symbols during linking

**Solution**:
- Ensure hertzBergerAllocator.cpp is in build system
- May need to add to makefiles

### Issue 3: Runtime Crashes

**Symptom**: JVM crashes when UseHertzBergerAllocator=true

**Possible causes**:
- Object headers not properly initialized
- GC trying to manage malloc'd objects
- Pointer alignment issues

**Debug**:
```bash
# Run with debug JVM
./build/*/jdk/bin/java -XX:+UseHertzBergerAllocator \
    -XX:HertzBergerOracle=oracle.log \
    -Xlog:gc*=debug \
    -cp java LotsOfAllocs
```

### Issue 4: Objects Not Freed

**Symptom**: Memory not being freed even though in oracle

**Debug**:
- Check if object IDs match between trace and execution
- Verify logical clock is ticking
- Check oracle loading

---

## 🎯 Success Criteria

✅ **Build succeeds** without errors  
✅ **JVM starts** with UseHertzBergerAllocator flag  
✅ **Oracle loads** successfully  
✅ **Objects allocated** with malloc  
✅ **Objects freed** based on oracle  
✅ **No memory leaks** (all memory freed at exit)  
✅ **Performance** matches original Hertz-Berger paper (~17% overhead)

---

## 📝 Next Steps

1. **Configure build** (run bash configure)
2. **Start compilation** (run make hotspot)
3. **Wait 30-60 minutes** ☕
4. **Test with LotsOfAllocs**
5. **Measure performance**
6. **Compare with shadow allocation approach**

---

**Status**: Ready to build!  
**Command**: `cd jvm-modifications/corretto-jdk && bash configure --with-debug-level=fastdebug --disable-warnings-as-errors`
