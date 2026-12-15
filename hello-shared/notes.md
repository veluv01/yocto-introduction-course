# Assignment notes

## Toolchain and build

- Toolchain prefix: `aarch64-linux-gnu-`
- Compiler: `aarch64-linux-gnu-gcc` 12.2.0 (Debian 12.2.0-14+deb12u1)
- Compiler target: `aarch64-linux-gnu`
- ELF inspection tool: `aarch64-linux-gnu-readelf`
- Build command: `export CROSS_COMPILE=aarch64-linux-gnu-`, then `make clean && make`
- The complete compiler version, clean, compile, and link commands are in `build.log`; its final line is `Build exit status: 0`.
- `commands.txt` contains the ordered Bash commands for reproducing the build and host-side checks.

The Makefile selects the compiler as `$(CROSS_COMPILE)gcc`. It compiles `message.c` with `-fPIC`, links `message.o` with `-shared` to make `libmessage.so`, and links `hello` using `-L. -lmessage`. It never adds `message.c` or `message.o` to the executable link.

## Answers and ELF inspection results

1. Position-independent code: `-fPIC` produces position-independent code for `message.o`. A shared library can be loaded at different virtual addresses in different processes. PIC uses PC-relative addressing and dynamic relocation mechanisms rather than requiring the library's code to occupy one fixed absolute address. This supports shared-library loading and address-space layout randomization without modifying the code separately for every load address.

2. Why cross-compilation success does not imply host execution: compilation only proves that the toolchain can translate and link the source. The output uses AArch64 instructions, the AArch64 ELF ABI, the AArch64 dynamic interpreter, and target libraries. An x86_64 Linux PC does not execute AArch64 instructions natively, so a successful AArch64 cross-build does not make the binary runnable on that PC. The machine architecture and C runtime must be compatible; translation software would otherwise be required, but none is needed for this assignment.

3. Dependency recorded in `hello`: its dynamic section contains `NEEDED` entry `Shared library: [libmessage.so]`. It also has a `NEEDED` entry for `libc.so.6`.

4. `print_message` symbol location: in `hello`, the `.dynsym` entry is `UND print_message`, so the executable expects a dynamic dependency to provide it. In `libmessage.so`, it is a defined global `FUNC` in section 11, with value `0x600` in this build. Thus the function is supplied by the shared library rather than compiled into `hello`.

5. C output routine and its supplier: `message.c` calls `puts`. The library's dynamic symbol table contains `UND puts@GLIBC_2.17`, and its dynamic section contains `NEEDED` entry `libc.so.6`. Therefore the target's GNU C library supplies `puts`.

6. Runtime library discovery: the executable link uses `-Wl,-rpath,'$$ORIGIN'` in the Makefile. After Make and shell processing, the linker receives `$ORIGIN`, and `readelf -d hello` shows `RUNPATH` as `[$ORIGIN]`. `$ORIGIN` means the directory containing the executable. Copying `hello` and `libmessage.so` into the same directory therefore works without an absolute host path and without setting `LD_LIBRARY_PATH`. `-L.` is used only by the build-time linker; `RUNPATH` handles runtime discovery. The ELF interpreter is `/lib/ld-linux-aarch64.so.1`.

The complete supporting outputs are saved in `file-output.txt` and `readelf-verification.txt`.

## Optional native ARM64 run

The available execution environment reports `aarch64` and `glibc 2.36`, so the optional run was performed natively on that machine, not on a separate Raspberry Pi 4 and not with QEMU. The two artifacts were copied together into `../arm64-run` and started with:

    (cd ../arm64-run && ./hello)

The exact output was:

    Hello from a shared library!

The program exit status was 0. The captured commands and output are in `optional-target.log`.

## Problems solved

The final clean build produced no compiler or linker warnings or errors. The important runtime-path detail was escaping the dollar sign as `$$` for Make and protecting `$ORIGIN` from shell expansion with single quotes. No source workaround, QEMU setup, board setup, or `LD_LIBRARY_PATH` override was needed.
