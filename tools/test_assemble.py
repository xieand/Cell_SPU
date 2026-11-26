import unittest

from assemble import assemble


class AssemblerTests(unittest.TestCase):
    def assert_encoding(self, source, word):
        self.assertEqual(assemble(source), f"{word:025b}\n")

    def test_li_boundaries(self):
        self.assert_encoding("li r0, 0, 0", 0x0000000)
        self.assert_encoding("LI r31, 7, 0xFFFF # boundary", 0x0FFFFFF)

    def test_r4_modes(self):
        for mode, mnemonic in enumerate(
            "simals simahs simsls simshs slmals slmahs slmsls slmshs".split()
        ):
            with self.subTest(mnemonic=mnemonic):
                self.assert_encoding(f"{mnemonic} r4, r1, r2, r31", 0x10F8824 + mode * 0x100000)

    def test_r3_opcodes(self):
        cases = (
            ("nop", 0x1800000),
            ("absdb r2, r1, r31", 0x180FC22),
            ("au r2, r1, r31", 0x1817C22),
            ("cnt1w r2, r1", 0x1818022),
            ("ahs r2, r1, r31", 0x1827C22),
            ("and r2, r1, r31", 0x182FC22),
            ("bcw r2, r1", 0x1830022),
            ("maxws r2, r1, r31", 0x183FC22),
            ("minws r2, r1, r31", 0x1847C22),
            ("mlhu r2, r1, r31", 0x184FC22),
            ("mlhcu r2, r1, 0x1F", 0x1857C22),
            ("or r2, r1, r31", 0x185FC22),
            ("cntlz r2, r1", 0x1860022),
            ("rotw r2, r1, r31", 0x186FC22),
            ("sfwu r2, r1, r31", 0x1877C22),
            ("sfhs r2, r1, r31", 0x187FC22),
        )
        for source, word in cases:
            with self.subTest(source=source):
                self.assert_encoding(source, word)

    def test_reports_invalid_source_line(self):
        for source in ("li r32, 0, 0", "li r1, 8, 0", "li r1, 0, 65536",
                       "mlhcu r2, r1, 32", "au r2, r1", "nop r1", "xyz"):
            with self.subTest(source=source):
                with self.assertRaisesRegex(ValueError, r"line 2:"):
                    assemble(f"# first line\n{source}")

    def test_program_size(self):
        self.assertEqual(len(assemble("nop\n" * 64).splitlines()), 64)
        with self.assertRaisesRegex(ValueError, "line 65:"):
            assemble("nop\n" * 65)
        with self.assertRaisesRegex(ValueError, "empty"):
            assemble("# no instructions\n")


if __name__ == "__main__":
    unittest.main()
