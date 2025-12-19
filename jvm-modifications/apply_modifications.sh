#!/bin/bash

# Script to apply Hertz-Berger modifications to Corretto JDK
# This modifies the JVM to replace the allocator with malloc/free

set -e  # Exit on error

echo "================================================================================"
echo "Applying Hertz-Berger Modifications to Corretto JDK"
echo "================================================================================"
echo ""

JDK_DIR="corretto-jdk"
SRC_DIR="$JDK_DIR/src/hotspot/share"

# Check if JDK directory exists
if [ ! -d "$JDK_DIR" ]; then
    echo "ERROR: $JDK_DIR not found!"
    echo "Please run from jvm-modifications directory"
    exit 1
fi

echo "Step 1: Verifying allocator files are in place..."
if [ ! -f "$SRC_DIR/runtime/hertzBergerAllocator.hpp" ]; then
    echo "ERROR: hertzBergerAllocator.hpp not found!"
    exit 1
fi
if [ ! -f "$SRC_DIR/runtime/hertzBergerAllocator.cpp" ]; then
    echo "ERROR: hertzBergerAllocator.cpp not found!"
    exit 1
fi
echo "✅ Allocator files found"
echo ""

echo "Step 2: Adding JVM flags to globals.hpp..."
# Add our flags to the runtime globals
GLOBALS_FILE="$SRC_DIR/runtime/globals.hpp"

# Check if already modified
if grep -q "UseHertzBergerAllocator" "$GLOBALS_FILE"; then
    echo "⚠️  Flags already added, skipping..."
else
    # Find a good place to add our flags (after other experimental flags)
    # We'll add them near the end of the file, before the #endif
    
    # Create backup
    cp "$GLOBALS_FILE" "$GLOBALS_FILE.backup"
    
    # Add our flags before the final #endif
    sed -i.tmp '/^#endif \/\/ SHARE_RUNTIME_GLOBALS_HPP$/i\
\
  product(bool, UseHertzBergerAllocator, false, EXPERIMENTAL,                \\\
          "Use malloc-based explicit memory management instead of GC")       \\\
                                                                              \\\
  product(ccstr, HertzBergerOracle, nullptr, EXPERIMENTAL,                   \\\
          "Path to oracle file with object death times")                     \\\
' "$GLOBALS_FILE"
    
    rm -f "$GLOBALS_FILE.tmp"
    echo "✅ JVM flags added"
fi
echo ""

echo "Step 3: Modifying memAllocator.cpp to hook Hertz-Berger allocator..."
MEM_ALLOC_FILE="$SRC_DIR/gc/shared/memAllocator.cpp"

# Check if already modified
if grep -q "hertzBergerAllocator" "$MEM_ALLOC_FILE"; then
    echo "⚠️  memAllocator.cpp already modified, skipping..."
else
    # Create backup
    cp "$MEM_ALLOC_FILE" "$MEM_ALLOC_FILE.backup"
    
    # Add include at the top (after other includes)
    sed -i.tmp '/#include "utilities\/globalDefinitions.hpp"/a\
#include "runtime/hertzBergerAllocator.hpp"
' "$MEM_ALLOC_FILE"
    
    # Modify the allocate() method to call our allocator
    # This is complex, so we'll create a patch
    cat > /tmp/memallocator.patch << 'EOF'
--- a/src/hotspot/share/gc/shared/memAllocator.cpp
+++ b/src/hotspot/share/gc/shared/memAllocator.cpp
@@ -349,6 +349,23 @@
 oop MemAllocator::allocate() const {
   oop obj = nullptr;
   {
+    // Hertz-Berger: Try explicit memory allocation first
+    if (UseHertzBergerAllocator && HertzBergerAllocator::is_initialized()) {
+      long object_id;
+      void* ptr = HertzBergerAllocator::allocate(_word_size * HeapWordSize, object_id);
+      
+      if (ptr != nullptr) {
+        // Successfully allocated with malloc
+        // Initialize the object in malloc'd memory
+        HeapWord* mem = (HeapWord*)ptr;
+        obj = initialize(mem);
+        
+        // Tick the logical clock
+        HertzBergerAllocator::tick();
+        return obj;
+      }
+      // Fall through to normal GC allocation if not in oracle
+    }
+    
     Allocation allocation(*this, &obj);
     HeapWord* mem = mem_allocate(allocation);
     if (mem != nullptr) {
EOF
    
    # Apply the patch (this might fail, we'll handle it manually if needed)
    echo "  Attempting to patch memAllocator.cpp..."
    if patch -p1 -d "$JDK_DIR" < /tmp/memallocator.patch 2>/dev/null; then
        echo "✅ memAllocator.cpp patched successfully"
    else
        echo "⚠️  Patch failed, will need manual modification"
        echo "  Please add Hertz-Berger hook manually to memAllocator.cpp:349"
    fi
    
    rm -f "$MEM_ALLOC_FILE.tmp"
fi
echo ""

echo "Step 4: Modifying java.cpp to initialize Hertz-Berger at startup..."
JAVA_FILE="$SRC_DIR/runtime/java.cpp"

# Check if already modified
if grep -q "HertzBergerAllocator::initialize" "$JAVA_FILE"; then
    echo "⚠️  java.cpp already modified, skipping..."
else
    # Create backup
    cp "$JAVA_FILE" "$JAVA_FILE.backup"
    
    # Add include
    sed -i.tmp '/#include "runtime\/init.hpp"/a\
#include "runtime/hertzBergerAllocator.hpp"
' "$JAVA_FILE"
    
    # Find the Threads::create_vm function and add initialization
    # This is complex, we'll note it needs manual modification
    echo "⚠️  java.cpp requires manual modification"
    echo "  Add HertzBergerAllocator::initialize() call in Threads::create_vm()"
    
    rm -f "$JAVA_FILE.tmp"
fi
echo ""

echo "Step 5: Adding shutdown hook..."
# We need to call HertzBergerAllocator::shutdown() when JVM exits
echo "⚠️  Shutdown hook requires manual modification"
echo "  Add HertzBergerAllocator::shutdown() call in before_exit()"
echo ""

echo "================================================================================"
echo "Modification Summary"
echo "================================================================================"
echo ""
echo "✅ Completed:"
echo "  - Allocator files copied"
echo "  - JVM flags added to globals.hpp"
echo ""
echo "⚠️  Requires Manual Steps:"
echo "  1. Modify memAllocator.cpp:349 to call HertzBergerAllocator"
echo "  2. Modify java.cpp to initialize allocator at startup"
echo "  3. Add shutdown hook to free remaining memory"
echo ""
echo "Next: Review the modifications and build the JVM"
echo "  cd $JDK_DIR"
echo "  bash configure --with-debug-level=fastdebug"
echo "  make images"
echo ""
echo "================================================================================"
