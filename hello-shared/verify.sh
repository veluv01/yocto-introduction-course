#!/usr/bin/env bash
set -euo pipefail

export CROSS_COMPILE="${CROSS_COMPILE:-aarch64-linux-gnu-}"
READELF="${CROSS_COMPILE}readelf"

for required_file in Makefile main.c message.c message.h; do
    if [[ ! -f "$required_file" ]]; then
        printf 'FAIL: missing required source file: %s\n' "$required_file" >&2
        exit 1
    fi
done

make clean
for artifact in hello libmessage.so main.o message.o; do
    if [[ -e "$artifact" ]]; then
        printf 'FAIL: make clean left %s behind\n' "$artifact" >&2
        exit 1
    fi
done

make

hello_file="$(file -b hello)"
library_file="$(file -b libmessage.so)"
printf 'hello: %s\nlibmessage.so: %s\n' "$hello_file" "$library_file"
[[ "$hello_file" == *"ELF 64-bit"* && "$hello_file" == *"ARM aarch64"* ]]
[[ "$library_file" == *"ELF 64-bit"* && "$library_file" == *"ARM aarch64"* && "$library_file" == *"shared object"* ]]

hello_dynamic="$("$READELF" -d hello)"
library_dynamic="$("$READELF" -d libmessage.so)"
[[ "$hello_dynamic" == *"Shared library: [libmessage.so]"* ]]
[[ "$hello_dynamic" == *'[$ORIGIN]'* ]]
[[ "$library_dynamic" == *"Shared library: [libc.so.6]"* ]]

hello_symbols="$("$READELF" --dyn-syms --wide hello)"
library_symbols="$("$READELF" --dyn-syms --wide libmessage.so)"
grep -E 'UND[[:space:]]+print_message([[:space:]]|$)' <<<"$hello_symbols" >/dev/null
grep -E 'DEFAULT[[:space:]]+[0-9]+[[:space:]]+print_message([[:space:]]|$)' <<<"$library_symbols" >/dev/null
grep -E 'UND[[:space:]]+puts(@|[[:space:]]|$)' <<<"$library_symbols" >/dev/null

# Both objects and both final artifacts must be rebuilt after the header changes.
main_before="$(stat -c %y main.o)"
message_before="$(stat -c %y message.o)"
hello_before="$(stat -c %y hello)"
library_before="$(stat -c %y libmessage.so)"
sleep 0.1
touch message.h
make >/dev/null

for artifact in main.o message.o hello libmessage.so; do
    case "$artifact" in
        main.o) before="$main_before" ;;
        message.o) before="$message_before" ;;
        hello) before="$hello_before" ;;
        libmessage.so) before="$library_before" ;;
    esac
    after="$(stat -c %y "$artifact")"
    if [[ "$after" == "$before" ]]; then
        printf 'FAIL: header change did not rebuild %s\n' "$artifact" >&2
        exit 1
    fi
done

printf 'PASS: clean build, AArch64 architecture, dynamic linkage, symbols, RUNPATH, and header dependencies verified.\n'
