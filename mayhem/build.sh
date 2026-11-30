#!/usr/bin/env bash
# mayhem/build.sh — build HashLink's fuzz targets and the functional-test VM.
#
# Upstream's Makefile builds objects in place (src/*.o), so three differently-flagged builds of the
# same sources can't share it. We read upstream's own object lists (PCRE, RUNTIME, STD, HL_OBJ) out
# of the Makefile and compile them into per-variant trees under mayhem/out/ (gitignored):
#   out/fuzz  libFuzzer variant (ASan+UBSan+SanCov)  -> fuzz_code_read, fuzz_string, and over fmt.hdll's
#             sources (upstream's FMT list) fuzz_fmt_mp3, fuzz_fmt_dxt (+ -standalone)
#   out/afl   AFL variant (afl-clang-fast, ASan+UBSan) -> hl_jit (parse+JIT, no run), hl (the CLI,
#             targets hl_run and hl_hot_reload = `hl --hot-reload`, which adds reload.c code hashing)
#   out/test  normal flags (as upstream: -O3)          -> hl, used by mayhem/test.sh
# Everything links the objects directly with -rdynamic, because module.c resolves "std" natives
# with dlsym(RTLD_DEFAULT) — the same symbols libhl.so exports.
set -euo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${CC:=clang}" ; : "${CXX:=clang++}" ; : "${LIB_FUZZING_ENGINE:=-fsanitize=fuzzer}"
: "${MAYHEM_JOBS:=$(nproc)}"
: "${COVERAGE_FLAGS=}"
: "${AFL_CC:=afl-clang-fast}"
export SANITIZER_FLAGS DEBUG_FLAGS CC CXX LIB_FUZZING_ENGINE MAYHEM_JOBS COVERAGE_FLAGS

cd "$SRC"
OUT="$SRC/mayhem/out"
mkdir -p "$OUT"

# upstream's object lists, straight from its Makefile
objs() { make -s --no-print-directory -f Makefile -f - __mayhem_print <<<"__mayhem_print: ; @echo \$($1)"; }
LIB_SRCS=$(for o in $(objs PCRE) $(objs RUNTIME) $(objs STD); do echo "${o%.o}.c"; done)
HL_SRCS=$(for o in $(objs HL_OBJ); do [ "$o" = src/main.o ] || echo "${o%.o}.c"; done)
FMT_SRCS=$(for o in $(objs FMT); do echo "${o%.o}.c"; done)
[ -n "$LIB_SRCS" ] && [ -n "$HL_SRCS" ] && [ -n "$FMT_SRCS" ] || { echo "could not read object lists from Makefile" >&2; exit 1; }

BASE_CPPFLAGS="-I src -D LIBHL_EXPORTS"
PCRE_CPPFLAGS="-D PCRE2_CODE_UNIT_WIDTH=16 -I include/pcre -D HAVE_CONFIG_H -D PCRE2_STATIC"
LIBS="-lm -lpthread -ldl"
# fmt.hdll: upstream's FMT_CPPFLAGS / fmt_LDLIBS (libpng, turbojpeg, vorbisfile, zlib from apt, see Dockerfile)
FMT_CPPFLAGS="-I include/mikktspace -I include/minimp3"
FMT_LIBS="-lz -lpng -lturbojpeg -lvorbisfile -lm"

# compile_variant <dir> <cc> <cflags...>: compiles libhl + VM sources (minus main.c) into <dir>
compile_variant() {
  local dir="$1" cc="$2"; shift 2
  local cflags="$*"
  mkdir -p "$dir"
  local s
  for s in $LIB_SRCS $HL_SRCS src/main.c; do
    local o="$dir/${s//\//_}"; o="${o%.c}.o"
    local extra=""
    case "$s" in
      include/pcre/*|src/std/regexp.c) extra="$PCRE_CPPFLAGS" ;;
      src/jit*.c) extra="$JIT_RELAX" ;;
    esac
    echo "$cc $cflags $BASE_CPPFLAGS $extra -c $s -o $o"
  done | xargs -P "$MAYHEM_JOBS" -I{} sh -c '{}'
}
objlist() { local dir="$1" s; for s in $LIB_SRCS $HL_SRCS; do o="$dir/${s//\//_}"; echo "${o%.c}.o"; done; }

COMMON_CFLAGS="-std=c11 -pthread -m64 -w"
# Sanitizer relaxations, each because it fires on every input before any input-dependent code:
#  - UBSan nonnull-attribute: gc.c hl_add_root does memcpy(dst, NULL, 0) on the very first root.
#  - UBSan shift-base: code.c hl_read_i32 assembles every int32 with (d<<24), which is "UB" for any
#    byte >= 0x80, i.e. any negative constant in a .hl file.
#  - UBSan signed-integer-overflow: HashLink hashes strings with wrapping int math (obj.c hl_hash_gen,
#    run at VM start for every field name) and its Haxe Int semantics are 32-bit wrapping by design.
#  - UBSan pointer-overflow: code.c hl_read_strings does `sdata += sz` on a NULL sdata for an empty
#    string table (NULL + 0), reached by nearly every truncated header.
#  - UBSan function: the VM calls callbacks and natives through generic function-pointer types
#    (jit_emit.c remap_phi_reg via void(*)(void*,int*), fun.c/dyn calls), on every compiled function.
#  - JIT sources only (src/jit*.c, JIT_RELAX below): UBSan alignment, null and object-size. The emitter
#    stores imm64 operands unaligned into the code buffer (W64) and computes field offsets as
#    &((T*)0)->field (jit_x86_64.c, every closure wrapper). A real NULL dereference still faults and
#    is reported by ASan as a SEGV; the rest of the project keeps these checks.
#  - ASan stack redzones (-mllvm -asan-stack=0): HashLink's GC is conservative; gc_save_context
#    memcpy()s the live C stack between frames and scans it, which reads ASan stack redzones and makes
#    frames exceed HL_MAX_EXTRA_STACK (hl_fatal "GC_SAVE_CONTEXT"). Heap/global ASan checks stay on.
# Every other ASan/UBSan check stays on and halting.
SAN_FLAGS="$SANITIZER_FLAGS"
[ -z "$SAN_FLAGS" ] || SAN_FLAGS="$SAN_FLAGS -fno-sanitize=nonnull-attribute,shift-base,signed-integer-overflow,pointer-overflow,function -mllvm -asan-stack=0"
JIT_RELAX=""
[ -z "$SANITIZER_FLAGS" ] || JIT_RELAX="-fno-sanitize=alignment,null,object-size"

# 1) libFuzzer variant
FZ="$OUT/fuzz"
compile_variant "$FZ" "$CC" $COMMON_CFLAGS -O1 $SAN_FLAGS $DEBUG_FLAGS -fsanitize=fuzzer-no-link
$CC $SANITIZER_FLAGS $DEBUG_FLAGS -c "$SRC/mayhem/lsan_off.c" -o "$FZ/lsan_off.o"
$CC $SANITIZER_FLAGS $DEBUG_FLAGS -c "$STANDALONE_FUZZ_MAIN" -o "$FZ/standalone_main.o"
# fmt.hdll's sources (upstream's FMT list), same flags, into the same tree; like upstream's hdll build, without
# LIBHL_EXPORTS (with it DEFINE_PRIM names the prims hl_*)
FMT_OBJS=$(for s in $FMT_SRCS; do o="$FZ/${s//\//_}"; echo "${o%.c}.o"; done)
for s in $FMT_SRCS; do
  o="$FZ/${s//\//_}"; o="${o%.c}.o"
  echo "$CC $COMMON_CFLAGS -O1 $SAN_FLAGS $DEBUG_FLAGS -fsanitize=fuzzer-no-link -I src $FMT_CPPFLAGS -c $s -o $o"
done | xargs -P "$MAYHEM_JOBS" -I{} sh -c '{}'
for h in fuzz_code_read fuzz_string fuzz_fmt_mp3 fuzz_fmt_dxt; do
  extra_objs="" extra_libs=""
  case "$h" in fuzz_fmt_*) extra_objs="$FMT_OBJS" extra_libs="$FMT_LIBS" ;; esac
  $CC $COMMON_CFLAGS -O1 $SAN_FLAGS $DEBUG_FLAGS -fsanitize=fuzzer-no-link -I src \
      -c "$SRC/mayhem/harnesses/$h.c" -o "$FZ/$h.o"
  $CC $SANITIZER_FLAGS $DEBUG_FLAGS $LIB_FUZZING_ENGINE -rdynamic "$FZ/$h.o" $(objlist "$FZ") $extra_objs "$FZ/lsan_off.o" \
      $extra_libs $LIBS -o "$OUT/$h"
  $CC $SANITIZER_FLAGS $DEBUG_FLAGS -rdynamic "$FZ/standalone_main.o" "$FZ/$h.o" $(objlist "$FZ") $extra_objs "$FZ/lsan_off.o" \
      $extra_libs $LIBS -o "$OUT/$h-standalone"
done

# 2) AFL variant: the hl CLI and the parse+JIT driver
AF="$OUT/afl"
compile_variant "$AF" "$AFL_CC" $COMMON_CFLAGS -O1 $SAN_FLAGS $DEBUG_FLAGS
$AFL_CC $SANITIZER_FLAGS $DEBUG_FLAGS -c "$SRC/mayhem/lsan_off.c" -o "$AF/lsan_off.o"
$AFL_CC $COMMON_CFLAGS -O1 $SAN_FLAGS $DEBUG_FLAGS -I src -c "$SRC/mayhem/harnesses/hl_jit_main.c" -o "$AF/hl_jit_main.o"
$AFL_CC $SANITIZER_FLAGS $DEBUG_FLAGS -rdynamic "$AF/hl_jit_main.o" $(objlist "$AF") "$AF/lsan_off.o" $LIBS -o "$OUT/hl_jit"
$AFL_CC $SANITIZER_FLAGS $DEBUG_FLAGS -rdynamic "$AF/src_main.o" $(objlist "$AF") "$AF/lsan_off.o" $LIBS -o "$OUT/hl"

# 3) functional-test VM, upstream's normal flags
TS="$OUT/test"
compile_variant "$TS" "$CC" $COMMON_CFLAGS -O3 $COVERAGE_FLAGS
$CC $COVERAGE_FLAGS -rdynamic "$TS/src_main.o" $(objlist "$TS") $LIBS -o "$TS/hl"

ls -la "$OUT"/fuzz_code_read "$OUT"/fuzz_string "$OUT"/fuzz_fmt_mp3 "$OUT"/fuzz_fmt_dxt "$OUT"/hl_jit "$OUT"/hl "$TS/hl"
