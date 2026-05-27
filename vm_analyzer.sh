#!/bin/bash

################################################################################
# Virtual Machine Analyzer - CPU and Memory Analysis
# 
# Description: Analyzes virtual machines based on CPU and memory usage
# Author: VM Analysis Tool
# Usage: ./vm_analyzer.sh [options]
################################################################################

set -euo pipefail

# Color codes for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Default values
THRESHOLD_CPU=80
THRESHOLD_MEMORY=85
VERBOSE=false
OUTPUT_FILE=""
WATCH_MODE=false
INTERVAL=5

################################################################################
# FUNCTIONS
################################################################################

# Print help message
print_help() {
    cat << EOF
${BLUE}Virtual Machine Analyzer${NC}

${BLUE}Usage:${NC}
    ./vm_analyzer.sh [options]

${BLUE}Options:${NC}
    -c, --cpu-threshold NUM         CPU usage threshold percentage (default: 80)
    -m, --mem-threshold NUM         Memory usage threshold percentage (default: 85)
    -o, --output FILE               Output results to file
    -v, --verbose                   Enable verbose output
    -w, --watch                     Watch mode (continuous monitoring)
    -i, --interval NUM              Interval for watch mode in seconds (default: 5)
    -h, --help                      Display this help message

${BLUE}Examples:${NC}
    # Basic analysis
    ./vm_analyzer.sh

    # Custom thresholds
    ./vm_analyzer.sh -c 70 -m 80

    # Save to file
    ./vm_analyzer.sh -o vm_report.txt

    # Watch mode with verbose output
    ./vm_analyzer.sh -w -v -i 3

EOF
}

# Print colored output
print_status() {
    local status=$1
    local message=$2
    
    case $status in
        "success")
            echo -e "${GREEN}[✓]${NC} $message"
            ;;
        "error")
            echo -e "${RED}[✗]${NC} $message"
            ;;
        "warning")
            echo -e "${YELLOW}[!]${NC} $message"
            ;;
        "info")
            echo -e "${BLUE}[i]${NC} $message"
            ;;
    esac
}

# Check if running on Linux
check_system() {
    if [[ "$OSTYPE" != "linux-gnu"* ]]; then
        print_status "error" "This script requires Linux. Detected: $OSTYPE"
        exit 1
    fi
    print_status "success" "Running on Linux system"
}

# Get CPU information
get_cpu_info() {
    local cpu_count=$(nproc 2>/dev/null || echo "1")
    local cpu_usage=$(top -bn1 | grep "Cpu(s)" | sed "s/.*, *\([0-9.]*\)%* id.*/\1/" | awk '{print 100 - $1}' 2>/dev/null || echo "N/A")
    
    echo "CPU_COUNT:$cpu_count"
    echo "CPU_USAGE:$cpu_usage"
}

# Get memory information
get_memory_info() {
    if [[ -f /proc/meminfo ]]; then
        local mem_total=$(grep MemTotal /proc/meminfo | awk '{print $2}')
        local mem_available=$(grep MemAvailable /proc/meminfo | awk '{print $2}')
        local mem_used=$((mem_total - mem_available))
        local mem_percent=$(awk "BEGIN {printf \"%.2f\", ($mem_used / $mem_total) * 100}")
        
        echo "MEM_TOTAL:$mem_total"
        echo "MEM_USED:$mem_used"
        echo "MEM_AVAILABLE:$mem_available"
        echo "MEM_PERCENT:$mem_percent"
    else
        echo "MEM_TOTAL:N/A"
        echo "MEM_USED:N/A"
        echo "MEM_AVAILABLE:N/A"
        echo "MEM_PERCENT:N/A"
    fi
}

# Format bytes to human readable format
format_bytes() {
    local bytes=$1
    if [[ "$bytes" == "N/A" ]]; then
        echo "N/A"
        return
    fi
    
    bytes=$((bytes * 1024)) # Convert from KB to bytes
    
    if (( bytes > 1024*1024*1024 )); then
        echo "$(awk "BEGIN {printf \"%.2f\", $bytes / (1024*1024*1024)}")GB"
    elif (( bytes > 1024*1024 )); then
        echo "$(awk "BEGIN {printf \"%.2f\", $bytes / (1024*1024)}")MB"
    else
        echo "$(awk "BEGIN {printf \"%.2f\", $bytes / 1024}")KB"
    fi
}

# Get disk information
get_disk_info() {
    local disk_info=$(df -h / | tail -1)
    echo "$disk_info"
}

# Get load average
get_load_average() {
    local load=$(uptime | awk -F'load average:' '{print $2}')
    echo "$load"
}

# Get process information
get_process_info() {
    echo "=== Top CPU Consuming Processes ==="
    ps aux --sort=-%cpu | head -6 | awk '{printf "%-8s %-8s %-6s %-40s\n", $1, $2, $3, $11}'
    
    echo ""
    echo "=== Top Memory Consuming Processes ==="
    ps aux --sort=-%mem | head -6 | awk '{printf "%-8s %-8s %-6s %-40s\n", $1, $2, $4, $11}'
}

# Analyze virtual machines (if virtualization is present)
analyze_virtual_machines() {
    echo ""
    echo "=== Virtual Machine Detection ==="
    
    local vm_detected=false
    
    # Check for common virtualization indicators
    if [[ -f /proc/cpuinfo ]] && grep -q "hypervisor" /proc/cpuinfo; then
        print_status "info" "Hypervisor detected in CPU info"
        vm_detected=true
    fi
    
    if [[ -d /sys/hypervisor ]] && [[ -n "$(ls -A /sys/hypervisor 2>/dev/null)" ]]; then
        print_status "info" "Hypervisor sys interface detected"
        vm_detected=true
    fi
    
    # Check for QEMU
    if grep -q "QEMU" /proc/cpuinfo 2>/dev/null; then
        print_status "info" "QEMU virtualization detected"
    fi
    
    # Check for VMware
    if grep -q "VMware" /proc/cpuinfo 2>/dev/null; then
        print_status "info" "VMware virtualization detected"
    fi
    
    # Check for KVM
    if [[ -e /dev/kvm ]]; then
        print_status "info" "KVM virtualization available"
    fi
    
    if [[ "$vm_detected" == false ]]; then
        print_status "warning" "No hypervisor or virtualization detected"
    fi
}

# Check thresholds and alert
check_thresholds() {
    local cpu_usage=$1
    local mem_percent=$2
    
    echo ""
    echo "=== Threshold Analysis ==="
    
    if [[ "$cpu_usage" != "N/A" ]]; then
        local cpu_numeric=$(echo "$cpu_usage" | cut -d'.' -f1)
        if (( ${cpu_numeric%.*} >= THRESHOLD_CPU )); then
            print_status "warning" "CPU usage (${cpu_usage}%) exceeds threshold (${THRESHOLD_CPU}%)"
        else
            print_status "success" "CPU usage (${cpu_usage}%) within acceptable range"
        fi
    fi
    
    if [[ "$mem_percent" != "N/A" ]]; then
        local mem_numeric=$(echo "$mem_percent" | cut -d'.' -f1)
        if (( ${mem_numeric%.*} >= THRESHOLD_MEMORY )); then
            print_status "warning" "Memory usage (${mem_percent}%) exceeds threshold (${THRESHOLD_MEMORY}%)"
        else
            print_status "success" "Memory usage (${mem_percent}%) within acceptable range"
        fi
    fi
}

# Main analysis function
analyze() {
    clear
    
    echo -e "${BLUE}╔══════════════════��═════════════════════════════════════════╗${NC}"
    echo -e "${BLUE}║         Virtual Machine Resource Analysis Report            ║${NC}"
    echo -e "${BLUE}║                 $(date '+%Y-%m-%d %H:%M:%S')                  ║${NC}"
    echo -e "${BLUE}╚════════════════════════════════════════════════════════════╝${NC}"
    echo ""
    
    check_system
    
    # Get system information
    echo ""
    echo "=== System Information ==="
    echo "Hostname: $(hostname)"
    echo "Uptime: $(uptime -p 2>/dev/null || uptime)"
    echo "Kernel: $(uname -r)"
    
    # CPU Analysis
    echo ""
    echo "=== CPU Analysis ==="
    local cpu_info=$(get_cpu_info)
    local cpu_count=$(echo "$cpu_info" | grep "CPU_COUNT" | cut -d':' -f2)
    local cpu_usage=$(echo "$cpu_info" | grep "CPU_USAGE" | cut -d':' -f2)
    
    echo "CPU Cores: $cpu_count"
    echo "CPU Usage: ${cpu_usage}%"
    
    # Load Average
    echo "Load Average: $(get_load_average)"
    
    # Memory Analysis
    echo ""
    echo "=== Memory Analysis ==="
    local mem_info=$(get_memory_info)
    local mem_total=$(echo "$mem_info" | grep "MEM_TOTAL" | cut -d':' -f2)
    local mem_used=$(echo "$mem_info" | grep "MEM_USED" | cut -d':' -f2)
    local mem_available=$(echo "$mem_info" | grep "MEM_AVAILABLE" | cut -d':' -f2)
    local mem_percent=$(echo "$mem_info" | grep "MEM_PERCENT" | cut -d':' -f2)
    
    echo "Total Memory: $(format_bytes $mem_total)"
    echo "Used Memory: $(format_bytes $mem_used)"
    echo "Available Memory: $(format_bytes $mem_available)"
    echo "Memory Usage: ${mem_percent}%"
    
    # Disk Analysis
    echo ""
    echo "=== Disk Analysis ==="
    echo "Root Filesystem:"
    get_disk_info | awk '{printf "  %-20s %-20s %-20s %-10s\n", $1, $2, $3, $5}'
    
    # Process Analysis
    echo ""
    if [[ "$VERBOSE" == true ]]; then
        get_process_info
    fi
    
    # Virtualization Analysis
    analyze_virtual_machines
    
    # Threshold Check
    check_thresholds "$cpu_usage" "$mem_percent"
    
    echo ""
    echo -e "${BLUE}═══════════════════════════════════════════════════════════${NC}"
}

# Watch mode function
watch_analysis() {
    while true; do
        analyze
        
        if [[ "$WATCH_MODE" == true ]]; then
            echo ""
            echo -e "${BLUE}Next analysis in ${INTERVAL} seconds (Press Ctrl+C to stop)${NC}"
            sleep "$INTERVAL"
        else
            break
        fi
    done
}

# Save output to file
save_output() {
    if [[ -n "$OUTPUT_FILE" ]]; then
        {
            analyze
        } > "$OUTPUT_FILE" 2>&1
        print_status "success" "Analysis saved to $OUTPUT_FILE"
    fi
}

################################################################################
# MAIN
################################################################################

# Parse command line arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        -c|--cpu-threshold)
            THRESHOLD_CPU="$2"
            shift 2
            ;;
        -m|--mem-threshold)
            THRESHOLD_MEMORY="$2"
            shift 2
            ;;
        -o|--output)
            OUTPUT_FILE="$2"
            shift 2
            ;;
        -v|--verbose)
            VERBOSE=true
            shift
            ;;
        -w|--watch)
            WATCH_MODE=true
            shift
            ;;
        -i|--interval)
            INTERVAL="$2"
            shift 2
            ;;
        -h|--help)
            print_help
            exit 0
            ;;
        *)
            echo "Unknown option: $1"
            print_help
            exit 1
            ;;
    esac
done

# Run analysis
if [[ -n "$OUTPUT_FILE" ]]; then
    save_output
else
    watch_analysis
fi
