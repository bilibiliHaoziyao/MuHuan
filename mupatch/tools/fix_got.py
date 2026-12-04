#!/usr/bin/env python3
"""把目标文件里指向 memset 的 GOT 间接调用，改写成直接的 ADRP+ADD 取址。

背景：clang 的 loop-idiom 优化会把大块清零合成 memset 调用，且该 libcall 的
声明由编译器内部合成、visibility 为 default，因此 -fno-pic 下仍走 GOT。
kpimg 要求 .got 为空（裸二进制，运行时无重定位），所以在目标文件层做等价改写：

    adrp x8, :got:memset      ->  adrp x8, memset
    ldr  x8, [x8]             ->  add  x8, x8, :lo12:memset
"""
import sys
from elftools.elf.elffile import ELFFile
from elftools.elf.relocation import RelocationSection

R_AARCH64_ADR_PREL_PG_HI21 = 277
R_AARCH64_ADD_ABS_LO12_NC = 278
R_AARCH64_ADR_GOT_PAGE = 311
R_AARCH64_LD64_GOT_LO12_NC = 312

TARGET = "memset"


def patch(path):
    with open(path, "r+b") as f:
        elf = ELFFile(f)
        symtab = elf.get_section_by_name(".symtab")
        changes = []

        for sec in elf.iter_sections():
            if not isinstance(sec, RelocationSection):
                continue
            if not sec.name.startswith(".rela"):
                continue
            target_name = sec.name.replace(".rela", "", 1)
            target = elf.get_section_by_name(target_name)
            if target is None:
                continue

            for rel in sec.iter_relocations():
                sym = symtab.get_symbol(rel["r_info_sym"]) if rel["r_info_sym"] else None
                if sym is None or sym.name != TARGET:
                    continue
                rtype = rel["r_info_type"]
                off = rel["r_offset"]

                f.seek(target["sh_offset"] + off)
                insn = int.from_bytes(f.read(4), "little")

                if rtype == R_AARCH64_ADR_GOT_PAGE:
                    new_type = R_AARCH64_ADR_PREL_PG_HI21
                elif rtype == R_AARCH64_LD64_GOT_LO12_NC:
                    new_type = R_AARCH64_ADD_ABS_LO12_NC
                    # ldr xT, [xN]（unsigned offset，imm12 必须为 0）-> add xT, xN, #0
                    if (insn & 0xFFC00000) != 0xF9400000:
                        raise SystemExit(f"{path}: 0x{off:x} 不是预期的 ldr，实际 0x{insn:08x}")
                    rt = insn & 0x1F
                    rn = (insn >> 5) & 0x1F
                    add = 0x91000000 | (rn << 5) | rt
                    f.seek(target["sh_offset"] + off)
                    f.write(add.to_bytes(4, "little"))
                else:
                    raise SystemExit(f"{path}: 0x{off:x} 意外的重定位类型 {rtype}")

                changes.append((sec.name, off, rtype, new_type))

            # 回写重定位类型。Elf64_Rela: r_offset(8) r_info(8) r_addend(8)
            for i, rel in enumerate(sec.iter_relocations()):
                sym = symtab.get_symbol(rel["r_info_sym"]) if rel["r_info_sym"] else None
                if sym is None or sym.name != TARGET:
                    continue
                rtype = rel["r_info_type"]
                if rtype == R_AARCH64_ADR_GOT_PAGE:
                    new_type = R_AARCH64_ADR_PREL_PG_HI21
                elif rtype == R_AARCH64_LD64_GOT_LO12_NC:
                    new_type = R_AARCH64_ADD_ABS_LO12_NC
                else:
                    continue
                info_off = sec["sh_offset"] + i * 24 + 8
                f.seek(info_off)
                raw = int.from_bytes(f.read(8), "little")
                raw = (raw & ~0xFFFFFFFF) | new_type
                f.seek(info_off)
                f.write(raw.to_bytes(8, "little"))

        print(f"{path}: 改写 {len(changes)} 处")
        for c in changes:
            print(f"  {c[0]} +0x{c[1]:x}: {c[2]} -> {c[3]}")


for p in sys.argv[1:]:
    patch(p)
