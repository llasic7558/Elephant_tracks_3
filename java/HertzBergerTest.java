/**
 * Manual test for HertzBergerProxy JNI methods
 * This verifies the native methods work before doing full bytecode instrumentation
 */
public class HertzBergerTest {
    public static void main(String[] args) {
        System.out.println("=== HertzBerger Manual Test ===");
        System.out.println("Creating 10 FooClass objects with manual proxy calls...\n");
        
        FooClass lastFoo = null;
        for (int i = 0; i < 10; i++) {
            // Manually call proxy methods (simulating bytecode instrumentation)
            HertzBergerProxy.onAllocationBefore();
            FooClass foo = new FooClass();
            HertzBergerProxy.onAllocationAfter(foo, 24);  // FooClass is ~24 bytes
            
            foo.setNext(lastFoo);
            lastFoo = foo;
        }
        
        System.out.println("\n=== Test Complete ===");
        System.out.println("Check agent output above for allocation tracking");
    }
}
