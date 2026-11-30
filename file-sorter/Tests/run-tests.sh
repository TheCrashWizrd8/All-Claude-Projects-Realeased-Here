#!/bin/bash
# Compiles the app's non-UI code together with Tests/main.swift and runs it.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
S=MacFileSorter
xcrun swiftc -O -o build/logic-tests \
  $S/FileSorter.swift $S/FileIndex.swift $S/FileMetadata.swift $S/Learning.swift \
  $S/SubjectClassifier.swift $S/TextExtractor.swift $S/SchoolYears.swift $S/Course.swift $S/HSC.swift $S/Matching.swift \
  $S/DocumentDates.swift $S/Duplicates.swift Tests/main.swift
./build/logic-tests
