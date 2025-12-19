#include "hertzBergerAllocator.hpp"
#include <cstdlib>
#include <cstdio>
#include <fstream>
#include <sstream>
#include <string>
#include <algorithm>

// Initialize static members
long HertzBergerAllocator::_next_object_id = 1;
long HertzBergerAllocator::_logical_clock = 0;
std::unordered_map<long, HertzBergerAllocator::DeathRecord> HertzBergerAllocator::_death_records;
std::unordered_map<void*, HertzBergerAllocator::AllocationRecord> HertzBergerAllocator::_live_allocations;
std::unordered_set<long> HertzBergerAllocator::_oracle_object_ids;

size_t HertzBergerAllocator::_total_allocated = 0;
size_t HertzBergerAllocator::_total_freed = 0;
size_t HertzBergerAllocator::_alloc_count = 0;
size_t HertzBergerAllocator::_free_count = 0;
size_t HertzBergerAllocator::_filtered_count = 0;

bool HertzBergerAllocator::initialize(const char* oracle_file) {
    fprintf(stderr, "\n");
    fprintf(stderr, "================================================================================\n");
    fprintf(stderr, "Hertz-Berger Explicit Memory Allocator\n");
    fprintf(stderr, "Oracle-Guided malloc/free Replacement for Java GC\n");
    fprintf(stderr, "================================================================================\n");
    fprintf(stderr, "\n");
    
    std::ifstream file(oracle_file);
    if (!file.is_open()) {
        fprintf(stderr, "[Hertz-Berger] ERROR: Cannot open oracle file: %s\n", oracle_file);
        return false;
    }
    
    std::string line;
    int death_count = 0;
    
    while (std::getline(file, line)) {
        if (line.empty() || line[0] != 'D') {
            continue;
        }
        
        // Parse: D objectId at time X (size: Y bytes, type: Z)
        std::istringstream iss(line);
        char d;
        long object_id;
        std::string at, time_str;
        long death_time;
        
        iss >> d >> object_id >> at >> time_str >> death_time;
        
        if (at == "at" && time_str == "time") {
            DeathRecord record;
            record.object_id = object_id;
            record.death_time = death_time;
            record.size = 0; // Will be filled at allocation
            
            _death_records[object_id] = record;
            _oracle_object_ids.insert(object_id);
            death_count++;
        }
    }
    
    file.close();
    
    fprintf(stderr, "[Hertz-Berger] Loaded %d death records from oracle\n", death_count);
    fprintf(stderr, "[Hertz-Berger] Using sequential object IDs starting from 1\n");
    fprintf(stderr, "[Hertz-Berger] Objects not in oracle will use standard GC\n");
    fprintf(stderr, "\n");
    
    return death_count > 0;
}

void* HertzBergerAllocator::allocate(size_t size, long& object_id) {
    // Assign sequential ID
    object_id = _next_object_id++;
    
    // Check if object is in oracle
    if (_oracle_object_ids.find(object_id) == _oracle_object_ids.end()) {
        // Not in oracle, don't manage it (use normal GC)
        _filtered_count++;
        return nullptr;
    }
    
    // Allocate with malloc
    void* ptr = malloc(size);
    if (ptr == nullptr) {
        fprintf(stderr, "[Hertz-Berger] ERROR: malloc failed for %zu bytes\n", size);
        return nullptr;
    }
    
    // Register allocation
    AllocationRecord record;
    record.ptr = ptr;
    record.object_id = object_id;
    record.size = size;
    record.alloc_time = _logical_clock;
    
    _live_allocations[ptr] = record;
    _total_allocated += size;
    _alloc_count++;
    
    fprintf(stderr, "[Alloc] Object %ld (%zu bytes) at %p (time %ld)\n", 
            object_id, size, ptr, _logical_clock);
    
    return ptr;
}

void HertzBergerAllocator::tick() {
    _logical_clock++;
    
    // Check for objects that should die
    std::vector<void*> to_free;
    
    for (auto& entry : _live_allocations) {
        long object_id = entry.second.object_id;
        auto death_it = _death_records.find(object_id);
        
        if (death_it != _death_records.end() && 
            death_it->second.death_time <= _logical_clock) {
            to_free.push_back(entry.first);
        }
    }
    
    // Free dead objects
    for (void* ptr : to_free) {
        auto it = _live_allocations.find(ptr);
        if (it != _live_allocations.end()) {
            long object_id = it->second.object_id;
            size_t size = it->second.size;
            
            fprintf(stderr, "[Free] Object %ld (%zu bytes) at time %ld\n",
                    object_id, size, _logical_clock);
            
            free(ptr);
            _total_freed += size;
            _free_count++;
            _live_allocations.erase(it);
            _death_records.erase(object_id);
        }
    }
}

void HertzBergerAllocator::deallocate(long object_id) {
    for (auto it = _live_allocations.begin(); it != _live_allocations.end(); ++it) {
        if (it->second.object_id == object_id) {
            size_t size = it->second.size;
            free(it->first);
            _total_freed += size;
            _free_count++;
            _live_allocations.erase(it);
            
            fprintf(stderr, "[Free] Object %ld (%zu bytes) manually freed\n", 
                    object_id, size);
            break;
        }
    }
}

void HertzBergerAllocator::shutdown() {
    fprintf(stderr, "\n");
    fprintf(stderr, "================================================================================\n");
    fprintf(stderr, "Hertz-Berger Shutdown - Cleaning Up Remaining Allocations\n");
    fprintf(stderr, "================================================================================\n");
    fprintf(stderr, "\n");
    
    size_t remaining_count = _live_allocations.size();
    size_t remaining_bytes = 0;
    
    fprintf(stderr, "[Hertz-Berger] Objects to free: %zu\n", remaining_count);
    
    for (auto& entry : _live_allocations) {
        remaining_bytes += entry.second.size;
        free(entry.first);
    }
    
    fprintf(stderr, "[Hertz-Berger] Memory freed: %zu bytes (%.2f MB)\n", 
            remaining_bytes, remaining_bytes / 1024.0 / 1024.0);
    
    _total_freed += remaining_bytes;
    _live_allocations.clear();
    
    print_statistics();
    
    fprintf(stderr, "\n[Hertz-Berger] All allocations freed: %s\n", 
            _live_allocations.empty() ? "YES ✓" : "NO ✗");
    fprintf(stderr, "[Hertz-Berger] Agent shutdown complete!\n\n");
}

void HertzBergerAllocator::print_statistics() {
    fprintf(stderr, "\n");
    fprintf(stderr, "================================================================================\n");
    fprintf(stderr, "HERTZ-BERGER STATISTICS\n");
    fprintf(stderr, "================================================================================\n");
    fprintf(stderr, "\n");
    fprintf(stderr, "Allocations:\n");
    fprintf(stderr, "  Total allocations:     %zu objects\n", _alloc_count);
    fprintf(stderr, "  Filtered allocations:  %zu objects (not in oracle)\n", _filtered_count);
    fprintf(stderr, "  Total frees:           %zu objects\n", _free_count);
    fprintf(stderr, "  Still live:            %zu objects\n", _live_allocations.size());
    fprintf(stderr, "\n");
    fprintf(stderr, "Memory:\n");
    fprintf(stderr, "  Total allocated:       %zu bytes (%.2f MB)\n", 
            _total_allocated, _total_allocated / 1024.0 / 1024.0);
    fprintf(stderr, "  Total freed:           %zu bytes (%.2f MB)\n", 
            _total_freed, _total_freed / 1024.0 / 1024.0);
    fprintf(stderr, "  Currently live:        %zu bytes (%.2f MB)\n",
            _total_allocated - _total_freed, 
            (_total_allocated - _total_freed) / 1024.0 / 1024.0);
    fprintf(stderr, "\n");
    fprintf(stderr, "Coverage:\n");
    if (_alloc_count > 0) {
        fprintf(stderr, "  Free coverage:         %.1f%%\n", 
                (_free_count * 100.0) / _alloc_count);
    }
    fprintf(stderr, "\n");
    fprintf(stderr, "Execution:\n");
    fprintf(stderr, "  Logical clock:         %ld\n", _logical_clock);
    fprintf(stderr, "\n");
    fprintf(stderr, "================================================================================\n");
}

bool HertzBergerAllocator::is_initialized() {
    return !_oracle_object_ids.empty();
}
