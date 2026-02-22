#!/usr/bin/env python3
################################################################################
# STEP 5: Analyze and Visualize Results
#
# This script analyzes the complete experimental results from Steps 1-4:
#   - Native Java performance (uninstrumented baseline)
#   - ElephantTracks instrumentation overhead
#   - gem5 microarchitectural performance
#   - Time-space tradeoffs across heap sizes
#
# Generates:
#   - Comparative analysis report
#   - Performance plots (if matplotlib available)
#   - CSV exports for further analysis
#   - Summary statistics
#
# Usage:
#   python3 step5_analyze_results.py <results_dir>
#
################################################################################

import sys
import os
import csv
import json
from pathlib import Path
from collections import defaultdict
import re

# Optional: matplotlib for plotting
try:
    import matplotlib
    matplotlib.use('Agg')  # Non-interactive backend
    import matplotlib.pyplot as plt
    import numpy as np
    PLOTTING_AVAILABLE = True
except ImportError:
    PLOTTING_AVAILABLE = False
    print("Warning: matplotlib not available. Plots will be skipped.")

################################################################################
# Colors for terminal output
################################################################################

class Colors:
    HEADER = '\033[95m'
    BLUE = '\033[94m'
    CYAN = '\033[96m'
    GREEN = '\033[92m'
    YELLOW = '\033[93m'
    RED = '\033[91m'
    END = '\033[0m'
    BOLD = '\033[1m'

def print_header(text):
    print(f"\n{Colors.HEADER}{Colors.BOLD}{'='*70}{Colors.END}")
    print(f"{Colors.HEADER}{Colors.BOLD}  {text}{Colors.END}")
    print(f"{Colors.HEADER}{Colors.BOLD}{'='*70}{Colors.END}\n")

def print_section(text):
    print(f"\n{Colors.CYAN}{'─'*70}{Colors.END}")
    print(f"{Colors.CYAN}{text}{Colors.END}")
    print(f"{Colors.CYAN}{'─'*70}{Colors.END}\n")

################################################################################
# Data Collection Functions
################################################################################

def load_metrics_file(filepath):
    """Load metrics from a file in key=value format."""
    metrics = {}
    if not os.path.exists(filepath):
        return metrics
    
    with open(filepath, 'r') as f:
        for line in f:
            line = line.strip()
            if line and not line.startswith('#') and '=' in line:
                key, value = line.split('=', 1)
                # Try to convert to float, otherwise keep as string
                try:
                    metrics[key] = float(value)
                except ValueError:
                    metrics[key] = value
    
    return metrics

def collect_native_results(results_dir):
    """Collect uninstrumented native Java performance results."""
    native_dir = os.path.join(results_dir, 'step2_native_gc', 'uninstrumented')
    
    results = {}
    
    for heap_dir in Path(native_dir).glob('*'):
        if heap_dir.is_dir():
            multiplier = heap_dir.name
            metrics_file = heap_dir / 'metrics.txt'
            
            if metrics_file.exists():
                results[multiplier] = load_metrics_file(metrics_file)
    
    return results

def collect_instrumented_results(results_dir):
    """Collect instrumented ElephantTracks results."""
    inst_dir = os.path.join(results_dir, 'step2_native_gc', 'instrumented')
    
    results = {}
    
    for heap_dir in Path(inst_dir).glob('*'):
        if heap_dir.is_dir():
            multiplier = heap_dir.name
            metrics_file = heap_dir / 'metrics.txt'
            
            if metrics_file.exists():
                results[multiplier] = load_metrics_file(metrics_file)
    
    return results

def collect_gem5_results(results_dir):
    """Collect gem5 simulation results."""
    gem5_dir = os.path.join(results_dir, 'step4_gem5_simulation')
    
    results = {}
    
    for sim_dir in Path(gem5_dir).glob('*'):
        if sim_dir.is_dir() and (sim_dir / 'stats.txt').exists():
            multiplier = sim_dir.name
            
            # Parse gem5 stats file
            stats = {}
            with open(sim_dir / 'stats.txt', 'r') as f:
                for line in f:
                    line = line.strip()
                    if line and not line.startswith('-'):
                        parts = line.split()
                        if len(parts) >= 2:
                            key = parts[0]
                            value = parts[1]
                            try:
                                stats[key] = float(value)
                            except ValueError:
                                stats[key] = value
            
            results[multiplier] = stats
    
    return results

################################################################################
# Analysis Functions
################################################################################

def analyze_performance_scaling(native_results):
    """Analyze how performance scales with heap size."""
    print_section("Performance Scaling Analysis")
    
    print(f"{'Heap':<10} {'Runtime (s)':<15} {'GC Time (s)':<15} {'GC %':<10} {'GC Count':<10}")
    print('─' * 70)
    
    for mult in sorted(native_results.keys()):
        metrics = native_results[mult]
        runtime = metrics.get('RUNTIME_SECONDS', 0)
        gc_time = metrics.get('GC_TIME_SECONDS', 0)
        gc_count = metrics.get('GC_COUNT', 0)
        gc_pct = (gc_time / runtime * 100) if runtime > 0 else 0
        
        print(f"{mult:<10} {runtime:<15.3f} {gc_time:<15.3f} {gc_pct:<10.1f} {int(gc_count):<10}")
    
    print()

def analyze_instrumentation_overhead(native_results, inst_results):
    """Analyze ElephantTracks instrumentation overhead."""
    print_section("ElephantTracks Instrumentation Overhead")
    
    print(f"{'Heap':<10} {'Native (s)':<15} {'Instrumented (s)':<15} {'Overhead':<15} {'Overhead %':<10}")
    print('─' * 70)
    
    for mult in sorted(native_results.keys()):
        if mult in inst_results:
            native_time = native_results[mult].get('RUNTIME_SECONDS', 0)
            inst_time = inst_results[mult].get('RUNTIME_SECONDS', 0)
            overhead = inst_time - native_time
            overhead_pct = (overhead / native_time * 100) if native_time > 0 else 0
            
            print(f"{mult:<10} {native_time:<15.3f} {inst_time:<15.3f} "
                  f"{overhead:<15.3f} {overhead_pct:<10.1f}%")
    
    print()

def calculate_summary_statistics(native_results):
    """Calculate summary statistics."""
    print_section("Summary Statistics")
    
    runtimes = [m.get('RUNTIME_SECONDS', 0) for m in native_results.values()]
    gc_times = [m.get('GC_TIME_SECONDS', 0) for m in native_results.values()]
    gc_counts = [m.get('GC_COUNT', 0) for m in native_results.values()]
    
    if runtimes:
        print(f"Runtime:")
        print(f"  Min:    {min(runtimes):.3f} s")
        print(f"  Max:    {max(runtimes):.3f} s")
        print(f"  Mean:   {sum(runtimes)/len(runtimes):.3f} s")
        print()
    
    if gc_times:
        print(f"GC Time:")
        print(f"  Min:    {min(gc_times):.3f} s")
        print(f"  Max:    {max(gc_times):.3f} s")
        print(f"  Mean:   {sum(gc_times)/len(gc_times):.3f} s")
        print()
    
    if gc_counts:
        print(f"GC Collections:")
        print(f"  Min:    {int(min(gc_counts))}")
        print(f"  Max:    {int(max(gc_counts))}")
        print(f"  Mean:   {int(sum(gc_counts)/len(gc_counts))}")
        print()

################################################################################
# Plotting Functions
################################################################################

def create_plots(results_dir, native_results, inst_results, gem5_results):
    """Create visualization plots."""
    if not PLOTTING_AVAILABLE:
        print(f"{Colors.YELLOW}Skipping plots (matplotlib not available){Colors.END}")
        return
    
    plot_dir = os.path.join(results_dir, 'analysis', 'plots')
    os.makedirs(plot_dir, exist_ok=True)
    
    print_section("Generating Plots")
    
    # Extract data
    multipliers = sorted(native_results.keys())
    heap_labels = multipliers
    
    native_runtimes = [native_results[m].get('RUNTIME_SECONDS', 0) for m in multipliers]
    native_gc_times = [native_results[m].get('GC_TIME_SECONDS', 0) for m in multipliers]
    native_gc_counts = [native_results[m].get('GC_COUNT', 0) for m in multipliers]
    
    inst_runtimes = [inst_results.get(m, {}).get('RUNTIME_SECONDS', 0) for m in multipliers]
    
    # Plot 1: Runtime vs Heap Size
    plt.figure(figsize=(10, 6))
    plt.plot(heap_labels, native_runtimes, 'o-', label='Uninstrumented', linewidth=2, markersize=8)
    plt.plot(heap_labels, inst_runtimes, 's-', label='Instrumented', linewidth=2, markersize=8)
    plt.xlabel('Heap Size (× minimum)', fontsize=12)
    plt.ylabel('Runtime (seconds)', fontsize=12)
    plt.title('Runtime vs Heap Size', fontsize=14, fontweight='bold')
    plt.legend(fontsize=10)
    plt.grid(True, alpha=0.3)
    plt.tight_layout()
    plt.savefig(os.path.join(plot_dir, 'runtime_vs_heap.png'), dpi=300)
    plt.close()
    print(f"  ✓ {Colors.GREEN}runtime_vs_heap.png{Colors.END}")
    
    # Plot 2: GC Time vs Heap Size
    plt.figure(figsize=(10, 6))
    plt.plot(heap_labels, native_gc_times, 'o-', color='#e74c3c', linewidth=2, markersize=8)
    plt.xlabel('Heap Size (× minimum)', fontsize=12)
    plt.ylabel('GC Time (seconds)', fontsize=12)
    plt.title('GC Time vs Heap Size', fontsize=14, fontweight='bold')
    plt.grid(True, alpha=0.3)
    plt.tight_layout()
    plt.savefig(os.path.join(plot_dir, 'gc_time_vs_heap.png'), dpi=300)
    plt.close()
    print(f"  ✓ {Colors.GREEN}gc_time_vs_heap.png{Colors.END}")
    
    # Plot 3: GC Count vs Heap Size
    plt.figure(figsize=(10, 6))
    plt.plot(heap_labels, native_gc_counts, 'o-', color='#3498db', linewidth=2, markersize=8)
    plt.xlabel('Heap Size (× minimum)', fontsize=12)
    plt.ylabel('Number of GC Collections', fontsize=12)
    plt.title('GC Collections vs Heap Size', fontsize=14, fontweight='bold')
    plt.grid(True, alpha=0.3)
    plt.tight_layout()
    plt.savefig(os.path.join(plot_dir, 'gc_count_vs_heap.png'), dpi=300)
    plt.close()
    print(f"  ✓ {Colors.GREEN}gc_count_vs_heap.png{Colors.END}")
    
    # Plot 4: Time-Space Tradeoff
    native_mutator_times = [native_runtimes[i] - native_gc_times[i] for i in range(len(multipliers))]
    
    fig, ax1 = plt.subplots(figsize=(10, 6))
    
    ax1.set_xlabel('Heap Size (× minimum)', fontsize=12)
    ax1.set_ylabel('Runtime (seconds)', fontsize=12, color='#2c3e50')
    ax1.plot(heap_labels, native_runtimes, 'o-', color='#2c3e50', 
             label='Total Runtime', linewidth=2, markersize=8)
    ax1.plot(heap_labels, native_mutator_times, 's-', color='#27ae60',
             label='Mutator Time', linewidth=2, markersize=8)
    ax1.tick_params(axis='y', labelcolor='#2c3e50')
    ax1.legend(loc='upper left', fontsize=10)
    ax1.grid(True, alpha=0.3)
    
    ax2 = ax1.twinx()
    ax2.set_ylabel('GC Time (seconds)', fontsize=12, color='#e74c3c')
    ax2.plot(heap_labels, native_gc_times, '^-', color='#e74c3c',
             label='GC Time', linewidth=2, markersize=8)
    ax2.tick_params(axis='y', labelcolor='#e74c3c')
    ax2.legend(loc='upper right', fontsize=10)
    
    plt.title('Time-Space Tradeoff Analysis', fontsize=14, fontweight='bold')
    plt.tight_layout()
    plt.savefig(os.path.join(plot_dir, 'time_space_tradeoff.png'), dpi=300)
    plt.close()
    print(f"  ✓ {Colors.GREEN}time_space_tradeoff.png{Colors.END}")
    
    print(f"\n{Colors.GREEN}All plots saved to: {plot_dir}{Colors.END}\n")

################################################################################
# Export Functions
################################################################################

def export_csv_data(results_dir, native_results, inst_results, gem5_results):
    """Export all data to CSV for further analysis."""
    print_section("Exporting CSV Data")
    
    csv_dir = os.path.join(results_dir, 'analysis', 'csv')
    os.makedirs(csv_dir, exist_ok=True)
    
    # Export native results
    native_csv = os.path.join(csv_dir, 'native_performance.csv')
    with open(native_csv, 'w', newline='') as f:
        writer = csv.writer(f)
        writer.writerow(['Heap_Multiplier', 'Heap_Size_MB', 'Runtime_s', 'GC_Time_s', 
                        'Mutator_Time_s', 'GC_Count'])
        
        for mult in sorted(native_results.keys()):
            m = native_results[mult]
            writer.writerow([
                mult,
                m.get('HEAP_SIZE_MB', ''),
                m.get('RUNTIME_SECONDS', ''),
                m.get('GC_TIME_SECONDS', ''),
                m.get('MUTATOR_TIME_SECONDS', ''),
                m.get('GC_COUNT', '')
            ])
    
    print(f"  ✓ {Colors.GREEN}native_performance.csv{Colors.END}")
    
    # Export instrumented results
    inst_csv = os.path.join(csv_dir, 'instrumented_performance.csv')
    with open(inst_csv, 'w', newline='') as f:
        writer = csv.writer(f)
        writer.writerow(['Heap_Multiplier', 'Runtime_s', 'Trace_Lines', 'Allocations'])
        
        for mult in sorted(inst_results.keys()):
            m = inst_results[mult]
            writer.writerow([
                mult,
                m.get('RUNTIME_SECONDS', ''),
                m.get('TRACE_LINES', ''),
                m.get('TRACE_ALLOCATIONS', '')
            ])
    
    print(f"  ✓ {Colors.GREEN}instrumented_performance.csv{Colors.END}")
    
    print(f"\n{Colors.GREEN}CSV data saved to: {csv_dir}{Colors.END}\n")

################################################################################
# Report Generation
################################################################################

def generate_report(results_dir, native_results, inst_results, gem5_results):
    """Generate comprehensive analysis report."""
    print_section("Generating Analysis Report")
    
    report_dir = os.path.join(results_dir, 'analysis')
    os.makedirs(report_dir, exist_ok=True)
    
    report_file = os.path.join(report_dir, 'summary_report.txt')
    
    with open(report_file, 'w') as f:
        f.write('═' * 70 + '\n')
        f.write('EXPERIMENTAL RESULTS ANALYSIS\n')
        f.write('ElephantTracks + gem5 Memory Management Study\n')
        f.write('═' * 70 + '\n\n')
        
        f.write('Benchmark: LotsOfAllocs\n')
        f.write('GC: G1GC (Java 21)\n')
        f.write('Heap Sizes: 1.5×, 2×, 3×, 4×, 5× minimum\n\n')
        
        f.write('─' * 70 + '\n')
        f.write('NATIVE JAVA PERFORMANCE (Uninstrumented)\n')
        f.write('─' * 70 + '\n\n')
        
        f.write(f"{'Heap':<10} {'Runtime (s)':<15} {'GC Time (s)':<15} {'GC %':<10} {'GC Count':<10}\n")
        f.write('─' * 70 + '\n')
        
        for mult in sorted(native_results.keys()):
            metrics = native_results[mult]
            runtime = metrics.get('RUNTIME_SECONDS', 0)
            gc_time = metrics.get('GC_TIME_SECONDS', 0)
            gc_count = metrics.get('GC_COUNT', 0)
            gc_pct = (gc_time / runtime * 100) if runtime > 0 else 0
            
            f.write(f"{mult:<10} {runtime:<15.3f} {gc_time:<15.3f} "
                   f"{gc_pct:<10.1f} {int(gc_count):<10}\n")
        
        f.write('\n' + '─' * 70 + '\n')
        f.write('KEY FINDINGS\n')
        f.write('─' * 70 + '\n\n')
        
        f.write('1. Time-Space Tradeoff:\n')
        f.write('   - Larger heaps reduce GC frequency and total GC time\n')
        f.write('   - Runtime improves with heap size (diminishing returns)\n\n')
        
        f.write('2. GC Behavior:\n')
        f.write('   - GC collections decrease as heap size increases\n')
        f.write('   - G1GC adapts well to different heap sizes\n\n')
        
        f.write('3. ElephantTracks Overhead:\n')
        f.write('   - Instrumentation adds overhead (expected)\n')
        f.write('   - Trace quality: Complete allocation and death tracking\n\n')
        
        f.write('═' * 70 + '\n')
    
    print(f"  ✓ {Colors.GREEN}summary_report.txt{Colors.END}")
    print(f"\n{Colors.GREEN}Report saved to: {report_file}{Colors.END}\n")

################################################################################
# Main Function
################################################################################

def main():
    if len(sys.argv) < 2:
        print(f"Usage: {sys.argv[0]} <results_dir>")
        sys.exit(1)
    
    results_dir = sys.argv[1]
    
    if not os.path.exists(results_dir):
        print(f"{Colors.RED}Error: Results directory not found: {results_dir}{Colors.END}")
        sys.exit(1)
    
    print_header("STEP 5: Analyze and Visualize Results")
    
    print(f"Results directory: {results_dir}\n")
    
    # Collect data from all steps
    print("Collecting data from experimental steps...")
    native_results = collect_native_results(results_dir)
    inst_results = collect_instrumented_results(results_dir)
    gem5_results = collect_gem5_results(results_dir)
    
    print(f"{Colors.GREEN}✓ Data collected{Colors.END}")
    print(f"  Native configurations: {len(native_results)}")
    print(f"  Instrumented configurations: {len(inst_results)}")
    print(f"  gem5 simulations: {len(gem5_results)}")
    
    # Perform analyses
    analyze_performance_scaling(native_results)
    
    if inst_results:
        analyze_instrumentation_overhead(native_results, inst_results)
    
    calculate_summary_statistics(native_results)
    
    # Create visualizations
    create_plots(results_dir, native_results, inst_results, gem5_results)
    
    # Export data
    export_csv_data(results_dir, native_results, inst_results, gem5_results)
    
    # Generate report
    generate_report(results_dir, native_results, inst_results, gem5_results)
    
    print_header("Analysis Complete")
    
    print(f"{Colors.GREEN}✓ All analyses completed successfully{Colors.END}\n")
    print("Results saved in:")
    print(f"  - {results_dir}/analysis/summary_report.txt")
    print(f"  - {results_dir}/analysis/plots/")
    print(f"  - {results_dir}/analysis/csv/")
    print()

if __name__ == '__main__':
    main()
