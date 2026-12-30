/*
 * The access to a device behind which a vCPU came out, read from the bytes of
 * its instruction: the Windows Hypervisor Platform does not carry it out by
 * itself. The monitor promises a plain `mov` of 1, 2, 4 or 8 bytes between a
 * register and memory, so all else is refused.
 *
 * The same rules as in Rootstock's crates/run-vm/src/mov.rs. Apart from
 * rootstock-windows.c, so that a test on any host can hold it.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later
 */
#ifndef ACCEL_ROOTSTOCK_MOV_H
#define ACCEL_ROOTSTOCK_MOV_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef struct Mov {
    bool write;
    unsigned int bytes;         /* 1, 2, 4 or 8 */
    unsigned int reg;           /* as x86-64 counts them */
    unsigned int len;           /* of the instruction */
} Mov;

/* False: it is no such `mov`, or not all of it is there. */
static inline bool mov_decode(const uint8_t *code, size_t n, Mov *mov)
{
    size_t at = 0, len;
    uint8_t rex = 0, opcode, form, mode, low, base;
    bool is_short = false;

    if (at < n && code[at] == 0x66) {
        is_short = true;
        at++;
    }
    if (at < n && (code[at] & 0xf0) == 0x40) {
        rex = code[at++];
    }
    if (at + 1 >= n) {
        return false;
    }
    opcode = code[at];
    form = code[at + 1];
    if (opcode < 0x88 || opcode > 0x8b) {
        return false;
    }
    mode = form >> 6;
    base = low = form & 7;
    if (mode == 3) {
        return false;           /* between two registers */
    }
    mov->write = !(opcode & 2);
    mov->bytes = !(opcode & 1) ? 1 : rex & 8 ? 8 : is_short ? 2 : 4;
    mov->reg = (form >> 3 & 7) | (rex & 4 ? 8 : 0);
    if (mov->bytes == 1 && !rex && mov->reg >= 4) {
        return false;           /* the second byte of a register */
    }
    len = at + 2;
    if (low == 4) {             /* one more byte for a sum of registers */
        if (len >= n) {
            return false;
        }
        base = code[len++] & 7;
    }
    if (mode == 1) {
        len += 1;
    } else if (mode == 2 || base == 5) {
        len += 4;
    }
    mov->len = len;
    return len <= n;
}

/* What of @value a register's write brings to the device */
static inline uint64_t mov_part(const Mov *mov, uint64_t value)
{
    return value & UINT64_MAX >> (64 - 8 * mov->bytes);
}

/*
 * What the register holds behind a read of @value, if it held @before: 4 bytes
 * clear those above, fewer leave them.
 */
static inline uint64_t mov_read(const Mov *mov, uint64_t before, uint64_t value)
{
    value = mov_part(mov, value);
    return mov->bytes < 4 ? (before & ~mov_part(mov, UINT64_MAX)) | value
                          : value;
}

#endif
