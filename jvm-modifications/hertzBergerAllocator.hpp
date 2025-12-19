#ifndef SHARE_RUNTIME_HERTZBERGERALLOCATOR_HPP
#define SHARE_RUNTIME_HERTZBERGERALLOCATOR_HPP

#include <unordered_map>
#include <unordered_set>
#include <vector>
#include <cstddef>

// Hertz-Berger Explicit Memory Allocator
// Replaces Java's GC allocator with malloc/free based on oracle predictions
class HertzBergerAllocator {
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
    
    // Global state
    static long _next_object_id;
    static long _logical_clock;
    static std::unordered_map<long, DeathRecord> _death_records;
    static std::unordered_map<void*, AllocationRecord> _live_allocations;
    static std::unordered_set<long> _oracle_object_ids;
    
    // Statistics
    static size_t _total_allocated;
    static size_t _total_freed;
    static size_t _alloc_count;
    static size_t _free_count;
    static size_t _filtered_count;
    
public:
    // Initialize from oracle file
    static bool initialize(const char* oracle_file);
    
    // Allocate object with malloc
    // Returns nullptr if object not in oracle (use normal GC)
    static void* allocate(size_t size, long& object_id);
    
    // Advance logical clock and free objects whose death time has passed
    static void tick();
    
    // Free specific object by ID
    static void deallocate(long object_id);
    
    // Cleanup all remaining allocations at shutdown
    static void shutdown();
    
    // Print statistics
    static void print_statistics();
    
    // Check if initialized
    static bool is_initialized();
};

#endif // SHARE_RUNTIME_HERTZBERGERALLOCATOR_HPP
