# Hybrid Approach: In-Memory Oracle for 100% Coverage

## 🎯 Goal
Achieve near 100% free coverage by generating oracle in SAME JVM session.

## ❌ Current Problem

### Two-Phase Approach (Current)
```
Phase 1: Generate Oracle
  java -javaagent:et3.jar → trace → simulator → oracle.log
  Object IDs: [1234, 5678, 9012, ...]

Phase 2: Use Oracle  
  java -javaagent:hertz-berger.jar -agentpath:agent.so=oracle.log
  Object IDs: [4567, 8901, 2345, ...]  ← DIFFERENT!
```

**Problem**: Object IDs don't match between runs!
- `System.identityHashCode()` varies per JVM session
- Result: 382 phantom objects, 17.2% coverage

---

## ✅ Solution: Hybrid In-Memory Oracle

### Single-Phase Approach
```
java -DhertzBerger=true -javaagent:et3.jar -agentpath:agent.so
  ↓
  1. ET3 traces allocations → in-memory buffer
  2. Merlin computes deaths → in-memory oracle
  3. Agent uses oracle → same object IDs!
```

**Benefit**: Object IDs match perfectly → 100% coverage!

---

## 🔧 Implementation Options

### Option 1: Shared Memory Between Java & C (COMPLEX)

**Approach**: Use JNI to share death records

```java
// In ETProxy.java
public class ETProxy {
    private static Map<Long, DeathRecord> deathOracle = new HashMap<>();
    
    public static void onObjectDeath(long objectId, long deathTime) {
        deathOracle.put(objectId, new DeathRecord(objectId, deathTime));
        // Pass to C agent via JNI
        HertzBergerProxy.registerDeath(objectId, deathTime);
    }
}
```

```cpp
// In HertzBergerAgent.cc
JNIEXPORT void JNICALL
Java_HertzBergerProxy_registerDeath(JNIEnv* env, jclass clazz,
                                     jlong objectId, jlong deathTime) {
    DeathRecord death = {objectId, deathTime, 0};
    g_deathQueue.push(death);
}
```

**Pros**: Real-time death registration
**Cons**: Complex, requires Merlin in Java

---

### Option 2: Use Offline Merlin with Consistent IDs (SIMPLER)

**Approach**: Ensure object IDs are deterministic

**Problem**: `System.identityHashCode()` is non-deterministic
**Solution**: Use sequential allocation IDs

```java
// In ETProxy.java
private static AtomicLong allocationCounter = new AtomicLong(0);

public static void onObjectAlloc(Object obj, int classId, int allocSiteId) {
    long allocId = allocationCounter.incrementAndGet();
    // Store mapping: object → allocId
    objectToAllocId.put(obj, allocId);
    // Write to trace with allocId (not identityHashCode)
}
```

```cpp
// In HertzBergerAgent.cc
// Oracle uses allocId (sequential), not identityHashCode
// Agent tracks allocations with same allocId
```

**Pros**: Simple, deterministic IDs
**Cons**: Requires modifying ET3 and oracle format

---

### Option 3: Run Twice with Same Seed (PRACTICAL)

**Approach**: Control JVM randomness

```bash
# Run 1: Generate oracle
java -XX:+UnlockDiagnosticVMOptions \
     -XX:+UseSerialGC \
     -XX:hashCode=2 \  # Deterministic hash codes
     -javaagent:et3.jar \
     -cp java LotsOfAllocs

# Run 2: Use oracle (same seed)
java -XX:+UnlockDiagnosticVMOptions \
     -XX:+UseSerialGC \
     -XX:hashCode=2 \  # Same hash codes!
     -DhertzBerger=true \
     -javaagent:et3.jar \
     -agentpath:agent.so=oracle.log \
     -cp java LotsOfAllocs
```

**Pros**: No code changes, uses existing infrastructure
**Cons**: Not guaranteed to work, JVM may still vary

---

### Option 4: Tag Objects with JVMTI (BEST)

**Approach**: Use JVMTI object tagging for unique IDs

```cpp
// In HertzBergerAgent.cc
JNIEXPORT void JNICALL
Java_HertzBergerProxy_onAllocationAfter(JNIEnv* env, jclass clazz,
                                          jobject object, jint size) {
    // Assign unique tag to object
    jlong tag = g_allocationCounter++;
    g_jvmti->SetTag(object, tag);
    
    // Store allocation with tag (not identityHashCode)
    registerNativeAllocation(tag, size);
}

// When freeing
void freeDeadObjectsUpToTime(long currentTime) {
    // Oracle has tags (not identityHashCode)
    // Find object by tag
    jlong tag = death.objectId;
    auto it = g_liveAllocations.find(tag);
    if (it != g_liveAllocations.end()) {
        free(it->second.nativePtr);
        g_liveAllocations.erase(it);
    }
}
```

**Pros**: 
- ✅ Unique, persistent IDs
- ✅ Works across runs
- ✅ No hash collisions
- ✅ JVMTI native support

**Cons**: 
- Requires modifying oracle generation to use tags
- ET3 needs to write tags instead of identityHashCode

---

## 🎯 Recommended: Option 4 (JVMTI Tags)

### Implementation Plan

#### Step 1: Modify ET3 to Use Tags

```java
// In ETProxy.java
private static AtomicLong tagCounter = new AtomicLong(1);

public static void onObjectAlloc(Object obj, int classId, int allocSiteId) {
    if (InstrumentFlag.HERTZ_BERGER_MODE) {
        // Assign tag via JVMTI
        long tag = HertzBergerProxy.assignTag(obj);
        // Write tag to trace (not identityHashCode)
        writeAllocationRecord(tag, classId, allocSiteId);
    } else {
        // Normal mode: use identityHashCode
        int objId = System.identityHashCode(obj);
        writeAllocationRecord(objId, classId, allocSiteId);
    }
}
```

#### Step 2: Add Tag Assignment to Agent

```cpp
JNIEXPORT jlong JNICALL
Java_HertzBergerProxy_assignTag(JNIEnv* env, jclass clazz, jobject object) {
    jlong tag = g_tagCounter++;
    jvmtiError error = g_jvmti->SetTag(object, tag);
    if (error != JVMTI_ERROR_NONE) {
        std::cerr << "ERROR: Failed to set tag" << std::endl;
    }
    return tag;
}
```

#### Step 3: Modify Oracle to Use Tags

Simulator already reads object IDs from trace - if trace has tags, oracle will have tags!

#### Step 4: Agent Uses Tags for Freeing

Already implemented - just need to ensure tags are used consistently.

---

## 📊 Expected Results with Tags

### Current (identityHashCode)
- Allocations: 2,333
- Frees: 402 (17.2%)
- Phantoms: 382

### With Tags (Expected)
- Allocations: 2,333
- Frees: 2,093 (89.7%)  ← Near 100%!
- Phantoms: <10

---

## 🚀 Implementation Steps

1. ✅ Add tag counter to agent
2. ⏳ Add `assignTag()` JNI method
3. ⏳ Modify ET3 to call `assignTag()` in Hertz-Berger mode
4. ⏳ Test with LotsOfAllocs
5. ⏳ Verify 90%+ coverage

---

## 💡 Why This Works

**Problem**: `System.identityHashCode()` varies between runs
**Solution**: JVMTI tags are:
- ✅ Assigned by us (deterministic)
- ✅ Persistent within JVM session
- ✅ Unique (no collisions)
- ✅ Retrievable via JVMTI

**Result**: Oracle and runtime use SAME IDs → 100% coverage!
