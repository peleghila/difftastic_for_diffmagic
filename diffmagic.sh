#!/bin/bash

# Get the directory where this script is located
BASE_PATH="$(cd "$(dirname "$0")" && pwd)"

echo "▶ Running diffmagic(target/release/difft) - Processing files in parallel"

# Create a temporary directory for per-file results
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

# Collect sorted list of files to process
mapfile -t files < <(find "$BASE_PATH/Files/lhs" -name "*.java" -type f | sort)

# Number of parallel jobs — cap at 4 to avoid OOM kills from difft's memory usage.
# Override with DIFFMAGIC_JOBS environment variable if needed.
MAX_CORES="$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 4)"
JOBS="${DIFFMAGIC_JOBS:-$(( MAX_CORES < 4 ? MAX_CORES : 4 ))}"
echo "  Using $JOBS parallel jobs"

# Launch difft in parallel, each writing to its own temp file
running=0
idx=0
for lhs_file in "${files[@]}"; do
    rel_path="${lhs_file#$BASE_PATH/Files/lhs/}"
    rhs_file="$BASE_PATH/Files/rhs/$rel_path"

    if [ -f "$rhs_file" ]; then
        # Zero-padded index to preserve sort order in temp filenames
        out_file="$(printf '%s/%06d' "$TMP_DIR" "$idx")"
        (
            "$BASE_PATH/target/release/difft" --width 200 "$lhs_file" "$rhs_file" > "$out_file" 2>&1
        ) &
        echo "Processing: $rel_path"
        idx=$((idx + 1))
        running=$((running + 1))

        # Throttle: wait for one job to finish before launching another
        if (( running >= JOBS )); then
            wait -n
            running=$((running - 1))
        fi
    fi
done

# Wait for all remaining background jobs
wait

# Concatenate results in order, with separators
> "$BASE_PATH/Files/result.txt"
for out_file in "$TMP_DIR"/*; do
    [ -f "$out_file" ] || continue
    cat "$out_file" >> "$BASE_PATH/Files/result.txt"
    printf '\n==========================================\n\n' >> "$BASE_PATH/Files/result.txt"
done

echo "✅ Saved to $BASE_PATH/Files/result.txt"

# echo
# echo "▶ Running expected(bin/release/difft)"
# "$BASE_PATH/bin/release/difft" --width 200 "$BASE_PATH/Files/lhs" "$BASE_PATH/Files/rhs" > "$BASE_PATH/Files/expected.txt"
# echo "✅ Saved to $BASE_PATH/Files/expected.txt"