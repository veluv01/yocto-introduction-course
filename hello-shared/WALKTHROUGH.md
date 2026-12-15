# Detailed walkthrough: cross-compiled C application and shared library

## 1. What the project demonstrates

This project separates a tiny program into two binary artifacts:

- `hello` contains `main()` and calls `print_message()`.
- `libmessage.so` contains the implementation of `print_message()`.

The executable does not contain a copy of `message.o`. At build time, the linker checks that the shared library exports `print_message` and records a dependency on that library. At runtime, the dynamic loader locates and loads the library before resolving the function call.

The submitted directory contains the four required source/build files, the two compiled artifacts, and evidence files:

    hello-shared/
    ├── Makefile
    ├── main.c
    ├── message.c
    ├── message.h
    ├── hello
    ├── libmessage.so
    ├── build.log
    ├── commands.txt
    ├── file-output.txt
    ├── readelf-verification.txt
    ├── notes.md
    ├── optional-target.log
    ├── verify.sh
    └── WALKTHROUGH.md

`main.o` and `message.o` are also present because they are normal intermediate build products. `make clean` removes them along with both final artifacts.

## 2. Source-file responsibilities

### `message.h`

The header declares the public interface:

    void print_message(void);

The `(void)` parameter list explicitly says that the function takes no arguments. The include guard prevents duplicate declarations if a source includes the header more than once indirectly.

### `message.c`

The implementation includes its own header, so the compiler checks that the definition matches the declaration. It then includes `<stdio.h>` for `puts` and calls:

    puts("Hello from a shared library!");

`puts` writes the supplied string followed by a newline to standard output. Consequently, the output is exactly one line:

    Hello from a shared library!

### `main.c`

`main.c` includes `message.h`, calls `print_message()` exactly once, and returns `0`. Returning zero from `main` reports successful termination. There is no `printf`, `puts`, or message string in `main.c`, so the application cannot bypass the library.

## 3. Toolchain selection

The Makefile contains:

    CROSS_COMPILE ?=
    CC := $(CROSS_COMPILE)gcc

Running:

    export CROSS_COMPILE=aarch64-linux-gnu-
    make

makes `CC` expand to `aarch64-linux-gnu-gcc`. A Bootlin toolchain can instead be selected without editing any rule:

    export CROSS_COMPILE=aarch64-linux-
    make

Leaving `CROSS_COMPILE` empty selects the host `gcc`, which is useful for understanding the Makefile but would not satisfy the AArch64 submission on an x86_64 host. The submitted log explicitly prints the selected prefix and compiler version to remove ambiguity.

Cross-compilation involves two different environments:

- The build environment is where the compiler and Make run.
- The target environment is where `hello` is intended to run.

The target here is 64-bit ARM Linux. The prefix is important not only for GCC but also for binutils: `aarch64-linux-gnu-readelf` understands the target ELF files and is used throughout the verification.

## 4. How the Makefile builds everything

The default target is `all`, and it requires both `hello` and `libmessage.so`.

### Step A: compile the application object

    aarch64-linux-gnu-gcc -std=c11 -O2 -Wall -Wextra -Wpedantic -c -o main.o main.c

The `-c` option stops after compilation, producing an object rather than an executable. At this point, `main.o` has an unresolved reference to `print_message`; that is expected.

The rule lists both `main.c` and `message.h` as prerequisites. Therefore, editing either one causes Make to recompile `main.o`.

### Step B: compile the shared-library object as PIC

    aarch64-linux-gnu-gcc -std=c11 -O2 -Wall -Wextra -Wpedantic -fPIC -c -o message.o message.c

`-fPIC` means “generate position-independent code.” A shared object does not have one guaranteed virtual load address across processes. PIC allows its code to use PC-relative accesses and dynamic relocation data rather than depending on a fixed absolute address. This is the normal compilation mode for shared-library objects and supports reusable libraries and address-space layout randomization.

The rule depends on `message.c` and `message.h`, so either change rebuilds `message.o`. Because `libmessage.so` depends on `message.o`, it is then relinked automatically.

### Step C: link the shared library

    aarch64-linux-gnu-gcc -shared -Wl,-soname,libmessage.so -o libmessage.so message.o

`-shared` tells the linker to create an ELF shared object rather than an executable. The `lib` prefix and `.so` suffix follow the Unix library naming convention.

The SONAME option records `libmessage.so` as the library's shared-object name. When another binary links against it, that name can be recorded as the dependency to request at runtime.

The compiler driver is used for linking instead of invoking `ld` directly. This lets GCC supply the correct target linker, startup-related settings where applicable, and default C-library linkage.

### Step D: link the executable against the library by name

    aarch64-linux-gnu-gcc -o hello main.o -L. -lmessage -Wl,-rpath,'$ORIGIN'

The two link-time library arguments have distinct jobs:

- `-L.` adds the current project directory to the build-time library search path.
- `-lmessage` asks the linker for `libmessage.so` (or, in other situations, a static `libmessage.a` if that is what is available and selected).

Here the linker finds `libmessage.so`, verifies that it exports `print_message`, and leaves the implementation in the shared library. The `hello` link command includes only `main.o`; it does not include `message.c` or `message.o`.

The resulting `NEEDED` entry is `libmessage.so`, not a path such as `/home/orbit/tester/week1/hello-shared/libmessage.so`. This is important for portability.

## 5. Build-time linking versus runtime loading

Passing `-lmessage` does not tell the runtime loader where to find the library later. These are separate stages:

1. At build time, `-L.` and `-lmessage` locate the library and resolve the application's undefined symbol against its exported interface.
2. At program startup, the ELF interpreter, `/lib/ld-linux-aarch64.so.1`, reads `hello`'s dynamic entries and loads its dependencies.

The Makefile handles stage 2 by embedding an `$ORIGIN` runtime search path:

    -Wl,-rpath,'$$ORIGIN'

There are two quoting details:

- Make changes `$$` to a literal `$` in the recipe.
- The shell's single quotes prevent it from treating `ORIGIN` as a shell variable.

The linker therefore receives the literal token `$ORIGIN`. In the produced executable, `readelf` reports:

    (RUNPATH)    Library runpath: [$ORIGIN]

When the loader processes this entry for the executable's direct dependency, it substitutes the directory containing `hello`. If the copied layout is:

    /some/target/directory/hello
    /some/target/directory/libmessage.so

then `$ORIGIN` becomes `/some/target/directory`, and the loader finds `libmessage.so` there. No absolute build-host directory and no `LD_LIBRARY_PATH` setting are required. The target's normal system library paths supply `libc.so.6` and the ELF interpreter.

An alternative would have been to document:

    LD_LIBRARY_PATH=. ./hello

That was not necessary because `$ORIGIN` is relocatable and works even when the program is launched from a different current working directory. In contrast, `LD_LIBRARY_PATH=.` depends on the current directory.

## 6. Dependency correctness and cleaning

The dependency graph is:

    main.c + message.h  -> main.o
    message.c + message.h -> message.o (compiled with -fPIC)
    message.o -> libmessage.so
    main.o + libmessage.so -> hello

This ensures that a header change rebuilds both objects and both final artifacts. It also avoids unnecessary compilation when nothing changed.

The clean rule runs:

    rm -f hello libmessage.so main.o message.o

The `-f` behavior comes from Make's built-in `RM` variable and allows `make clean` to succeed even if some outputs do not exist.

`verify.sh` checks the clean rule, builds from scratch, validates the architecture and ELF linkage, and touches `message.h` to exercise the header dependencies. Its successful final line is:

    PASS: clean build, AArch64 architecture, dynamic linkage, symbols, RUNPATH, and header dependencies verified.

## 7. Capturing the required build log

The official log was captured from one clean build using the assignment's Bash pattern:

    export CROSS_COMPILE=aarch64-linux-gnu-
    {
        printf 'CROSS_COMPILE=%s\n' "$CROSS_COMPILE"
        "${CROSS_COMPILE}gcc" --version &&
        make clean &&
        make
    } 2>&1 | tee build.log
    build_status=${PIPESTATUS[0]}
    printf 'Build exit status: %d\n' "$build_status" | tee -a build.log

`2>&1` combines standard error with standard output. `tee` both displays and saves the text. `${PIPESTATUS[0]}` obtains the status of the grouped build commands rather than the status of `tee`.

The submitted `build.log` was not edited or trimmed. It shows GCC 12.2.0, removal of old outputs, all four compile/link commands, and `Build exit status: 0`.

## 8. Architecture verification

Running:

    file hello libmessage.so

produced ARM64 identifications for both files:

- `hello`: `ELF 64-bit LSB pie executable, ARM aarch64`, dynamically linked, with interpreter `/lib/ld-linux-aarch64.so.1`.
- `libmessage.so`: `ELF 64-bit LSB shared object, ARM aarch64`, dynamically linked.

The complete output, including build IDs, is in `file-output.txt`.

A successful cross-build on an x86_64 PC would not imply that the output could run there. The CPU instruction sets differ, and the ELF machine type, target ABI, dynamic interpreter, and target C library must all match the execution environment. An AArch64 executable normally gives an executable-format error on an x86_64-only machine rather than running just because both machines use Linux.

## 9. Dynamic-linkage evidence and question answers

All commands below use `aarch64-linux-gnu-readelf`; their complete outputs are saved in `readelf-verification.txt`.

### Which `NEEDED` entry records the assignment library?

Command:

    aarch64-linux-gnu-readelf -d hello

Relevant result:

    (NEEDED)    Shared library: [libmessage.so]

`hello` also needs `libc.so.6`, which is normal for a GCC-linked glibc executable.

### Where is `print_message` undefined and defined?

Commands:

    aarch64-linux-gnu-readelf --dyn-syms --wide hello
    aarch64-linux-gnu-readelf --dyn-syms --wide libmessage.so

In `hello`, the symbol has section index `UND` and value zero:

    6: 0000000000000000  0 FUNC GLOBAL DEFAULT UND print_message

In `libmessage.so`, it is a defined global function in section 11:

    8: 0000000000000600 12 FUNC GLOBAL DEFAULT 11 print_message

The numeric value and section index are properties of this particular build; the significant distinction is `UND` in the executable versus a real definition in the library.

### Which library supplies the C output routine?

`message.c` uses `puts`. In `libmessage.so`, `readelf --dyn-syms --wide` shows:

    UND puts@GLIBC_2.17

The same library's dynamic section contains:

    (NEEDED)    Shared library: [libc.so.6]

Thus the target GNU C library, glibc, supplies `puts`. The symbol remains undefined inside `libmessage.so` until the dynamic loader resolves it from the target's C library.

### How does the loader find `libmessage.so` after copying?

`readelf -d hello` shows `RUNPATH [$ORIGIN]`, so the loader searches the executable's own directory for this direct dependency. Keep both files together. The program also requires the target's compatible AArch64 glibc loader and C library.

## 10. Optional native execution result

The available machine already reports `aarch64` and glibc 2.36. This allowed a real native ARM64 run without QEMU or board setup. It was not a claim of testing on a separate Raspberry Pi 4.

The files were copied into the same staging directory and run with:

    mkdir -p ../arm64-run
    cp hello libmessage.so ../arm64-run/
    (cd ../arm64-run && ./hello)

Observed output:

    Hello from a shared library!

Observed exit status: 0. `optional-target.log` contains the captured commands and output.

## 11. Reproducing the submission

From the project directory, follow `commands.txt`. Its required section performs these operations in order:

1. Select the GNU AArch64 toolchain.
2. Capture a clean build and its real exit status.
3. Run `file` on both final artifacts.
4. Save dynamic-section, dynamic-symbol, RUNPATH, and ELF-interpreter evidence with the cross `readelf`.
5. Optionally execute `verify.sh` for additional automated checks.

The optional ARM64 execution commands are clearly separated at the bottom so a host-side automated verifier can skip them.

## 12. Common failures and what they mean

- `error while loading shared libraries: libmessage.so: cannot open shared object file`: the library is not beside the executable, the embedded RUNPATH is absent or incorrect, or the loader cannot access the copied file. Inspect `readelf -d hello` before changing C code.
- `cannot execute binary file: Exec format error`: the target CPU architecture does not match the AArch64 ELF artifact.
- `/lib/ld-linux-aarch64.so.1: No such file or directory`: the machine lacks the expected AArch64 dynamic interpreter or has an incompatible userspace. This can occur even when the CPU supports ARM64.
- `version 'GLIBC_x.yy' not found`: the target glibc is older than a symbol version required by the binary. Use a compatible target sysroot/toolchain or a suitable target runtime.
- `undefined reference to print_message` during linking: check `-L.`, `-lmessage`, library naming, and argument order. The library must be available when `main.o`'s unresolved symbol is processed.
- The message appears without loading the library: inspect the link command. It must use `main.o` plus `-lmessage`, not `message.c` or `message.o` directly.

## 13. Submission checklist

- Four required source/build files: present.
- ARM64 `hello` and `libmessage.so`: present.
- Complete clean build log with status zero: `build.log`.
- Architecture evidence: `file-output.txt`.
- NEEDED, symbol, libc, RUNPATH, and interpreter evidence: `readelf-verification.txt`.
- Toolchain, build, runtime-loader, answers, and issues: `notes.md`.
- Ordered reproduction commands: `commands.txt`.
- Optional native ARM64 run evidence: `optional-target.log`.
