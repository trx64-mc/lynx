-- SPDX-License-Identifier: GPL-3.0-or-later
-- Bench of the Lynx machine alone (lynxTop.vhd of the source core, our dpram): the boot program and a cartridge image are read from hex files
-- (one byte a line), the cartridge is answered by a model with a fixed delay, the pictures (every pixel write, one file a frame) and the
-- sound (every 64th clock of the 64 MHz clock, left and right) are written to files for check.py. The machine is the source's, unchanged.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

entity tb_lynx is
    generic (
        BOOT_FILE : string  := "boot.hex";
        CART_FILE : string  := "cart.hex";
        CART_SIZE : integer := 512;         -- bytes of the image (the app's romsize)
        LATENCY   : integer := 8;           -- clocks from rom_req to rom_ack
        MAX_CLKS  : integer := 4000000;
        MAX_FRAMES: integer := 3;
        PAD_UP    : std_logic := '0'
    );
end entity;

architecture sim of tb_lynx is
    signal clk        : std_logic := '0';
    signal reset_in   : std_logic := '1';
    signal rom_addr   : std_logic_vector(19 downto 0);
    signal rom_byte   : std_logic_vector(7 downto 0) := (others => '0');
    signal rom_req    : std_logic;
    signal rom_ack    : std_logic := '0';
    signal romsize    : std_logic_vector(19 downto 0) := std_logic_vector(to_unsigned(CART_SIZE, 20));
    signal rw_data    : std_logic_vector(15 downto 0) := (others => '0');
    signal rw_addr    : std_logic_vector(19 downto 0) := (others => '0');
    signal rw_wren    : std_logic := '0';
    signal bios_wraddr: std_logic_vector(8 downto 0) := (others => '0');
    signal bios_wrdata: std_logic_vector(7 downto 0) := (others => '0');
    signal bios_wr    : std_logic := '0';
    signal px_addr    : integer range 0 to 16319;
    signal px_data    : std_logic_vector(11 downto 0);
    signal px_we      : std_logic;
    signal audio_l, audio_r : std_logic_vector(15 downto 0);
    signal comm_tx    : std_logic;
    signal ss_din     : std_logic_vector(63 downto 0);
    signal ss_adr     : std_logic_vector(25 downto 0);
    signal ss_rnw, ss_ena, state_loaded, cheats_active : std_logic;
    signal ss_be      : std_logic_vector(7 downto 0);
    type byte_arr is array (0 to 65535) of std_logic_vector(7 downto 0);
    signal cart       : byte_arr := (others => x"00");
    signal clks       : integer := 0;
    signal frames     : integer := 0;
begin
    clk <= not clk after 7812 ps;

    dut : entity work.lynxtop
        generic map (is_simu => '0')
        port map (
            clk => clk, reset_in => reset_in, pause_in => '0',
            rom_addr => rom_addr, rom_byte => rom_byte, rom_req => rom_req, rom_ack => rom_ack,
            romsize => romsize, romwrite_data => rw_data, romwrite_addr => rw_addr, romwrite_wren => rw_wren,
            bios_wraddr => bios_wraddr, bios_wrdata => bios_wrdata, bios_wr => bios_wr,
            pixel_out_addr => px_addr, pixel_out_data => px_data, pixel_out_we => px_we,
            audio_l => audio_l, audio_r => audio_r,
            fastforward => '0', turbo => '0', speedselect => "00", fpsoverlay_on => '0',
            JoyUP => PAD_UP, JoyDown => '0', JoyLeft => '0', JoyRight => '0', Option1 => '0', Option2 => '0',
            KeyB => '0', KeyA => '0', KeyPause => '0',
            comm_rx => comm_tx, comm_tx => comm_tx,
            increaseSSHeaderCount => '0', save_state => '0', load_state => '0', savestate_number => 0, state_loaded => state_loaded,
            SAVE_out_Din => ss_din, SAVE_out_Dout => (others => '0'), SAVE_out_Adr => ss_adr, SAVE_out_rnw => ss_rnw,
            SAVE_out_ena => ss_ena, SAVE_out_be => ss_be, SAVE_out_done => '0',
            rewind_on => '0', rewind_active => '0',
            cheat_clear => '0', cheats_enabled => '0', cheat_on => '0', cheat_in => (others => '0'), cheats_active => cheats_active
        );

    -- the cartridge model: the byte of rom_addr, LATENCY clocks after the request
    process (clk)
        variable cnt  : integer := -1;
        variable adr  : integer := 0;
    begin
        if rising_edge(clk) then
            rom_ack <= '0';
            if rom_req = '1' then
                cnt := LATENCY;
                adr := to_integer(unsigned(rom_addr));
            elsif cnt > 0 then
                cnt := cnt - 1;
                if cnt = 0 then
                    rom_byte <= cart(adr);
                    rom_ack <= '1';
                    cnt := -1;
                end if;
            end if;
        end if;
    end process;

    -- load, then run
    process
        file f : text;
        variable l : line;
        variable b : std_logic_vector(7 downto 0);
        variable n : integer;
        variable st : file_open_status;
    begin
        file_open(st, f, CART_FILE, read_mode);
        assert st = open_ok report "cart file" severity failure;
        n := 0;
        while not endfile(f) loop
            readline(f, l);
            hread(l, b);
            cart(n) <= b;
            n := n + 1;
        end loop;
        file_close(f);
        file_open(st, f, BOOT_FILE, read_mode);
        assert st = open_ok report "boot file" severity failure;
        n := 0;
        wait until rising_edge(clk);
        while not endfile(f) loop
            readline(f, l);
            hread(l, b);
            bios_wraddr <= std_logic_vector(to_unsigned(n, 9));
            bios_wrdata <= b;
            bios_wr <= '1';
            wait until rising_edge(clk);
            n := n + 1;
        end loop;
        bios_wr <= '0';
        file_close(f);
        -- what the app writes: the first words of the image define the header detection (header.vhd)
        for i in 0 to 4 loop
            rw_addr <= std_logic_vector(to_unsigned(i * 2, 20));
            rw_data <= cart(i * 2 + 1) & cart(i * 2);
            rw_wren <= '1';
            wait until rising_edge(clk);
        end loop;
        rw_wren <= '0';
        for i in 0 to 15 loop wait until rising_edge(clk); end loop;
        reset_in <= '0';
        wait;
    end process;

    -- the picture: one file a frame, "x y rgb" of every pixel written, the frame ends with the write of pixel 16319
    process (clk)
        file pf : text;
        variable l : line;
        type img_t is array (0 to 16319) of integer;
        variable img : img_t := (others => 0);
        variable seen : integer := 0;
        variable st : file_open_status;
    begin
        if rising_edge(clk) then
            clks <= clks + 1;
            if px_we = '1' then
                img(px_addr) := to_integer(unsigned(px_data));
                if px_addr = 16319 then
                    file_open(st, pf, "frame_" & integer'image(frames) & ".txt", write_mode);
                    for p in 0 to 16319 loop
                        write(l, img(p));
                        writeline(pf, l);
                    end loop;
                    file_close(pf);
                    report "frame " & integer'image(frames) & " at clk " & integer'image(clks);
                    frames <= frames + 1;
                end if;
            end if;
        end if;
    end process;

    -- the sound, every 64th clock
    process (clk)
        file af : text open write_mode is "audio.txt";
        variable l : line;
    begin
        if rising_edge(clk) then
            if clks mod 64 = 0 then
                write(l, to_integer(signed(audio_l)));
                write(l, string'(" "));
                write(l, to_integer(signed(audio_r)));
                writeline(af, l);
            end if;
        end if;
    end process;

    process (clk)
    begin
        if rising_edge(clk) then
            if clks >= MAX_CLKS or frames >= MAX_FRAMES then
                report "end at clk " & integer'image(clks) & " frames " & integer'image(frames);
                std.env.finish;
            end if;
        end if;
    end process;
end architecture;
