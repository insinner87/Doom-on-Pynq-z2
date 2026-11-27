#!/usr/bin/env bash
# build_doom.sh - compile doomgeneric + our platform layer for the RV32IM core.
#
# Output (sw/build/):
#   doom.elf  doom.bin   program image, loaded at 0x8000_0000 by the loader
#   doom.hex             same as one-word-per-line hex (simulation)
#   doom.lst / doom.map  disassembly and link map
#
# Usage (Git Bash):  ./sw/doom/build_doom.sh
#
# Key flags:
#   -march=rv32im -mabi=ilp32    our core (no compressed, no FPU: float maths in
#                                the few places Doom uses it is soft-float)
#   -DCMAP256                    doomgeneric keeps 8-bit palettised pixels
#   -DDOOMGENERIC_RESX/RESY      320x200, so no scaling: I_FinishUpdate copies
#                                Doom's screen 1:1 into our framebuffer
#   newlib/libgcc                taken explicitly from the rv32i multilib
set -e
source "$(dirname "$0")/../../tools/env.sh"

DG="$RV_ROOT/third_party/doomgeneric/doomgeneric"
SW="$RV_ROOT/sw"
OUT="$SW/build"
OBJ="$OUT/doom_obj"
mkdir -p "$OBJ"

[ -d "$DG" ] || { echo "doomgeneric not found in third_party/ (see sw/doom/README.md)"; exit 1; }

# doomgeneric's own Makefile list, minus its X11 platform file.
SRCS="dummy am_map doomdef doomstat dstrings d_event d_items d_iwad d_loop d_main d_mode d_net
f_finale f_wipe g_game hu_lib hu_stuff info i_cdmus i_endoom i_joystick i_scale i_sound i_system
i_timer memio m_argv m_bbox m_cheat m_config m_controls m_fixed m_menu m_misc m_random p_ceilng
p_doors p_enemy p_floor p_inter p_lights p_map p_maputl p_mobj p_plats p_pspr p_saveg p_setup
p_sight p_spec p_switch p_telept p_tick p_user r_bsp r_data r_draw r_main r_plane r_segs r_sky
r_things sha1 sounds statdump st_lib st_stuff s_sound tables v_video wi_stuff w_checksum w_file
w_main w_wad z_zone w_file_stdc i_input i_video doomgeneric"

CFLAGS="$RV_ARCH -O2 -g -ffunction-sections -fdata-sections -fno-common -w \
 -DCMAP256 -DDOOMGENERIC_RESX=320 -DDOOMGENERIC_RESY=200 -I$DG -I$SW/common -I$SW/doom"

echo "Compiling doomgeneric ($(echo $SRCS | wc -w) files) ..."
objs=()
for s in $SRCS; do
    o="$OBJ/$s.o"
    if [ ! -f "$o" ] || [ "$DG/$s.c" -nt "$o" ] || [ "$0" -nt "$o" ]; then
        "$RV_CC" $CFLAGS -c "$DG/$s.c" -o "$o" &
        # limit parallel jobs to the number of CPUs
        while [ "$(jobs -rp | wc -l)" -ge "$(nproc)" ]; do sleep 0.1; done
    fi
    objs+=("$o")
done
wait
for s in doomgeneric_rv32 syscalls; do
    "$RV_CC" $CFLAGS -Wall -c "$SW/doom/$s.c" -o "$OBJ/$s.o"
    objs+=("$OBJ/$s.o")
done
"$RV_CC" $RV_ARCH -c "$SW/common/crt0.S" -o "$OBJ/crt0.o"

echo "Linking ..."
"$RV_CC" $RV_ARCH -nostdlib -nostartfiles -T "$SW/common/link_ddr.ld" \
    -Wl,--gc-sections -Wl,-Map,"$OUT/doom.map" -o "$OUT/doom.elf" \
    "$OBJ/crt0.o" "${objs[@]}" \
    -Wl,--start-group "$RV_LIBC_DIR/libc.a" "$RV_LIBC_DIR/libm.a" "$RV_LIBGCC_DIR/libgcc.a" -Wl,--end-group

"$RV_OBJCOPY" -O binary "$OUT/doom.elf" "$OUT/doom.bin"
bin2hex "$OUT/doom.bin" "$OUT/doom.hex"
"$RV_OBJDUMP" -d "$OUT/doom.elf" > "$OUT/doom.lst"
if grep -E '^\s+[0-9a-f]+:\s+[0-9a-f]{4}\s+' "$OUT/doom.lst" > /dev/null; then
    echo "ERROR: doom.elf contains compressed (16-bit) instructions"; exit 1
fi
"$RV_SIZE" "$OUT/doom.elf"
echo "doom.bin: $(stat -c %s "$OUT/doom.bin") bytes"
