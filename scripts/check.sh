#!/usr/bin/env bash
# Compile the two LaTeX assets and fail on any error, overfull/underfull box,
# undefined reference, headheight warning, missing output, or non-zero exit code.
#
#   bash scripts/check.sh                 # use xelatex from PATH
#   XELATEX=/path/to/xelatex bash scripts/check.sh

set -euo pipefail

XELATEX="${XELATEX:-xelatex}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/nku-physics-report-check.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

TARGETS=(
  "report-template:assets/latex/report-template.tex"
  "figure-snippets:assets/latex/figure-snippets.tex"
)

failed=0

for entry in "${TARGETS[@]}"; do
  name="${entry%%:*}"
  rel="${entry#*:}"
  src="$ROOT/$rel"

  if [[ ! -f "$src" ]]; then
    echo "MISSING  $rel"
    failed=$((failed + 1))
    continue
  fi

  dir="$WORK/$name"
  mkdir -p "$dir"
  cp "$src" "$dir/main.tex"

  pass_ok=1
  for pass in 1 2; do
    if ! (cd "$dir" && "$XELATEX" -interaction=nonstopmode -halt-on-error main.tex > "$dir/pass${pass}.out" 2>&1); then
      echo "FAIL     $name  (xelatex pass $pass failed)"
      tail -n 10 "$dir/pass${pass}.out" | sed 's/^/         /'
      pass_ok=0
      break
    fi
  done

  if [[ "$pass_ok" -eq 0 ]]; then
    failed=$((failed + 1))
    continue
  fi

  if [[ ! -f "$dir/main.pdf" || ! -f "$dir/main.log" ]]; then
    echo "FAIL     $name  (missing PDF or log)"
    failed=$((failed + 1))
    continue
  fi

  output_line="$(grep -m1 -E 'Output written on .*\([0-9]+ page' "$dir/main.log" || true)"
  if [[ -z "$output_line" ]]; then
    echo "FAIL     $name  (no 'Output written' line in log)"
    failed=$((failed + 1))
    continue
  fi

  pages="$(echo "$output_line" | sed -E 's/.*\(([0-9]+) page.*/\1/')"
  issues="$(grep -E '^!|Overfull|Underfull|undefined|headheight is too small' "$dir/main.log" || true)"

  if [[ -n "$issues" ]]; then
    count="$(printf '%s\n' "$issues" | wc -l | tr -d ' ')"
    echo "FAIL     $name  ($count issue(s))"
    printf '%s\n' "$issues" | head -n 10 | sed 's/^/         /'
    failed=$((failed + 1))
  else
    echo "OK       $name  ($pages pages)"
  fi
done

if [[ "$failed" -gt 0 ]]; then
  echo "$failed target(s) failed"
  exit 1
fi

echo "all targets compiled cleanly"
