// What a Linux program of Nazm's starts with when it is linked by a kit (openspec/changes/cross-build, D1), and the
// functions that glibc before 2.33 has no shared symbol for: a C library's own start files are not shipped.
.text
.globl _start
.type _start,%function
_start: // __libc_start_main(main, argc, argv, nz_init, no fini, the loader's own fini, the stack's end)
    mov x29, #0
    mov x30, #0
    mov x5, x0
    ldr x1, [sp]
    add x2, sp, #8
    adrp x0, :got:main
    ldr x0, [x0, :got_lo12:main]
    adrp x3, nz_init
    add x3, x3, :lo12:nz_init
    mov x4, #0
    mov x6, sp
    bl __libc_start_main
    brk #1
nz_init: // the program's own .init_array, each with argc, argv and envp
    stp x29, x30, [sp, #-64]!
    stp x19, x20, [sp, #16]
    stp x21, x22, [sp, #32]
    str x23, [sp, #48]
    mov x21, x0
    mov x22, x1
    mov x23, x2
    adrp x19, __init_array_start
    add x19, x19, :lo12:__init_array_start
    adrp x20, __init_array_end
    add x20, x20, :lo12:__init_array_end
1:  cmp x19, x20
    b.eq 2f
    mov x0, x21
    mov x1, x22
    mov x2, x23
    ldr x3, [x19], #8
    blr x3
    b 1b
2:  ldr x23, [sp, #48]
    ldp x21, x22, [sp, #32]
    ldp x19, x20, [sp, #16]
    ldp x29, x30, [sp], #64
    ret
.macro own name
.section .text.\name,"ax",%progbits
.globl \name
.hidden \name
.type \name,%function
\name:
.endm
own stat // __xstat(0, path, buffer): 0 is aarch64's _STAT_VER
    mov x2, x1
    mov x1, x0
    mov w0, #0
    b __xstat
own lstat
    mov x2, x1
    mov x1, x0
    mov w0, #0
    b __lxstat
own fstat
    mov x2, x1
    mov w1, w0
    mov w0, #0
    b __fxstat
own fstatat
    mov w4, w3
    mov x3, x2
    mov x2, x1
    mov w1, w0
    mov w0, #0
    b __fxstatat
own atexit
    mov x1, #0
    mov x2, #0
    b __cxa_atexit
.hidden __init_array_start
.hidden __init_array_end
.section .note.GNU-stack,"",%progbits
