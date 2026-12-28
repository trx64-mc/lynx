# SPDX-License-Identifier: GPL-3.0-or-later
"""S11 of T361: every third-party file has its origin, commit and licence in PROVENANCE.md and NOTICE; no ROM and no game is in the repository."""
import hashlib
import re
import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MISTER = ROOT / "cores/lynx/rtl/mister"
BOOT_SHA1 = "e4ed47fae31693e016b081c6bda48da5b70d7ccb"      # Atari's boot ROM: it must not be in the repository


def tracked():
    out = subprocess.run(["git", "ls-files"], cwd=ROOT, capture_output=True, text=True, check=True).stdout.split("\n")
    return [Path(f) for f in out if f]


class Provenance(unittest.TestCase):
    def setUp(self):
        self.text = (ROOT / "PROVENANCE.md").read_text()

    def test_every_imported_file_has_a_row_with_its_hash(self):
        for f in sorted(MISTER.iterdir()):
            row = re.search(r"\| `%s` \| `[^`]+` \| `([0-9a-f]{64})` \| ([^|]+)\|" % re.escape(f.name), self.text)
            self.assertIsNotNone(row, "%s has no row in PROVENANCE.md" % f.name)
            state = row.group(2).strip()
            digest = hashlib.sha256(f.read_bytes()).hexdigest()
            if state.startswith("unchanged"):
                self.assertEqual(digest, row.group(1), "%s differs from the hash of its unchanged copy" % f.name)
            else:
                self.assertTrue(state.startswith("changed: C"), "%s: the state must name the recorded change" % f.name)
                for c in state.split(": ")[1].split(", "):
                    self.assertIn("**%s" % c, self.text, "%s: the change %s is not described" % (f.name, c))

    def test_the_source_and_its_licence_are_named(self):
        self.assertIn("MiSTer-devel/AtariLynx_MiSTer", self.text)
        self.assertIn("fa30cfcf67c2464f2ef83a88561a8b42f13f02d2", self.text)
        self.assertIn("GNU GPL version 2", self.text)
        notice = (ROOT / "NOTICE").read_text()
        self.assertIn("AtariLynx_MiSTer", notice)
        self.assertTrue((MISTER / "COPYING").is_file())

    def test_no_rom_game_or_artwork_of_others(self):
        for f in tracked():
            self.assertNotIn(f.suffix.lower(), (".lnx", ".lyx", ".rom", ".img", ".o", ".sfc", ".nes"), "%s looks like a ROM or a game" % f)
            p = ROOT / f
            if p.is_file() and p.stat().st_size == 512:
                self.assertNotEqual(hashlib.sha1(p.read_bytes()).hexdigest(), BOOT_SHA1, "%s is Atari's boot ROM" % f)

    def test_the_test_programs_are_ours(self):
        for s in ("boot.s", "prog.s"):
            self.assertIn("written here", (ROOT / "cores/lynx/sim/machine" / s).read_text()[:600])


if __name__ == "__main__":
    unittest.main()
