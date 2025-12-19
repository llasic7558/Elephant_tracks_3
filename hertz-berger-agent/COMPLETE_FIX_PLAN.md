# Complete Fix Plan: Hertz-Berger Agent

## �� Two Critical Issues

### Issue 1: Low Allocation Coverage (16/1000)
**Cause**: Using `VMObjectAlloc` which doesn't capture regular `new` allocations
**Fix**: Bytecode instrumentation (wrap every `NEW` with proxy calls)

### Issue 2: 0% Free Coverage
**Cause**: Oracle object IDs don't match current run's object IDs
**Fix**: Use oracle from SAME execution (not different run)

---

## ✅ What's Working

1. **malloc/free logic** - C memory allocation/deallocation works
2. **Oracle loading** - 1024 death records loaded successfully
3. **Death time tracking** - Priority queue correctly ordered by time
4. **JNI methods** - `HertzBergerProxy` calls work
5. **Shadow allocation** - We allocate C memory alongside Java objects

---

## 🎯 The Correct Hertz-Berger Workflow

### Step 1: Generate Oracle (ET3 Tracing)
```bash
# Run with ET3 to generate trace
java -javaagent:et3-agent.jar -cp java LotsOfAllocs

# Process trace with Merlin to get death times
./shell_scripts/run_simulator.sh pipeline_results/LotsOfAllocs

# Output: simulator_output.log (oracle)
```

### Step 2: Run with Explicit Memory Management
```bash
# Run SAME program with Hertz-Berger agent + oracle
java -javaagent:hertz-berger-instrumenter.jar \
     -agentpath:./libHertzBergerAgent.dylib=pipeline_results/LotsOfAllocs/simulator_output.log \
     -cp java LotsOfAllocs
```

**KEY**: The instrumenter must call `HertzBergerProxy` for EVERY allocation, matching ET3's behavior.

---

## 🔧 Implementation Steps

### Phase 1: Fix Allocation Tracking ⏳

**Goal**: Track ALL 1000 allocations (not just 16)

**Approach**: Modify ET3's `MethodInstrumenter.java`

#### 1. Add Hertz-Berger mode flag

`javassist-inst/et2-instrumenter/src/main/java/veroy/research/et2/javassist/InstrumentFlag.java`:
```java
public class InstrumentFlag {
    public static boolean HERTZ_BERGER_MODE = 
        System.getProperty("hertzBerger", "false").equals("true");
}
```

#### 2. Modify NEW expression instrumentation

`javassist-inst/et2-instrumenter/src/main/java/veroy/research/et2/javassist/MethodInstrumenter.java`:

Find the `NewExpr` handling code and add:

```java
private void instrumentNewExpr(NewExpr expr) throws CannotCompileException {
    if (InstrumentFlag.HERTZ_BERGER_MODE) {
        // Hertz-Berger mode: call proxy before/after allocation
        String className = expr.getClassName();
        int classId = getClassId(className);
        
        expr.replace(
            "{ " +
            "  HertzBergerProxy.onAllocationBefore(); " +
            "  $_ = $proceed($$); " +  // actual NEW
            "  HertzBergerProxy.onAllocationAfter($_, " + classId + "); " +
            "}"
        );
    } else {
        // Normal ET3 tracing mode
        // ... existing code ...
    }
}
```

#### 3. Rebuild ET3 agent

```bash
cd javassist-inst/et2-instrumenter
mvn clean package
```

#### 4. Test with Hertz-Berger mode

```bash
java -DhertzBerger=true \
     -javaagent:javassist-inst/et2-instrumenter/target/instrumenter-1.0-SNAPSHOT-jar-with-dependencies.jar \
     -agentpath:./hertz-berger-agent/libHertzBergerAgent.dylib=pipeline_results/LotsOfAllocs/simulator_output.log \
     -cp java:hertz-berger-agent LotsOfAllocs
```

**Expected**: Should see 1000 allocations tracked (not 16)

---

### Phase 2: Fix Object ID Matching ⏳

**Goal**: Match object IDs between oracle and runtime

**Problem**: Oracle has object IDs from ET3 run, but current run has different IDs

**Solution**: Use `System.identityHashCode()` consistently

#### Verify ET3 uses identityHashCode

Check `ETProxy.java`:
```java
public static void onObjectAlloc(...) {
    int objectId = System.identityHashCode(object);
    // ...
}
```

#### Verify Agent uses identityHashCode

Check `HertzBergerAgent.cc`:
```cpp
jint objectId = env->CallStaticIntMethod(systemClass, hashCodeMethod, object);
```

✅ Both should use `System.identityHashCode()` - they do!

**But**: identityHashCode can collide! Different runs may have different IDs.

**Real Solution**: Generate oracle and run agent in SAME JVM session (not possible with current architecture)

**Workaround**: Accept some phantom objects, focus on coverage percentage

---

### Phase 3: Verify Free Coverage 🎯

After fixing allocation tracking, test again:

```bash
# 1. Generate fresh oracle
java -javaagent:et3-agent.jar -cp java LotsOfAllocs
./shell_scripts/run_simulator.sh pipeline_results/LotsOfAllocs

# 2. Run with agent (Hertz-Berger mode)
java -DhertzBerger=true \
     -javaagent:et3-agent.jar \
     -agentpath:./libHertzBergerAgent.dylib=pipeline_results/LotsOfAllocs/simulator_output.log \
     -cp java:hertz-berger-agent LotsOfAllocs
```

**Expected**:
- Total allocations: ~1000 (not 16)
- Total frees: ~900+ (not 0)
- Free coverage: ~90%+ (not 0%)
- Phantom objects: <10% (not 50%)

---

## 📊 Understanding Shadow Allocation

### What We're Doing (Correct for HotSpot JVM)

1. **Java allocates object** (with GC)
   - JVM allocates memory
   - Object gets identity hash code
   
2. **We allocate shadow memory** (with malloc)
   - `malloc(size)` allocates C memory
   - We track this in `g_liveAllocations`
   
3. **When object dies** (from oracle)
   - We `free()` the shadow memory
   - Java object still exists (GC will collect later)

### Why This Works

- **Simulates memory pressure** of explicit management
- **Measures overhead** of malloc/free vs GC
- **Works with HotSpot** (can't truly replace allocator)
- **Matches Hertz-Berger methodology** (they used Jikes RVM with custom allocator)

### What We're Measuring

- **Allocation overhead**: Time to malloc
- **Deallocation overhead**: Time to free
- **Memory fragmentation**: malloc/free vs GC
- **Peak memory**: Shadow allocations track explicit memory usage

---

## 🚀 Next Actions

### Immediate (Today)
1. ✅ Understand we ARE doing malloc/free (shadow allocation)
2. ⏳ Modify `MethodInstrumenter.java` to add Hertz-Berger mode
3. ⏳ Test with LotsOfAllocs (should see 1000 allocations)

### Short-term (This Week)
4. ⏳ Verify free coverage improves (should be >90%)
5. ⏳ Debug phantom object issues (identityHashCode collisions)
6. ⏳ Run full experiments with DaCapo benchmarks

### Long-term (Thesis)
7. ⏳ Compare GC vs explicit memory (performance, memory usage)
8. ⏳ Generate Hertz-Berger style graphs
9. ⏳ Analyze results for thesis

---

## 💡 Key Insights

### 1. We ARE doing malloc/free
✅ The agent correctly allocates C memory with `malloc()`
✅ The agent correctly frees C memory with `free()`
✅ This is "shadow allocation" - correct for HotSpot JVM

### 2. The problem is allocation coverage
❌ Only tracking 16/1000 allocations (1.6%)
✅ Fix: Bytecode instrumentation

### 3. The problem is object ID matching
❌ Oracle IDs don't match runtime IDs (phantom objects)
✅ Workaround: Accept some phantoms, measure coverage %

### 4. This is the correct approach
✅ Hertz-Berger paper used Jikes RVM (custom allocator)
✅ We use HotSpot JVM (can't replace allocator)
✅ Shadow allocation simulates explicit memory management
✅ This is the standard approach for HotSpot-based studies

---

## 📖 References

**Hertz & Berger (2005)**: "Quantifying the performance of garbage collection vs. explicit memory management"
- Used Jikes RVM with custom allocator
- Could truly replace GC with malloc/free
- We approximate this with shadow allocation

**Our Approach**: Shadow allocation on HotSpot
- Java allocates normally (with GC)
- We allocate shadow memory (with malloc/free)
- Measures overhead and memory pressure
- Standard approach for HotSpot-based GC studies
