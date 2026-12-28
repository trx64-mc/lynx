# Licence facts of the source core (T361 D2)

Facts only, as found on 2026-12-25 in MiSTer-devel/AtariLynx_MiSTer at commit fa30cfcf67c2464f2ef83a88561a8b42f13f02d2.

- `LICENSE`: the GNU GPL version 2 text of June 1991 (one commit, 3dced99, 2021-03-19). GitHub's licence field: gpl-2.0.
  The text holds the standard section 9 and the "(at your option) any later version" lines of the how-to-apply boilerplate.
- `README.md`: no licence statement.
- `rtl/*.vhd` (the machine): no header, no copyright line, no SPDX line. They name no licence version.
- Headers that exist: `AtariLynx.sv` (the MiSTer top, not used here): Robert Peip 2021 and Sorgelig, "version 2 ... or (at your option) any
  later version". `rtl/ddram.sv` and `rtl/sdram.sv` (Sorgelig, not used here): "version 3 ... or (at your option) any later version".
- Authors by git history: Robert Peip (24 commits), birdybro (9), MikeS11 (3), one each Keith Conger, Terry Janas, Slaapliedje, Brendan Saricks, misteraddons.
- Our other repositories: vendored files keep the licence their own header names, per file, with NOTICE and PROVENANCE (neogeo, cpc, vc20,
  apple2, msx); the repository as a whole is GPL-3.0(-or-later). No other source of ours rests on a bare "GPL version 2" text without a header
  naming "or later" (docs/specs/T183-gba-core.md of TRX64U-MultiCore read GBA_MiSTer by the same author the same way and built nothing).
