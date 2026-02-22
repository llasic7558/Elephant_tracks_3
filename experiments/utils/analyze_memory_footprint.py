#!/usr/bin/env python3
################################################################################
# Memory Footprint Analysis Utility
#
# Analyzes memory_footprint.csv files to extract page-level metrics:
#   - Peak physical memory (pages in use)
#   - Average memory footprint
#   - Memory growth rate
#   - Page fault analysis
#   - Time-series statistics
#
# Usage:
#   python3 analyze_memory_footprint.py <memory_footprint.csv>
#
################################################################################

import sys
import csv
from pathlib import Path

def analyze_footprint(csv_file):
    """Analyze memory footprint from CSV trace."""
    
    timestamps = []
    rss_values = []
    vms_values = []
    pss_values = []
    page_faults = []
    
    with open(csv_file, 'r') as f:
        # Skip comments
        for line in f:
            if not line.startswith('#'):
                break
        
        # Read CSV
        reader = csv.DictReader(f)
        for row in reader:
            try:
                timestamps.append(float(row['timestamp_ms']))
                rss_values.append(float(row['rss_kb']))
                
                # Optional columns
                if 'vms_kb' in row:
                    vms_values.append(float(row.get('vms_kb', 0)))
                if 'pss_kb' in row:
                    pss_values.append(float(row.get('pss_kb', 0)))
                if 'page_faults' in row:
                    page_faults.append(int(row.get('page_faults', 0)))
            except (ValueError, KeyError) as e:
                continue
    
    if not rss_values:
        print(f"Error: No data found in {csv_file}")
        return None
    
    # Calculate statistics
    peak_rss_kb = max(rss_values)
    peak_rss_mb = peak_rss_kb / 1024
    avg_rss_kb = sum(rss_values) / len(rss_values)
    avg_rss_mb = avg_rss_kb / 1024
    min_rss_kb = min(rss_values)
    min_rss_mb = min_rss_kb / 1024
    
    # Memory growth
    initial_rss = rss_values[0] if rss_values else 0
    final_rss = rss_values[-1] if rss_values else 0
    growth_kb = final_rss - initial_rss
    growth_mb = growth_kb / 1024
    
    # Duration
    duration_ms = timestamps[-1] - timestamps[0] if len(timestamps) > 1 else 0
    duration_s = duration_ms / 1000
    
    # PSS if available
    peak_pss_mb = max(pss_values) / 1024 if pss_values else peak_rss_mb
    
    # Page faults if available
    total_faults = page_faults[-1] if page_faults else 0
    
    stats = {
        'peak_rss_kb': peak_rss_kb,
        'peak_rss_mb': peak_rss_mb,
        'avg_rss_kb': avg_rss_kb,
        'avg_rss_mb': avg_rss_mb,
        'min_rss_kb': min_rss_kb,
        'min_rss_mb': min_rss_mb,
        'peak_pss_mb': peak_pss_mb,
        'growth_kb': growth_kb,
        'growth_mb': growth_mb,
        'duration_s': duration_s,
        'samples': len(rss_values),
        'page_faults': total_faults
    }
    
    return stats

def print_statistics(stats, csv_file):
    """Print formatted statistics."""
    
    print(f"\n{'='*70}")
    print(f"Memory Footprint Analysis: {Path(csv_file).name}")
    print(f"{'='*70}\n")
    
    print(f"Duration: {stats['duration_s']:.2f} seconds")
    print(f"Samples: {stats['samples']}\n")
    
    print("Physical Memory (Pages In Use - RSS):")
    print(f"  Peak:    {stats['peak_rss_mb']:>10.2f} MB  ({stats['peak_rss_kb']:,.0f} KB)")
    print(f"  Average: {stats['avg_rss_mb']:>10.2f} MB  ({stats['avg_rss_kb']:,.0f} KB)")
    print(f"  Minimum: {stats['min_rss_mb']:>10.2f} MB  ({stats['min_rss_kb']:,.0f} KB)")
    
    if stats['peak_pss_mb'] != stats['peak_rss_mb']:
        print(f"\nProportional Set Size (PSS):")
        print(f"  Peak:    {stats['peak_pss_mb']:>10.2f} MB")
    
    print(f"\nMemory Growth:")
    print(f"  Total:   {stats['growth_mb']:>10.2f} MB  ({stats['growth_kb']:+,.0f} KB)")
    
    if stats['page_faults'] > 0:
        print(f"\nPage Faults:")
        print(f"  Total:   {stats['page_faults']:>10,}")
    
    print(f"\n{'='*70}\n")

def main():
    if len(sys.argv) < 2:
        print(f"Usage: {sys.argv[0]} <memory_footprint.csv>")
        sys.exit(1)
    
    csv_file = sys.argv[1]
    
    if not Path(csv_file).exists():
        print(f"Error: File not found: {csv_file}")
        sys.exit(1)
    
    stats = analyze_footprint(csv_file)
    
    if stats:
        print_statistics(stats, csv_file)
        
        # Return peak RSS in KB for scripting
        return int(stats['peak_rss_kb'])
    else:
        return 1

if __name__ == '__main__':
    sys.exit(main())
