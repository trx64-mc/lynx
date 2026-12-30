-- SPDX-License-Identifier: GPL-3.0-or-later
-- The Lynx machine (LynxTop of the source core, unchanged apart from change C1) as a module with plain vector ports for layer2_lynx.v: the source's
-- entity has integer ports (pixel address, savestate number), which a Verilog parent cannot connect in every tool. Here the savestate, rewind, cheat,
-- turbo, fast forward and overlay inputs are tied off (T361 spec D1: no savestates, no rewind). ComLynx: nothing is plugged in, the machine hears what it
-- sends (one open-collector wire: comm_rx is comm_tx, as MiSTer's top does it; T399 D2).
-- Written for this core.
library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;

entity lynx_wrap is
   port
   (
      clk           : in  std_logic;                       -- 64 MHz; the machine runs on every 4th clock
      reset_in      : in  std_logic;
      pause_in      : in  std_logic;

      rom_addr      : out std_logic_vector(19 downto 0);
      rom_byte      : in  std_logic_vector( 7 downto 0);
      rom_req       : out std_logic;
      rom_ack       : in  std_logic;
      romsize       : in  std_logic_vector(19 downto 0);
      romwrite_data : in  std_logic_vector(15 downto 0);
      romwrite_addr : in  std_logic_vector(19 downto 0);
      romwrite_wren : in  std_logic;

      bios_wraddr   : in  std_logic_vector(8 downto 0);
      bios_wrdata   : in  std_logic_vector(7 downto 0);
      bios_wr       : in  std_logic;

      pixel_addr    : out std_logic_vector(13 downto 0);
      pixel_data    : out std_logic_vector(11 downto 0);
      pixel_we      : out std_logic;

      audio_l       : out std_logic_vector(15 downto 0);
      audio_r       : out std_logic_vector(15 downto 0);

      joy_up        : in  std_logic;
      joy_down      : in  std_logic;
      joy_left      : in  std_logic;
      joy_right     : in  std_logic;
      option1       : in  std_logic;
      option2       : in  std_logic;
      key_a         : in  std_logic;
      key_b         : in  std_logic;
      key_pause     : in  std_logic;

      cart_cnt      : out std_logic_vector(10 downto 0);
      cart_iodir    : out std_logic_vector(7 downto 0);
      cart_iodat    : out std_logic_vector(7 downto 0);
      eep_en        : in  std_logic;
      eep_do        : in  std_logic
   );
end entity;

architecture arch of lynx_wrap is
   signal px_a : integer range 0 to 16319;
   signal ss_din : std_logic_vector(63 downto 0);
   signal ss_adr : std_logic_vector(25 downto 0);
   signal ss_be  : std_logic_vector(7 downto 0);
   signal ss_rnw, ss_ena, st_loaded, ch_active, tx : std_logic;
begin
   pixel_addr <= std_logic_vector(to_unsigned(px_a, 14));

   imachine : entity work.LynxTop
   generic map (is_simu => '0')
   port map
   (
      clk => clk, reset_in => reset_in, pause_in => pause_in,
      rom_addr => rom_addr, rom_byte => rom_byte, rom_req => rom_req, rom_ack => rom_ack,
      romsize => romsize, romwrite_data => romwrite_data, romwrite_addr => romwrite_addr, romwrite_wren => romwrite_wren,
      bios_wraddr => bios_wraddr, bios_wrdata => bios_wrdata, bios_wr => bios_wr,
      pixel_out_addr => px_a, pixel_out_data => pixel_data, pixel_out_we => pixel_we,
      audio_l => audio_l, audio_r => audio_r,
      fastforward => '0', turbo => '0', speedselect => "00", fpsoverlay_on => '0',
      JoyUP => joy_up, JoyDown => joy_down, JoyLeft => joy_left, JoyRight => joy_right,
      Option1 => option1, Option2 => option2, KeyB => key_b, KeyA => key_a, KeyPause => key_pause,
      comm_rx => tx, comm_tx => tx,
      cart_cnt => cart_cnt, cart_iodir => cart_iodir, cart_iodat => cart_iodat, eep_en => eep_en, eep_do => eep_do,
      increaseSSHeaderCount => '0', save_state => '0', load_state => '0', savestate_number => 0, state_loaded => st_loaded,
      SAVE_out_Din => ss_din, SAVE_out_Dout => (others => '0'), SAVE_out_Adr => ss_adr, SAVE_out_rnw => ss_rnw,
      SAVE_out_ena => ss_ena, SAVE_out_be => ss_be, SAVE_out_done => '0',
      rewind_on => '0', rewind_active => '0',
      cheat_clear => '0', cheats_enabled => '0', cheat_on => '0', cheat_in => (others => '0'), cheats_active => ch_active
   );
end architecture;
