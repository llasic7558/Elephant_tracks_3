/**
 * HertzBergerProxy - Java proxy for Hertz-Berger JVMTI agent
 * 
 * This class provides static methods that are called from instrumented bytecode
 * to intercept object allocations. The methods are implemented as JNI calls
 * to the native JVMTI agent.
 * 
 * Usage in instrumented bytecode:
 *   HertzBergerProxy.onAllocationBefore();
 *   Object obj = new MyClass();  // actual allocation
 *   HertzBergerProxy.onAllocationAfter(obj, size);
 */
public class HertzBergerProxy {
    
    /**
     * Assigns a unique JVMTI tag to an object
     * Returns the tag value for use as object ID
     * 
     * @param object The object to tag
     * @return The assigned tag (unique ID)
     */
    public static native long assignTag(Object object);
    
    /**
     * Called BEFORE each object allocation
     * Increments logical clock and frees dead objects
     */
    public static native void onAllocationBefore();
    
    /**
     * Called AFTER each object allocation
     * Registers the allocation with native malloc
     * 
     * NOTE: Now uses JVMTI tags for deterministic object IDs
     * 
     * @param object The newly allocated object
     * @param size The size of the object in bytes
     */
    public static native void onAllocationAfter(Object object, int size);
    
    // No static initializer needed - agent is loaded via -agentpath
}
