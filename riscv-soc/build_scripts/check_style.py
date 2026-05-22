#!/usr/bin/env python3
"""
SystemVerilog Code Style Checker
Checks adherence to project coding guidelines defined in rtl/claude.md
"""

import sys
import re
import os
from pathlib import Path

class StyleChecker:
    def __init__(self):
        self.errors = []
        self.warnings = []

    def check_file(self, filepath):
        """Check a single SystemVerilog file"""
        print(f"Checking {filepath}...")

        with open(filepath, 'r', encoding='utf-8') as f:
            lines = f.readlines()

        self.check_indentation(filepath, lines)
        self.check_naming(filepath, lines)
        self.check_header(filepath, lines)
        self.check_line_length(filepath, lines)

    def check_indentation(self, filepath, lines):
        """Check for proper indentation (4 spaces, no tabs)"""
        for i, line in enumerate(lines, 1):
            if '\t' in line:
                self.errors.append(f"{filepath}:{i}: Tab character found, use 4 spaces")

    def check_naming(self, filepath, lines):
        """Check naming conventions"""
        for i, line in enumerate(lines, 1):
            # Check for module names
            module_match = re.match(r'\s*module\s+([A-Za-z_][A-Za-z0-9_]*)', line)
            if module_match:
                module_name = module_match.group(1)
                if not module_name.islower() and '_' in module_name:
                    self.warnings.append(
                        f"{filepath}:{i}: Module name '{module_name}' should use lowercase with underscores"
                    )

            # Check for parameter naming
            param_match = re.match(r'\s*parameter\s+(?:int\s+)?([A-Za-z_][A-Za-z0-9_]*)', line)
            if param_match:
                param_name = param_match.group(1)
                if not param_name.isupper():
                    self.warnings.append(
                        f"{filepath}:{i}: Parameter '{param_name}' should be UPPERCASE"
                    )

    def check_header(self, filepath, lines):
        """Check for proper file header comment"""
        if len(lines) < 3:
            self.warnings.append(f"{filepath}: File should have a header comment block")
            return

        # Check if first few lines contain comment block
        has_header = False
        for line in lines[:10]:
            if '=' * 10 in line or 'Description' in line:
                has_header = True
                break

        if not has_header:
            self.warnings.append(f"{filepath}: File should have a descriptive header comment")

    def check_line_length(self, filepath, lines):
        """Check line length (recommended max 100 chars)"""
        for i, line in enumerate(lines, 1):
            # Remove trailing newline for accurate count
            line_len = len(line.rstrip('\n'))
            if line_len > 120:
                self.warnings.append(
                    f"{filepath}:{i}: Line too long ({line_len} > 120 chars)"
                )

    def print_summary(self):
        """Print summary of all issues found"""
        print("\n" + "="*70)
        print("STYLE CHECK SUMMARY")
        print("="*70)

        if self.errors:
            print(f"\n❌ ERRORS ({len(self.errors)}):")
            for error in self.errors:
                print(f"  {error}")

        if self.warnings:
            print(f"\n⚠️  WARNINGS ({len(self.warnings)}):")
            for warning in self.warnings:
                print(f"  {warning}")

        if not self.errors and not self.warnings:
            print("\n✓ All style checks passed!")

        print("="*70)

        return len(self.errors)

def main():
    if len(sys.argv) < 2:
        print("Usage: check_style.py <directory>")
        sys.exit(1)

    directory = Path(sys.argv[1])

    if not directory.exists():
        print(f"Error: Directory {directory} does not exist")
        sys.exit(1)

    checker = StyleChecker()

    # Find all .sv files
    sv_files = list(directory.glob("**/*.sv"))

    if not sv_files:
        print(f"No .sv files found in {directory}")
        sys.exit(0)

    print(f"Found {len(sv_files)} SystemVerilog files to check\n")

    for sv_file in sv_files:
        checker.check_file(sv_file)

    error_count = checker.print_summary()

    # Exit with error code if there are errors
    sys.exit(min(error_count, 1))

if __name__ == "__main__":
    main()
