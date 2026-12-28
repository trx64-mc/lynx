-- SPDX-License-Identifier: GPL-3.0-or-later
-- Written for this core. It stands where MiSTer's AtariLynx_MiSTer rtl/dpram.vhd stood: the same entity and port names, so memorymux.vhd
-- is used unchanged, but that file wraps Intel's altsyncram (library altera_mf), which no tool of ours has. This one is a true dual-port
-- RAM for reads that the synthesis infers as block RAM. Both ports run on clock_a: memorymux.vhd gives both the same clock (the only two uses of the
-- entity); clock_b is not read. On port a a read of the address being written returns the new data (altsyncram NEW_DATA, as the Intel file set it).
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity lynx_dpram is
    generic (
        addr_width : integer := 8;
        data_width : integer := 8
    );
    port (
        clock_a   : in  std_logic;
        clken_a   : in  std_logic := '1';
        address_a : in  std_logic_vector(addr_width-1 downto 0);
        data_a    : in  std_logic_vector(data_width-1 downto 0);
        wren_a    : in  std_logic := '0';
        q_a       : out std_logic_vector(data_width-1 downto 0);

        clock_b   : in  std_logic;
        clken_b   : in  std_logic := '1';
        address_b : in  std_logic_vector(addr_width-1 downto 0);
        data_b    : in  std_logic_vector(data_width-1 downto 0) := (others => '0');
        wren_b    : in  std_logic := '0';
        q_b       : out std_logic_vector(data_width-1 downto 0)
    );
end lynx_dpram;

architecture rtl of lynx_dpram is
    type ram_t is array (0 to 2**addr_width - 1) of std_logic_vector(data_width-1 downto 0);
    signal ram : ram_t := (others => (others => '0'));
    attribute ram_style : string;
    attribute ram_style of ram : signal is "block";
    signal wa  : std_logic_vector(addr_width-1 downto 0);
    signal wd  : std_logic_vector(data_width-1 downto 0);
    signal en, we : std_logic;
begin
    -- One port writes (Vivado infers no block RAM from two writes in one process, Synth 8-4767, and VHDL-2008 has no plain shared variable):
    -- a write of port b goes through the first port and has priority. Port b writes only while a .o program (BS93) is loaded and the
    -- machine is held in reset, and from the savestates, which this core ties off; so no write of port a is ever lost.
    wa <= address_b when wren_b = '1' and clken_b = '1' else address_a;
    wd <= data_b    when wren_b = '1' and clken_b = '1' else data_a;
    we <= (wren_b and clken_b) or (wren_a and clken_a);
    en <= clken_a or (wren_b and clken_b);
    process (clock_a)
    begin
        if rising_edge(clock_a) then
            if en = '1' then
                if we = '1' then
                    ram(to_integer(unsigned(wa))) <= wd;
                    q_a <= wd;
                else
                    q_a <= ram(to_integer(unsigned(wa)));
                end if;
            end if;
        end if;
    end process;

    process (clock_a)
    begin
        if rising_edge(clock_a) then
            if clken_b = '1' then
                q_b <= ram(to_integer(unsigned(address_b)));
            end if;
        end if;
    end process;
end rtl;
