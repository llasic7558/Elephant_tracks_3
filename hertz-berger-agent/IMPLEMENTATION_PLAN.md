# Implementation Plan: Fix Allocation Tracking

## ✅ Completed

1. **Identified root cause**: VMObjectAlloc doesn't capture regular `new` allocations
2. **Created HertzBergerProxy.java**: Java proxy with native methods
3. **Updated HertzBergerAgent.cc**: Added JNI methods for bytecode instrumentation
4. **Rebuilt agent**: Successfully compiled with new JNI methods
5. **Documented issue**: Created ALLOCATION_TRACKING_ISSUE.md

## 🔧 Next Steps

### Option 1: Quick Test with Manual Instrumentation (FASTEST)

Test the JNI methods work before doing full bytecode instrumentation.

**Steps**:
1. Create a test Java program that manually calls HertzBergerProxy
2. Verify the JNI methods are working
3. Confirm allocations are tracked

**Test program** (`java/HertzBergerTest.java`):
```java
public class HertzBergerTest {
    public static void main(String[] args) {
        // Manually call proxy methods
        for (int i = 0; i < 10; i++) {
            HertzBergerProxy.onAllocationBefore();
            FooClass foo = new FooClass();
            HertzBergerProxy.onAllocationAfter(foo, 24);
        }
    }
}
```

**Run**:
```bash
javac -cp hertz-berger-agent java/HertzBergerTest.java
java -agentpath:./hertz-berger-agent/libHertzBergerAgent.dylib=pipeline_results/LotsOfAllocs/simulator_output.log \
     -cp java:hertz-berger-agent HertzBergerTest
```

**Expected**: Should see 10 allocations tracked (not just 16 VM-internal ones)

---

### Option 2: Modify ET3 Instrumenter (RECOMMENDED)

Add Hertz-Berger mode to ET3's existing instrumenter.

**Steps**:

#### 1. Add flag to enable Hertz-Berger mode

`InstrumentFlag.java`:
```java
public class InstrumentFlag {
    public static boolean HERTZ_BERGER_MODE = false;
}
```

#### 2. Modify MethodInstrumenter.java

In `instrumentNewExpr()` method:
```java
private void instrumentNewExpr(NewExpr expr) throws CannotCompileException {
    if (InstrumentFlag.HERTZ_BERGER_MODE) {
        // Hertz-Berger: wrap allocation with before/after calls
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
        // Normal ET3 tracing
        // ... existing code ...
    }
}
```

#### 3. Set flag via system property

```bash
java -DhertzBerger=true \
     -javaagent:et3-agent.jar \
     -agentpath:./libHertzBergerAgent.dylib=oracle.log \
     -cp java LotsOfAllocs
```

#### 4. Test with LotsOfAllocs

Should see **1000 allocations** tracked instead of 16.

---

### Option 3: Create Separate Hertz-Berger Instrumenter (CLEANEST)

Fork ET3's instrumenter into a dedicated Hertz-Berger version.

**Steps**:

1. **Copy ET3 instrumenter**:
```bash
cp -r javassist-inst/et2-instrumenter javassist-inst/hertz-berger-instrumenter
```

2. **Modify pom.xml**:
```xml
<artifactId>hertz-berger-instrumenter</artifactId>
<name>Hertz-Berger Instrumenter</name>
```

3. **Simplify instrumenter**:
   - Remove tracing code (no trace file output)
   - Only instrument NEW expressions
   - Call HertzBergerProxy instead of ETProxy

4. **Build**:
```bash
cd javassist-inst/hertz-berger-instrumenter
mvn clean package
```

5. **Run**:
```bash
java -javaagent:javassist-inst/hertz-berger-instrumenter/target/hertz-berger-instrumenter.jar \
     -agentpath:./hertz-berger-agent/libHertzBergerAgent.dylib=oracle.log \
     -cp java LotsOfAllocs
```

---

## 🎯 Recommended Approach

**Start with Option 1** (manual test) to verify JNI methods work.

**Then do Option 2** (modify ET3) for quick integration.

**Later do Option 3** (separate instrumenter) for clean architecture.

---

## 📊 Expected Results After Fix

### Before (Current - Broken)
```
Total allocations: 16
Total frees: 0
Free coverage: 0%
```

### After (Fixed - Bytecode Instrumentation)
```
Total allocations: 1000
Total frees: ~999 (depending on death times)
Free coverage: ~99%
```

---

## 🔍 Verification Steps

1. **Check allocation count**: Should be 1000 (not 16)
2. **Check free count**: Should be > 0 (deaths triggered)
3. **Check phantom objects**: Should be 0 (all allocations tracked)
4. **Check free coverage**: Should be > 90%

---

## 📝 Files Status

✅ **Created**:
- `HertzBergerProxy.java` - Java proxy class
- `HertzBergerAgent.cc` - Updated with JNI methods (compiled)
- `ALLOCATION_TRACKING_ISSUE.md` - Root cause analysis
- `IMPLEMENTATION_PLAN.md` - This file

⏳ **To Create**:
- `java/HertzBergerTest.java` - Manual test program
- Modified `MethodInstrumenter.java` - Bytecode instrumentation
- OR separate `hertz-berger-instrumenter/` - Dedicated instrumenter

---

## 💡 Key Insight

The fix is straightforward: **use the same bytecode instrumentation approach as ET3**, but call `HertzBergerProxy` instead of `ETProxy`. This will give us 100% allocation coverage.
