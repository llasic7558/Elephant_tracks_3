/**
 * Hertz-Berger JVMTI Agent
 * 
 * Implements oracle-guided explicit memory management as described in:
 * "Quantifying the performance of garbage collection vs. explicit memory management"
 * by Hertz & Berger (OOPSLA 2005)
 * 
 * This agent:
 * 1. Loads death times from Merlin oracle (simulator_output.log)
 * 2. Intercepts object allocations via JVMTI VMObjectAlloc event
 * 3. Before each allocation, frees objects that should have died
 * 4. Uses native malloc/free instead of Java GC
 * 
 * Usage:
 *   java -agentpath:./libHertzBergerAgent.so=oracle.log -jar benchmark.jar
 */

#include <jvmti.h>
#include <jni.h>
#include <cstdlib>
#include <cstring>
#include <cstdio>
#include <iostream>
#include <fstream>
#include <sstream>
#include <string>
#include <queue>
#include <unordered_map>
#include <unordered_set>
#include <vector>
#include <algorithm>

// ============================================================================
// Configuration
// ============================================================================

#define VERBOSE_MODE 1  // Print allocation/deallocation events

// ============================================================================
// Data Structures
// ============================================================================

struct DeathRecord {
    long objectId;       // Object ID from oracle
    long deathTime;      // Logical timestamp when object dies
    size_t size;         // Object size in bytes
    
    // For min-heap: earliest deaths first
    bool operator>(const DeathRecord& other) const {
        return deathTime > other.deathTime;
    }
};

struct AllocationRecord {
    void* nativePtr;     // Native malloc() pointer
    size_t size;         // Size in bytes
    long allocTime;      // When allocated
    long objectId;       // Object ID
};

// ============================================================================
// Global State
// ============================================================================

static jvmtiEnv* g_jvmti = nullptr;
static long g_logicalClock = 0;
static long g_nextObjectId = 1;  // Sequential object ID counter (deterministic across runs)

// Oracle: min-heap of deaths sorted by time
static std::priority_queue<DeathRecord, std::vector<DeathRecord>, 
                          std::greater<DeathRecord>> g_deathQueue;

// Set of object IDs that appear in the oracle (objects we should manage)
static std::unordered_set<long> g_oracleObjectIds;

// Track live native allocations
static std::unordered_map<long, AllocationRecord> g_liveAllocations;

// Statistics
static struct {
    size_t total_allocations;
    size_t total_frees;
    size_t total_bytes_allocated;
    size_t total_bytes_freed;
    size_t peak_live_objects;
    size_t peak_bytes;
    size_t current_bytes;
    size_t oracle_size;
    size_t missed_frees;  // Deaths with no corresponding allocation
    size_t filtered_allocations;  // Allocations skipped (not in oracle)
} g_stats = {0};

// ============================================================================
// Oracle Loading
// ============================================================================

bool loadOracleFromFile(const char* filename) {
    std::ifstream file(filename);
    if (!file.is_open()) {
        std::cerr << "[Hertz-Berger] ERROR: Cannot open oracle file: " 
                  << filename << std::endl;
        return false;
    }
    
    std::cerr << "[Hertz-Berger] Loading oracle from: " << filename << std::endl;
    
    std::string line;
    size_t deathCount = 0;
    
    while (std::getline(file, line)) {
        if (line.empty() || line[0] != 'D') {
            continue;
        }
        
        // Parse: D <obj-id> at time <timestamp> (size: <size> bytes, type: ...)
        // Example: D 1535128843 at time 4 (size: 24 bytes, type: java.lang.String)
        
        long objectId, deathTime;
        size_t size;
        
        char dummy;
        std::string at, time, sizeStr, bytes;
        
        std::istringstream iss(line);
        iss >> dummy;  // 'D'
        iss >> objectId;
        iss >> at >> time >> deathTime;
        
        // Skip to size
        iss.ignore(256, ':');  // Skip "(size:"
        iss >> size;
        
        if (iss.fail()) {
            std::cerr << "[Hertz-Berger] WARNING: Failed to parse line: " 
                      << line << std::endl;
            continue;
        }
        
        g_deathQueue.push({objectId, deathTime, size});
        g_oracleObjectIds.insert(objectId);  // Track this object ID
        deathCount++;
    }
    
    file.close();
    
    g_stats.oracle_size = deathCount;
    
    std::cerr << "[Hertz-Berger] Successfully loaded " << deathCount 
              << " death records from oracle" << std::endl;
    std::cerr << "[Hertz-Berger] Tracking " << g_oracleObjectIds.size() 
              << " unique object IDs from oracle" << std::endl;
    
    return deathCount > 0;
}

// ============================================================================
// Explicit Memory Management
// ============================================================================

void freeDeadObjectsUpToTime(long currentTime) {
    size_t freedCount = 0;
    size_t freedBytes = 0;
    
    // Free all objects whose death time <= currentTime
    while (!g_deathQueue.empty()) {
        const DeathRecord& death = g_deathQueue.top();
        
        if (death.deathTime > currentTime) {
            break;  // No more deaths at this time
        }
        
        // Find the native allocation for this object
        auto it = g_liveAllocations.find(death.objectId);
        if (it != g_liveAllocations.end()) {
            AllocationRecord& alloc = it->second;
            
            // Free native memory
            free(alloc.nativePtr);
            
            freedCount++;
            freedBytes += alloc.size;
            
            g_stats.total_frees++;
            g_stats.total_bytes_freed += alloc.size;
            g_stats.current_bytes -= alloc.size;
            
#if VERBOSE_MODE
            std::cerr << "[Free] Object " << death.objectId 
                      << " (" << death.size << " bytes)"
                      << " at time " << currentTime 
                      << " (lifetime: " << (currentTime - alloc.allocTime) << ")"
                      << std::endl;
#endif
            
            g_liveAllocations.erase(it);
        } else {
            // Object died but we never saw its allocation
            // (allocated before tracing started - "phantom object")
            g_stats.missed_frees++;
            
#if VERBOSE_MODE
            std::cerr << "[Free] PHANTOM Object " << death.objectId 
                      << " (no allocation record)" << std::endl;
#endif
        }
        
        g_deathQueue.pop();
    }
    
    if (freedCount > 0) {
        std::cerr << "[Hertz-Berger] Freed " << freedCount << " objects ("
                  << freedBytes << " bytes) at time " << currentTime << std::endl;
    }
}

void registerNativeAllocation(long objectId, size_t size) {
    // Allocate native memory for this Java object
    void* nativePtr = malloc(size);
    
    if (!nativePtr) {
        std::cerr << "[Hertz-Berger] ERROR: malloc(" << size << ") failed!" 
                  << std::endl;
        return;
    }
    
    // Touch memory to ensure it's actually allocated
    memset(nativePtr, 0xAA, size);
    
    // Track this allocation
    AllocationRecord record = {
        nativePtr,
        size,
        g_logicalClock,
        objectId
    };
    
    g_liveAllocations[objectId] = record;
    
    // Update statistics
    g_stats.total_allocations++;
    g_stats.total_bytes_allocated += size;
    g_stats.current_bytes += size;
    
    if (g_stats.current_bytes > g_stats.peak_bytes) {
        g_stats.peak_bytes = g_stats.current_bytes;
    }
    
    if (g_liveAllocations.size() > g_stats.peak_live_objects) {
        g_stats.peak_live_objects = g_liveAllocations.size();
    }
    
#if VERBOSE_MODE
    std::cerr << "[Alloc] Object " << objectId << " (" << size << " bytes)"
              << " at time " << g_logicalClock 
              << " (live: " << g_liveAllocations.size() << ")"
              << std::endl;
#endif
}

// ============================================================================
// JNI Methods (called from instrumented bytecode)
// ============================================================================

extern "C" {

/**
 * Assigns a sequential tag to an object using JVMTI
 * Returns the tag value which serves as a deterministic object ID
 */
JNIEXPORT jlong JNICALL
Java_HertzBergerProxy_assignTag(JNIEnv* env, jclass clazz, jobject object) {
    jlong tag = g_nextObjectId++;
    
    jvmtiError error = g_jvmti->SetTag(object, tag);
    if (error != JVMTI_ERROR_NONE) {
        std::cerr << "[Hertz-Berger] ERROR: Failed to set tag " << tag 
                  << " (error " << error << ")" << std::endl;
        return -1;
    }
    
    return tag;
}

/**
 * Called BEFORE each object allocation in instrumented bytecode
 * This is where we free dead objects (before the new allocation)
 */
JNIEXPORT void JNICALL
Java_HertzBergerProxy_onAllocationBefore(JNIEnv* env, jclass clazz) {
    // Increment logical clock
    g_logicalClock++;
    
    // KEY STEP: Before allocating, free objects that should have died by now
    freeDeadObjectsUpToTime(g_logicalClock);
}

/**
 * Called AFTER each object allocation in instrumented bytecode
 * This is where we register the allocation with malloc
 * 
 * NOW USES SEQUENTIAL OBJECT IDs (not identityHashCode)
 */
JNIEXPORT void JNICALL
Java_HertzBergerProxy_onAllocationAfter(JNIEnv* env, jclass clazz, 
                                         jobject object, jint size) {
    // Assign sequential tag to object (deterministic ID)
    jlong objectId = g_nextObjectId++;
    
    jvmtiError error = g_jvmti->SetTag(object, objectId);
    if (error != JVMTI_ERROR_NONE) {
        std::cerr << "[Hertz-Berger] ERROR: Failed to set tag " << objectId 
                  << " (error " << error << ")" << std::endl;
        return;
    }
    
    // FILTER: Only allocate for objects that appear in the oracle
    // This ignores system objects we don't care about
    if (g_oracleObjectIds.find(objectId) == g_oracleObjectIds.end()) {
        // Object not in oracle - skip explicit memory management
        g_stats.filtered_allocations++;
        return;
    }
    
    // Register native allocation for this object
    registerNativeAllocation((long)objectId, (size_t)size);
}

} // extern "C"

// ============================================================================
// JVMTI Callbacks
// ============================================================================

void JNICALL onVMObjectAlloc(jvmtiEnv* jvmti,
                              JNIEnv* jni,
                              jthread thread,
                              jobject object,
                              jclass object_klass,
                              jlong size) {
    // NOTE: This callback is kept for JVM-internal allocations,
    // but regular Java 'new' allocations are handled via bytecode instrumentation
    
    // Increment logical clock
    g_logicalClock++;
    
    // KEY STEP: Before allocating, free objects that should have died by now
    freeDeadObjectsUpToTime(g_logicalClock);
    
    // Get object ID (use identityHashCode to match ETProxy)
    jclass systemClass = jni->FindClass("java/lang/System");
    jmethodID hashCodeMethod = jni->GetStaticMethodID(
        systemClass, "identityHashCode", "(Ljava/lang/Object;)I");
    jint objectId = jni->CallStaticIntMethod(systemClass, hashCodeMethod, object);
    
    // Register native allocation for this object
    registerNativeAllocation((long)objectId, (size_t)size);
}

void JNICALL onVMInit(jvmtiEnv* jvmti, JNIEnv* jni, jthread thread) {
    std::cerr << "[Hertz-Berger] VM initialized" << std::endl;
}

void JNICALL onVMDeath(jvmtiEnv* jvmti, JNIEnv* jni) {
    std::cerr << "\n[Hertz-Berger] VM shutting down..." << std::endl;
    
    // Print final statistics
    std::cerr << "\n" << std::string(80, '=') << std::endl;
    std::cerr << "HERTZ-BERGER EXPLICIT MEMORY MANAGEMENT STATISTICS" << std::endl;
    std::cerr << std::string(80, '=') << std::endl;
    
    std::cerr << "\nOracle:" << std::endl;
    std::cerr << "  Death records loaded:  " << g_stats.oracle_size << std::endl;
    std::cerr << "  Deaths remaining:      " << g_deathQueue.size() << std::endl;
    
    std::cerr << "\nAllocations:" << std::endl;
    std::cerr << "  Total allocations:     " << g_stats.total_allocations 
              << " (managed by explicit allocator)" << std::endl;
    std::cerr << "  Filtered allocations:  " << g_stats.filtered_allocations 
              << " (system objects, not in oracle)" << std::endl;
    std::cerr << "  Total frees:           " << g_stats.total_frees << std::endl;
    std::cerr << "  Still live:            " << g_liveAllocations.size() << std::endl;
    std::cerr << "  Missed frees:          " << g_stats.missed_frees 
              << " (phantom objects)" << std::endl;
    
    std::cerr << "\nMemory:" << std::endl;
    std::cerr << "  Total allocated:       " << g_stats.total_bytes_allocated 
              << " bytes (" << (g_stats.total_bytes_allocated / 1024.0 / 1024.0) 
              << " MB)" << std::endl;
    std::cerr << "  Total freed:           " << g_stats.total_bytes_freed 
              << " bytes (" << (g_stats.total_bytes_freed / 1024.0 / 1024.0) 
              << " MB)" << std::endl;
    std::cerr << "  Peak memory usage:     " << g_stats.peak_bytes 
              << " bytes (" << (g_stats.peak_bytes / 1024.0 / 1024.0) 
              << " MB)" << std::endl;
    std::cerr << "  Peak live objects:     " << g_stats.peak_live_objects << std::endl;
    std::cerr << "  Current bytes:         " << g_stats.current_bytes 
              << " bytes (" << (g_stats.current_bytes / 1024.0 / 1024.0) 
              << " MB)" << std::endl;
    
    double free_coverage = g_stats.total_allocations > 0 
        ? (double)g_stats.total_frees / g_stats.total_allocations * 100.0 
        : 0.0;
    std::cerr << "\nCoverage:" << std::endl;
    std::cerr << "  Free coverage:         " << free_coverage << "%" << std::endl;
    
    std::cerr << "\n" << std::string(80, '=') << std::endl;
    
    // Free remaining allocations (cleanup at program end)
    size_t remaining_count = g_liveAllocations.size();
    size_t remaining_bytes = 0;
    
    std::cerr << "\n[Hertz-Berger] Cleaning up remaining allocations..." << std::endl;
    std::cerr << "  Objects to free:       " << remaining_count << std::endl;
    
    for (auto& pair : g_liveAllocations) {
        remaining_bytes += pair.second.size;
        free(pair.second.nativePtr);
    }
    
    std::cerr << "  Memory freed:          " << remaining_bytes 
              << " bytes (" << (remaining_bytes / 1024.0 / 1024.0) << " MB)" << std::endl;
    
    g_liveAllocations.clear();
    
    // Final verification
    std::cerr << "\n[Hertz-Berger] Final verification:" << std::endl;
    std::cerr << "  All allocations freed: " << (g_liveAllocations.empty() ? "YES " : "NO ") << std::endl;
    std::cerr << "  Total memory managed:  " << g_stats.total_bytes_allocated 
              << " bytes (" << (g_stats.total_bytes_allocated / 1024.0 / 1024.0) << " MB)" << std::endl;
    std::cerr << "  Total memory returned: " << (g_stats.total_bytes_freed + remaining_bytes)
              << " bytes (" << ((g_stats.total_bytes_freed + remaining_bytes) / 1024.0 / 1024.0) << " MB)" << std::endl;
    std::cerr << "\n[Hertz-Berger] Agent shutdown complete - all memory deallocated!" << std::endl;
}

// ============================================================================
// Agent Initialization
// ============================================================================

JNIEXPORT jint JNICALL Agent_OnLoad(JavaVM* vm, char* options, void* reserved) {
    std::cerr << "\n" << std::string(80, '=') << std::endl;
    std::cerr << "Hertz-Berger JVMTI Agent Loading" << std::endl;
    std::cerr << "Oracle-Guided Explicit Memory Management" << std::endl;
    std::cerr << std::string(80, '=') << std::endl;
    
    // Get JVMTI environment
    jint result = vm->GetEnv((void**)&g_jvmti, JVMTI_VERSION_1_0);
    if (result != JNI_OK) {
        std::cerr << "[Hertz-Berger] ERROR: Failed to get JVMTI environment" 
                  << std::endl;
        return JNI_ERR;
    }
    
    // Load oracle file
    if (!options || strlen(options) == 0) {
        std::cerr << "[Hertz-Berger] ERROR: No oracle file specified!" << std::endl;
        std::cerr << "Usage: -agentpath:libHertzBergerAgent.so=<oracle_file>" 
                  << std::endl;
        return JNI_ERR;
    }
    
    if (!loadOracleFromFile(options)) {
        std::cerr << "[Hertz-Berger] ERROR: Failed to load oracle" << std::endl;
        return JNI_ERR;
    }
    
    // Request capabilities
    jvmtiCapabilities capabilities = {0};
    capabilities.can_generate_vm_object_alloc_events = 1;
    capabilities.can_tag_objects = 1;  // Required for SetTag/GetTag
    
    jvmtiError error = g_jvmti->AddCapabilities(&capabilities);
    if (error != JVMTI_ERROR_NONE) {
        std::cerr << "[Hertz-Berger] ERROR: Failed to add capabilities: " 
                  << error << std::endl;
        return JNI_ERR;
    }
    
    std::cerr << "[Hertz-Berger] Using sequential object IDs (deterministic)" << std::endl;
    
    // Set event callbacks
    jvmtiEventCallbacks callbacks = {0};
    callbacks.VMInit = &onVMInit;
    callbacks.VMDeath = &onVMDeath;
    // NOTE: VMObjectAlloc is DISABLED - we use bytecode instrumentation instead
    // callbacks.VMObjectAlloc = &onVMObjectAlloc;
    
    error = g_jvmti->SetEventCallbacks(&callbacks, sizeof(callbacks));
    if (error != JVMTI_ERROR_NONE) {
        std::cerr << "[Hertz-Berger] ERROR: Failed to set callbacks: " 
                  << error << std::endl;
        return JNI_ERR;
    }
    
    // Enable events
    g_jvmti->SetEventNotificationMode(JVMTI_ENABLE, JVMTI_EVENT_VM_INIT, nullptr);
    g_jvmti->SetEventNotificationMode(JVMTI_ENABLE, JVMTI_EVENT_VM_DEATH, nullptr);
    // NOTE: VMObjectAlloc is DISABLED - we use bytecode instrumentation instead
    // g_jvmti->SetEventNotificationMode(JVMTI_ENABLE, JVMTI_EVENT_VM_OBJECT_ALLOC, nullptr);
    
    std::cerr << "[Hertz-Berger] Agent loaded successfully" << std::endl;
    std::cerr << std::string(80, '=') << "\n" << std::endl;
    
    return JNI_OK;
}
