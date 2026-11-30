#!/bin/bash
# Accuracy check. ./Tests/run-eval.sh            -> topic words only
#                 ./Tests/run-eval.sh qwen2.5:3b -> topics + local AI via Ollama
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/eval
S=MacFileSorter
cp Tests/eval.swift build/eval/main.swift
xcrun swiftc -O -o build/eval/eval \
  $S/FileSorter.swift $S/FileIndex.swift $S/FileMetadata.swift $S/Learning.swift $S/SubjectClassifier.swift \
  $S/TextExtractor.swift $S/SchoolYears.swift $S/Course.swift $S/HSC.swift $S/Matching.swift $S/DocumentDates.swift build/eval/main.swift
./build/eval/eval "$@"
