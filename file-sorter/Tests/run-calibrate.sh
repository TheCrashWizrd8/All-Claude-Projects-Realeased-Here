#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
S=MacFileSorter
cp Tests/calibrate.swift build/main.swift
xcrun swiftc -O -o build/calibrate $S/FileMetadata.swift $S/Learning.swift $S/FileSorter.swift $S/FileIndex.swift $S/SubjectClassifier.swift $S/SchoolYears.swift $S/Course.swift $S/HSC.swift $S/Matching.swift $S/DocumentDates.swift build/main.swift
./build/calibrate
