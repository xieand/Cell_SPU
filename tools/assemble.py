"""Assemble Cell SPU instructions into one 25-bit binary word per line."""

import argparse
from pathlib import Path
import re


R4_MODES = {
    "simals": 0, "simahs": 1, "simsls": 2, "simshs": 3,
    "slmals": 4, "slmahs": 5, "slmsls": 6, "slmshs": 7,
}
R3_OPCODES = {
    "nop": 0, "absdb": 1, "au": 2, "cnt1w": 3,
    "ahs": 4, "and": 5, "bcw": 6, "maxws": 7,
    "minws": 8, "mlhu": 9, "mlhcu": 10, "or": 11,
    "cntlz": 12, "rotw": 13, "sfwu": 14, "sfhs": 15,
}
UNARY_R3 = {"cnt1w", "bcw", "cntlz"}


def register(token):
    if re.fullmatch(r"r[0-9]{1,2}", token) and int(token[1:]) < 32:
        return int(token[1:])
    raise ValueError(f"expected register r0 through r31, got {token!r}")


def unsigned(token, bits):
    if re.fullmatch(r"(?:[0-9]+|0x[0-9a-f]+)", token):
        value = int(token, 16 if token.startswith("0x") else 10)
        if value < 1 << bits:
            return value
    raise ValueError(f"expected an unsigned {bits}-bit decimal or hex value, got {token!r}")


def encode(mnemonic, operands):
    if mnemonic == "nop":
        count = 0
    elif mnemonic in UNARY_R3:
        count = 2
    elif mnemonic == "li" or mnemonic in R3_OPCODES:
        count = 3
    elif mnemonic in R4_MODES:
        count = 4
    else:
        raise ValueError(f"unknown instruction {mnemonic!r}")
    if len(operands) != count:
        raise ValueError(f"{mnemonic} expects {count} operand(s)")

    if mnemonic == "nop":
        return 0b11 << 23
    rd = register(operands[0])
    if mnemonic == "li":
        return (unsigned(operands[1], 3) << 21) | (unsigned(operands[2], 16) << 5) | rd

    rs1 = register(operands[1])
    if mnemonic in R4_MODES:
        rs2 = register(operands[2])
        rs3 = register(operands[3])
        return ((0b10 << 23) | (R4_MODES[mnemonic] << 20) | (rs3 << 15)
                | (rs2 << 10) | (rs1 << 5) | rd)

    rs2 = 0
    if mnemonic == "mlhcu":
        rs2 = unsigned(operands[2], 5)
    elif mnemonic not in UNARY_R3:
        rs2 = register(operands[2])
    return (0b11 << 23) | (R3_OPCODES[mnemonic] << 15) | (rs2 << 10) | (rs1 << 5) | rd


def assemble(source):
    words = []
    for number, line in enumerate(source.splitlines(), 1):
        fields = line.partition("#")[0].strip().lower().split(maxsplit=1)
        if not fields:
            continue
        mnemonic = fields[0]
        operands = [part.strip() for part in fields[1].split(",")] if len(fields) == 2 else []
        try:
            if len(words) == 64:
                raise ValueError("instruction buffer holds at most 64 words")
            words.append(encode(mnemonic, operands))
        except ValueError as error:
            raise ValueError(f"line {number}: {error}") from error
    if not words:
        raise ValueError("program is empty")
    return "".join(f"{word:025b}\n" for word in words)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="assembly file")
    parser.add_argument("output", type=Path, help="output binary text file")
    args = parser.parse_args()
    try:
        if args.source.resolve() == args.output.resolve():
            raise ValueError("source and output must be different files")
        binary = assemble(args.source.read_text(encoding="utf-8"))
        args.output.write_text(binary, encoding="ascii", newline="\n")
    except (OSError, ValueError) as error:
        parser.exit(1, f"{args.source}: {error}\n")


if __name__ == "__main__":
    main()
