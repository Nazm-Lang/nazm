# start-linux-aarch64.s, for x86_64.
.text
.globl _start
.type _start,@function
_start:
    xorl %ebp, %ebp
    movq %rdx, %r9
    popq %rsi
    movq %rsp, %rdx
    andq $-16, %rsp
    pushq %rax
    pushq %rsp
    xorl %r8d, %r8d
    leaq nz_init(%rip), %rcx
    movq main@GOTPCREL(%rip), %rdi
    callq *__libc_start_main@GOTPCREL(%rip)
    hlt
nz_init:
    pushq %rbx
    pushq %r12
    pushq %r13
    pushq %r14
    subq $8, %rsp
    movq %rdi, %r12
    movq %rsi, %r13
    movq %rdx, %r14
    leaq __init_array_start(%rip), %rbx
1:  leaq __init_array_end(%rip), %rax
    cmpq %rax, %rbx
    je 2f
    movq %r12, %rdi
    movq %r13, %rsi
    movq %r14, %rdx
    callq *(%rbx)
    addq $8, %rbx
    jmp 1b
2:  addq $8, %rsp
    popq %r14
    popq %r13
    popq %r12
    popq %rbx
    ret
.macro own name
.section .text.\name,"ax",@progbits
.globl \name
.hidden \name
.type \name,@function
\name:
.endm
own stat # __xstat(1, path, buffer): 1 is x86_64's _STAT_VER
    movq %rsi, %rdx
    movq %rdi, %rsi
    movl $1, %edi
    jmp *__xstat@GOTPCREL(%rip)
own lstat
    movq %rsi, %rdx
    movq %rdi, %rsi
    movl $1, %edi
    jmp *__lxstat@GOTPCREL(%rip)
own fstat
    movq %rsi, %rdx
    movl %edi, %esi
    movl $1, %edi
    jmp *__fxstat@GOTPCREL(%rip)
own fstatat
    movl %ecx, %r8d
    movq %rdx, %rcx
    movq %rsi, %rdx
    movl %edi, %esi
    movl $1, %edi
    jmp *__fxstatat@GOTPCREL(%rip)
own atexit
    xorl %esi, %esi
    xorl %edx, %edx
    jmp *__cxa_atexit@GOTPCREL(%rip)
# A word of data that stays. Without any, `.bss` is a segment with nothing of it in the file, and Apple's Rosetta, which
# runs x86_64 containers on a Mac, refuses such a program ("bss_size overflow", 2027-01-01). Linux does not mind.
.section .data.nz_kept,"awR",@progbits
    .quad 0
.hidden __init_array_start
.hidden __init_array_end
.section .note.GNU-stack,"",@progbits
