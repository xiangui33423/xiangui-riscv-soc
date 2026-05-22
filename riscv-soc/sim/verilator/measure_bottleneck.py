#!/usr/bin/env python3
"""
Performance Bottleneck Measurement Script
Runs multiple benchmarks and analyzes CPU stalls
"""

import subprocess
import re
import sys
import json
from pathlib import Path
from collections import defaultdict
import statistics

# Benchmark configurations
BENCHMARKS = [
    ("fib", "Fibonacci"),
    ("qsort", "QuickSort"),
    ("sieve", "Sieve of Eratosthenes"),
    ("queen", "N-Queens"),
    ("md5", "MD5 Hash"),
    ("bf", "Brainf*ck"),
    ("ssort", "Shell Sort"),
    ("dinic", "Dinic Max Flow"),
    ("15pz", "15-Puzzle"),
]

CACHE_CONFIGS = [
    {"name": "no-cache", "icache": 0, "dcache": 0},
    {"name": "default", "icache": 1, "dcache": 1, "size": 4096, "ways": 1, "line": 32},
    {"name": "large-cache", "icache": 1, "dcache": 1, "size": 8192, "ways": 2, "line": 32},
]

class PerfMetrics:
    def __init__(self):
        self.cycles = 0
        self.instructions = 0
        self.icache_stall = 0
        self.dcache_stall = 0
        self.data_stall = 0
        self.ctrl_flush = 0

    def calculate_ipc(self):
        if self.cycles == 0:
            return 0
        return self.instructions / self.cycles

    def calculate_total_stall(self):
        return self.icache_stall + self.dcache_stall + self.data_stall + self.ctrl_flush

    def calculate_stall_percentage(self):
        if self.cycles == 0:
            return 0
        return (self.calculate_total_stall() / self.cycles) * 100

    def to_dict(self):
        return {
            "cycles": self.cycles,
            "instructions": self.instructions,
            "ipc": self.calculate_ipc(),
            "icache_stall": self.icache_stall,
            "dcache_stall": self.dcache_stall,
            "data_stall": self.data_stall,
            "ctrl_flush": self.ctrl_flush,
            "total_stall": self.calculate_total_stall(),
            "stall_percentage": self.calculate_stall_percentage(),
        }

def parse_simulation_output(output):
    """Parse performance metrics from simulation output"""
    metrics = PerfMetrics()

    # Pattern: cycles=123 insts=456 IPC=0.78 icache_stall=10 dcache_stall=20 data_stall=5 ctrl_flush=2
    pattern = r'cycles=(\d+)\s+insts=(\d+)\s+IPC=\d+\.\d+\s+icache_stall=(\d+)\s+dcache_stall=(\d+)\s+data_stall=(\d+)\s+ctrl_flush=(\d+)'
    match = re.search(pattern, output)

    if match:
        metrics.cycles = int(match.group(1))
        metrics.instructions = int(match.group(2))
        metrics.icache_stall = int(match.group(3))
        metrics.dcache_stall = int(match.group(4))
        metrics.data_stall = int(match.group(5))
        metrics.ctrl_flush = int(match.group(6))
        return metrics

    # If detailed pattern not found, try to find at least cycles and insts
    cycles_match = re.search(r'cycles=(\d+)', output)
    insts_match = re.search(r'insts=(\d+)', output)

    if cycles_match and insts_match:
        metrics.cycles = int(cycles_match.group(1))
        metrics.instructions = int(insts_match.group(1))
        return metrics

    return None

def run_benchmark(workload, cache_config, makefile_dir):
    """Run a single benchmark and return metrics"""
    print(f"  Testing {workload}...", end=" ", flush=True)

    # Build make command
    make_cmd = ["make", "-C", makefile_dir, "run", f"WORKLOAD={workload}"]

    # Add cache parameters
    if cache_config["icache"] == 0:
        make_cmd.append("CPU_ENABLE_ICACHE=0")
        make_cmd.append("CPU_ENABLE_DCACHE=0")
    else:
        make_cmd.append(f"CPU_CACHE_SIZE={cache_config['size']}")
        make_cmd.append(f"CPU_CACHE_WAYS={cache_config['ways']}")
        make_cmd.append(f"CPU_CACHE_LINE={cache_config['line']}")

    try:
        result = subprocess.run(
            make_cmd,
            capture_output=True,
            text=True,
            timeout=300
        )

        output = result.stdout + result.stderr
        metrics = parse_simulation_output(output)

        if metrics:
            print(f"✓ IPC={metrics.calculate_ipc():.2f}")
            return metrics
        else:
            print("✗ (Failed to parse metrics)")
            return None

    except subprocess.TimeoutExpired:
        print("✗ (Timeout)")
        return None
    except Exception as e:
        print(f"✗ ({str(e)})")
        return None

def print_table_header(title, columns):
    """Print a formatted table header"""
    print(f"\n{'='*100}")
    print(f"{title:^100}")
    print(f"{'='*100}")

    col_widths = []
    for col in columns:
        col_widths.append(max(len(col), 12))

    header = ""
    for col, width in zip(columns, col_widths):
        header += f"{col:{width}} "
    print(header)
    print("-" * 100)
    return col_widths

def print_metrics_row(metrics, col_widths, format_spec=None):
    """Print a row of metrics"""
    if format_spec is None:
        format_spec = [
            ("ipc", ".2f"),
            ("cycles", "d"),
            ("instructions", "d"),
            ("icache_stall", "d"),
            ("dcache_stall", "d"),
            ("data_stall", "d"),
            ("ctrl_flush", "d"),
            ("stall_percentage", ".1f"),
        ]

    row = ""
    d = metrics.to_dict() if hasattr(metrics, 'to_dict') else metrics
    for (key, fmt), width in zip(format_spec, col_widths):
        val = d.get(key, 0)
        row += f"{val:{width}{fmt}} "
    print(row)

def main():
    makefile_dir = Path(__file__).parent
    results = defaultdict(dict)

    print("RISC-V CPU Performance Bottleneck Measurement")
    print("=" * 100)

    # Test each cache configuration
    for cache_config in CACHE_CONFIGS:
        print(f"\n\nTesting Cache Configuration: {cache_config['name']}")
        print("-" * 50)

        if cache_config["icache"] == 0:
            print("Cache: DISABLED (direct memory access)")
        else:
            print(f"Cache: ICache/DCache {cache_config['size']}B {cache_config['ways']}-way {cache_config['line']}B line")

        config_results = {}

        for workload, workload_name in BENCHMARKS:
            metrics = run_benchmark(workload, cache_config, str(makefile_dir))
            if metrics:
                config_results[workload] = metrics
                results[cache_config["name"]][workload] = metrics

        # Print summary table for this config
        if config_results:
            columns = ["Benchmark", "IPC", "Cycles", "Instructions",
                      "ICache Stall", "DCache Stall", "Data Stall",
                      "Ctrl Flush", "Stall %"]
            col_widths = print_table_header(f"Results - {cache_config['name']}", columns)

            for workload, workload_name in BENCHMARKS:
                if workload in config_results:
                    row_data = [workload_name]
                    metrics = config_results[workload]
                    d = metrics.to_dict()
                    row_data.extend([
                        d["ipc"],
                        d["cycles"],
                        d["instructions"],
                        d["icache_stall"],
                        d["dcache_stall"],
                        d["data_stall"],
                        d["ctrl_flush"],
                        d["stall_percentage"],
                    ])

                    # Print row
                    row = ""
                    for (val, width) in zip(row_data, col_widths):
                        if isinstance(val, float):
                            row += f"{val:>{width}.2f} "
                        else:
                            row += f"{val:>{width}} "
                    print(row)

    # Bottleneck Analysis
    print("\n\n" + "=" * 100)
    print("BOTTLENECK ANALYSIS")
    print("=" * 100)

    if "default" in results:
        print("\nFor Default Cache Configuration (4KB 1-way):")
        print("-" * 50)

        stall_stats = defaultdict(list)
        ipc_stats = []

        for workload, metrics in results["default"].items():
            d = metrics.to_dict()
            ipc_stats.append(d["ipc"])

            total_stall = d["total_stall"]
            if total_stall > 0:
                stall_stats["icache_percent"].append(100 * d["icache_stall"] / total_stall)
                stall_stats["dcache_percent"].append(100 * d["dcache_stall"] / total_stall)
                stall_stats["data_percent"].append(100 * d["data_stall"] / total_stall)
                stall_stats["ctrl_percent"].append(100 * d["ctrl_flush"] / total_stall)

        if ipc_stats:
            avg_ipc = statistics.mean(ipc_stats)
            min_ipc = min(ipc_stats)
            max_ipc = max(ipc_stats)
            print(f"Average IPC: {avg_ipc:.3f} (min: {min_ipc:.3f}, max: {max_ipc:.3f})")
            print(f"IPC Loss: {1.0 - avg_ipc:.3f} ({(1.0 - avg_ipc)*100:.1f}%)")

        if stall_stats["icache_percent"]:
            print(f"\nStall Distribution (% of total stalls):")
            print(f"  ICache stall:  {statistics.mean(stall_stats['icache_percent']):>6.1f}%")
            print(f"  DCache stall:  {statistics.mean(stall_stats['dcache_percent']):>6.1f}%")
            print(f"  Data stall:    {statistics.mean(stall_stats['data_percent']):>6.1f}%")
            print(f"  Ctrl flush:    {statistics.mean(stall_stats['ctrl_percent']):>6.1f}%")

        # Find worst cases
        print(f"\nWorst Cases:")
        worst_dcache = min(
            [(w, results["default"][w].to_dict()["dcache_stall"]) for w in results["default"]],
            key=lambda x: x[1], default=(None, 0)
        )
        if worst_dcache[0]:
            print(f"  DCache stall: {worst_dcache[0]} ({worst_dcache[1]} cycles)")

        worst_ctrl = min(
            [(w, results["default"][w].to_dict()["ctrl_flush"]) for w in results["default"]],
            key=lambda x: x[1], default=(None, 0)
        )
        if worst_ctrl[0]:
            print(f"  Ctrl flush:   {worst_ctrl[0]} ({worst_ctrl[1]} cycles)")

if __name__ == "__main__":
    main()
