/* 强制隐藏可见性：让 clang 在被 -fno-pic 编译时也把「取外部函数地址」
   降级为 ADRP+ADD 直达寻址。kpimg 会被 objcopy 转成裸二进制，
   ELF 符号表不参与运行时，因此隐藏可见性不影响 kptools 的符号发现。 */
#pragma GCC visibility push(hidden)
