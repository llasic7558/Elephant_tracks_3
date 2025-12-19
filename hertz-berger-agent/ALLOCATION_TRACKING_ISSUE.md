# Critical Issue: Allocation Tracking Coverage

## 🔴 Problem

The Hertz-Berger agent only tracked **16 allocations** instead of **1,000** for LotsOfAllocs.

**Evidence**:
- Expected: 1,000 FooClass allocations
- Tracked: 16 allocations (720 bytes)
- Phantom objects: 7
- Free coverage: 0%

---

## 🔍 Root Cause

The agent uses **`JVMTI_EVENT_VM_OBJECT_ALLOC`** which only fires for:
- Objects allocated via JNI `AllocObject()`
- Objects allocated by the VM internally
- **NOT for regular `new` allocations in Java code!**

From JVMTI spec:
> "VMObjectAlloc: Sent when a method causes the virtual machine to allocate an Object visible to Java programming language code and the allocation is not detectable by other intrumentation mechanisms."

This means `new FooClass()` in Java code is **NOT captured** by this event.

---

## ✅ Solution: Two Approaches

### Approach 1: Bytecode Instrumentation (RECOMMENDED)

**How it works**:
1. Instrument bytecode to wrap every `NEW` instruction
2. Call `HertzBergerProxy.onAllocationBefore()` before allocation
3. Execute the actual `NEW` instruction
4. Call `HertzBergerProxy.onAllocationAfter(object, size)` after allocation

**Advantages**:
- ✅ Captures ALL allocations (100% coverage)
- ✅ Matches Hertz-Berger paper methodology
- ✅ Same approach as ET3 (proven to work)
- ✅ Can calculate object size accurately

**Implementation**:
- Modify ET3's `MethodInstrumenter.java` to call `HertzBergerProxy` instead of `ETProxy`
- Or create a separate instrumenter specifically for Hertz-Berger

**Files created**:
- `HertzBergerProxy.java` - Java proxy class
- `HertzBergerAgent.cc` - Updated with JNI methods

---

### Approach 2: Object Tagging (ALTERNATIVE)

**How it works**:
1. Use `JVMTI_EVENT_CLASS_PREPARE` to get notified when classes load
2. Use `SetTag()` to tag objects after they're created
3. Use `IterateOverInstancesOfClass()` to find all objects

**Advantages**:
- ✅ No bytecode instrumentation needed
- ✅ Simpler implementation

**Disadvantages**:
- ❌ Still misses allocations that happen before agent starts
- ❌ Requires iterating over heap (performance overhead)
- ❌ Doesn't match Hertz-Berger paper methodology

---

## 📊 Why VMObjectAlloc Failed

### Test: LotsOfAllocs

```java
class LotsOfAllocs {
    public static void main(String args[]) {
        for (int i = 0; i < 1000; i++) {
            FooClass foo = new FooClass();  // <-- NOT captured by VMObjectAlloc!
        }
    }
}
```

**Timeline**:
1. JVM starts
2. Agent loads (Agent_OnLoad)
3. VMInit event fires
4. `main()` starts executing
5. **1000 × `new FooClass()`** - VMObjectAlloc does NOT fire!
6. Only 16 VM-internal allocations captured

---

## 🎯 Recommended Fix: Bytecode Instrumentation

### Step 1: Create Instrumenter

Modify ET3's `MethodInstrumenter.java`:

```java
// Before NEW instruction
expr.replace(
    "{ " +
    "  HertzBergerProxy.onAllocationBefore(); " +
    "  $_ = $proceed($$); " +  // actual NEW
    "  HertzBergerProxy.onAllocationAfter($_, <size>); " +
    "}"
);
```

### Step 2: Compile HertzBergerProxy

```bash
javac hertz-berger-agent/HertzBergerProxy.java
```

### Step 3: Rebuild Agent

```bash
cd hertz-berger-agent
make clean && make
```

### Step 4: Run with Instrumentation

```bash
# Option A: Modify ET3 to call HertzBergerProxy
java -javaagent:et3-agent.jar \
     -agentpath:./libHertzBergerAgent.dylib=oracle.log \
     -cp java LotsOfAllocs

# Option B: Create separate Hertz-Berger instrumenter
java -javaagent:hertz-berger-instrumenter.jar \
     -agentpath:./libHertzBergerAgent.dylib=oracle.log \
     -cp java LotsOfAllocs
```

---

## 📖 Hertz-Berger Paper Quote

From Section 2.2 "Explicit Memory Management":

> "Before each allocation, the simulator consults the oracle to determine if any objects should be freed. When freeing an object, it saves the function parameter (the size request for malloc) and jumps to free instead, but sets the return address so that execution returns to the malloc call rather than the following instruction."

This describes **intercepting allocations at the bytecode level**, not via JVMTI events.

---

## 🔧 Implementation Status

### Current (Broken)
- ✅ Oracle loading works
- ✅ Death time tracking works
- ✅ malloc/free works
- ❌ **Allocation interception broken** (VMObjectAlloc)
- ❌ Only 1.6% coverage (16/1000)

### After Fix (Bytecode Instrumentation)
- ✅ Oracle loading works
- ✅ Death time tracking works
- ✅ malloc/free works
- ✅ **Allocation interception works** (bytecode)
- ✅ 100% coverage (1000/1000)

---

## 🚀 Next Steps

1. **Create Hertz-Berger instrumenter** (fork ET3's instrumenter)
2. **Instrument NEW bytecode** to call HertzBergerProxy
3. **Test with LotsOfAllocs** (should see 1000 allocations)
4. **Verify free coverage** (should see deaths triggered)
5. **Run full experiments** with DaCapo benchmarks

---

## 📝 Files

- `HertzBergerAgent.cc` - Updated with JNI methods
- `HertzBergerProxy.java` - Java proxy for instrumentation
- `ALLOCATION_TRACKING_ISSUE.md` - This file

---

## 💡 Key Insight

**JVMTI VMObjectAlloc is NOT for regular Java allocations!**

The Hertz-Berger paper describes bytecode-level interception, which is exactly what ET3 does for tracing. We need to use the same approach for explicit memory management.
